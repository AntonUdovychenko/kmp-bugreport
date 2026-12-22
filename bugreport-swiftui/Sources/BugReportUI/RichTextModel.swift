import SwiftUI
internal import BugReportCore

/*
 * The description editor's content and formatting, independent of UITextView/NSTextView.
 *
 * Styles live in our own attributes (bold, italic, ...) and the fonts and colours are derived from
 * them, so the content converts exactly into the shared Kotlin MarkdownWriter's paragraphs and runs.
 * A list item is a paragraph starting with a marker ("• " or "1. ") tagged as such.
 */

extension NSAttributedString.Key {
    static let brBold = NSAttributedString.Key("io.github.antonudovychenko.bugreport.bold")
    static let brItalic = NSAttributedString.Key("io.github.antonudovychenko.bugreport.italic")
    static let brStrike = NSAttributedString.Key("io.github.antonudovychenko.bugreport.strike")
    static let brCode = NSAttributedString.Key("io.github.antonudovychenko.bugreport.code")
    /// The link's URL.
    static let brLink = NSAttributedString.Key("io.github.antonudovychenko.bugreport.link")
    /// On a list marker: "bullet" or "number".
    static let brMarker = NSAttributedString.Key("io.github.antonudovychenko.bugreport.marker")
}

enum ListKind: String {
    case bullet, number
}

/// The inline styles of a stretch of text, or of what is typed next.
struct TextStyle: Equatable {
    var bold = false
    var italic = false
    var strike = false
    var code = false
    var link: String?

    init(bold: Bool = false, italic: Bool = false, strike: Bool = false, code: Bool = false, link: String? = nil) {
        self.bold = bold
        self.italic = italic
        self.strike = strike
        self.code = code
        self.link = link
    }

    init(_ attributes: [NSAttributedString.Key: Any]) {
        bold = attributes[.brBold] as? Bool ?? false
        italic = attributes[.brItalic] as? Bool ?? false
        strike = attributes[.brStrike] as? Bool ?? false
        code = attributes[.brCode] as? Bool ?? false
        link = attributes[.brLink] as? String
    }

    var attributes: [NSAttributedString.Key: Any] {
        var result: [NSAttributedString.Key: Any] = [:]
        if bold { result[.brBold] = true }
        if italic { result[.brItalic] = true }
        if strike { result[.brStrike] = true }
        if code { result[.brCode] = true }
        if let link { result[.brLink] = link }
        return result
    }
}

/// What the toolbar shows as selected.
struct ToolbarState: Equatable {
    var style = TextStyle()
    var isLink = false
    var list: ListKind?
}

/// The live text view, as the model edits it.
@MainActor
protocol RichTextHost: AnyObject {
    var storage: NSTextStorage { get }
    var selectedRange: NSRange { get set }
    var typingAttributes: [NSAttributedString.Key: Any] { get set }
    /// An input method is composing (marked text): leave the storage alone.
    var isComposing: Bool { get }
    /// Programmatic edits bypass the view's undo stack, which would then undo at stale ranges.
    func forgetUndo()
    func contentDidChange()
    /// Runs an edit the keyboard did not make, telling the input system (autocorrect, predictions)
    /// so its idea of the text stays right.
    func programmaticEdit(_ edit: () -> Void)
    /// Takes the keyboard back, as a closed Compose dialog returns focus to the editor.
    func focus()
}

/// What the link dialog edits, captured before the dialog takes focus.
struct LinkRequest: Identifiable {
    let id = UUID()
    let range: NSRange
    let selectedText: String
    let existingLink: NSRange?
}

@MainActor
final class RichTextModel: ObservableObject {
    @Published private(set) var toolbar = ToolbarState()
    @Published private(set) var isEmpty = true
    @Published var isFocused = false
    @Published var linkRequest: LinkRequest?
    /// Bumped on every edit, so SwiftUI measures the growing text view again.
    @Published private(set) var version = 0

    /// Receives the content as paragraphs after every edit.
    var onChange: (([MarkdownParagraph]) -> Void)?

    /// The content, kept here so it survives the text view (the form is unmounted while an image is edited).
    private(set) var content = NSAttributedString()
    private weak var host: RichTextHost?
    private var typingStyle = TextStyle()
    var colors = BugReportColors.materialLight

    // MARK: Text view lifecycle

    func attach(_ host: RichTextHost) {
        self.host = host
        host.storage.setAttributedString(content)
        restyle()
        host.typingAttributes = displayAttributes(typingStyle)
    }

    func detach(_ host: RichTextHost) {
        guard self.host === host else { return }
        self.host = nil
        // The view goes without ending editing.
        isFocused = false
    }

    func setColors(_ colors: BugReportColors) {
        guard colors != self.colors else { return }
        self.colors = colors
        restyle()
    }

    func clear() {
        content = NSAttributedString()
        typingStyle = TextStyle()
        if let host {
            host.storage.setAttributedString(content)
            host.typingAttributes = displayAttributes(typingStyle)
            host.forgetUndo()
            host.contentDidChange()
        }
        isEmpty = true
        toolbar = ToolbarState()
        version += 1
    }

    // MARK: Delegate callbacks

    func textDidChange() {
        guard let host else { return }
        if !host.isComposing {
            normalizeMarkers()
            restyle()
            // Edits to the storage reset the view's typing attributes.
            host.typingAttributes = displayAttributes(typingStyle)
        }
        commit()
    }

    func selectionDidChange() {
        guard let host else { return }
        let location = host.selectedRange.location
        if host.selectedRange.length == 0, location > 0, location <= host.storage.length {
            // Typing continues the style of the character before the cursor, read from the storage:
            // UITextView drops our own keys from typingAttributes. A list marker's must not spread
            // into the text.
            let attributes = host.storage.attributes(at: location - 1, effectiveRange: nil)
            let style = attributes[.brMarker] != nil ? TextStyle() : TextStyle(attributes)
            typingStyle = style
            host.typingAttributes = displayAttributes(style)
        }
        updateToolbar()
    }

    /// Return and Backspace around list markers. Returns false when it made the edit itself.
    func shouldChange(range: NSRange, replacement: String) -> Bool {
        guard let host, !host.isComposing else { return true }
        let storage = host.storage
        if replacement == "\n", let marker = markerRange(atParagraphOf: range.location) {
            let paragraph = paragraphRange(at: range.location)
            let contentEnd = paragraphContentEnd(paragraph)
            if contentEnd == NSMaxRange(marker) {
                // Return on an empty item ends the list.
                host.programmaticEdit {
                    storage.replaceCharacters(in: marker, with: "")
                    host.selectedRange = NSRange(location: marker.location, length: 0)
                }
            } else {
                let kind = markerKind(at: marker.location) ?? .bullet
                let inserted = NSMutableAttributedString(string: "\n", attributes: displayAttributes(typingStyle))
                inserted.append(markerString(kind, number: 1))
                host.programmaticEdit {
                    storage.replaceCharacters(in: range, with: inserted)
                    host.selectedRange = NSRange(location: range.location + inserted.length, length: 0)
                }
            }
            editedProgrammatically()
            return false
        }
        if replacement.isEmpty, range.length > 0 {
            let paragraph = paragraphRange(at: range.location)
            if let marker = markerRange(atParagraphOf: paragraph.location), NSIntersectionRange(marker, range).length > 0, range.location >= marker.location {
                // Backspace into a marker removes all of it, leaving a plain paragraph.
                let removal = NSUnionRange(marker, range)
                host.programmaticEdit {
                    storage.replaceCharacters(in: removal, with: "")
                    host.selectedRange = NSRange(location: marker.location, length: 0)
                }
                editedProgrammatically()
                return false
            }
        }
        return true
    }

    // MARK: Toolbar actions

    func toggle(_ key: NSAttributedString.Key) {
        guard let host else { return }
        let range = host.selectedRange
        if range.length == 0 {
            switch key {
            case .brBold: typingStyle.bold.toggle()
            case .brItalic: typingStyle.italic.toggle()
            case .brStrike: typingStyle.strike.toggle()
            case .brCode: typingStyle.code.toggle()
            default: break
            }
            host.typingAttributes = displayAttributes(typingStyle)
            updateToolbar()
            return
        }
        let storage = host.storage
        let textRanges = textRanges(in: range)
        let applied = textRanges.allSatisfy { sub in
            var all = true
            storage.enumerateAttribute(key, in: sub) { value, _, stop in
                if (value as? Bool) != true { all = false; stop.pointee = true }
            }
            return all
        }
        storage.beginEditing()
        for sub in textRanges {
            if applied { storage.removeAttribute(key, range: sub) } else { storage.addAttribute(key, value: true, range: sub) }
        }
        storage.endEditing()
        restyle()
        commit()
    }

    func toggleList(_ kind: ListKind) {
        guard let host else { return }
        let storage = host.storage
        let selection = host.selectedRange
        let paragraphs = paragraphRanges(covering: selection)
        let alreadyAll = paragraphs.allSatisfy { markerKind(at: $0.location) == kind && markerRange(atParagraphOf: $0.location) != nil }
        var location = selection.location
        var length = selection.length
        host.programmaticEdit {
            for paragraph in paragraphs.reversed() {
                let existing = markerRange(atParagraphOf: paragraph.location)
                let replacement = alreadyAll ? NSAttributedString() : markerString(kind, number: 1)
                let target = existing ?? NSRange(location: paragraph.location, length: 0)
                storage.replaceCharacters(in: target, with: replacement)
                let delta = replacement.length - target.length
                if paragraph.location <= location { location = max(paragraph.location, location + delta) } else { length += delta }
            }
            host.selectedRange = NSRange(location: max(0, location), length: max(0, length))
        }
        editedProgrammatically()
    }

    func requestLink() {
        guard let host else { return }
        let range = host.selectedRange
        let existing = linkRange(around: range)
        let selected = range.length > 0 ? (host.storage.string as NSString).substring(with: range) : ""
        linkRequest = LinkRequest(range: range, selectedText: selected, existingLink: existing)
    }

    func applyLink(_ request: LinkRequest, text: String, url: String) {
        guard let host else { return }
        let finalURL = LinkUrlsKt.normalizeLinkUrl(url: url)
        let storage = host.storage
        if let existing = request.existingLink {
            storage.addAttribute(.brLink, value: finalURL, range: existing)
        } else if request.range.length > 0 {
            for sub in textRanges(in: request.range) { storage.addAttribute(.brLink, value: finalURL, range: sub) }
        } else {
            var style = typingStyle
            style.link = finalURL
            let label = text.trimmingCharacters(in: .whitespaces).isEmpty ? finalURL : text
            host.programmaticEdit {
                storage.replaceCharacters(in: request.range, with: NSAttributedString(string: label, attributes: displayAttributes(style)))
                host.selectedRange = NSRange(location: request.range.location + (label as NSString).length, length: 0)
            }
        }
        editedProgrammatically()
        closeLinkDialog()
    }

    func closeLinkDialog() {
        linkRequest = nil
        // After the dialog's fields let go of the keyboard.
        DispatchQueue.main.async { [weak self] in self?.host?.focus() }
    }

    func removeLink() {
        guard let host, let range = linkRange(around: host.selectedRange) else { return }
        host.storage.removeAttribute(.brLink, range: range)
        typingStyle.link = nil
        host.typingAttributes = displayAttributes(typingStyle)
        restyle()
        commit()
    }

    // MARK: Conversion

    /// The content as the shared MarkdownWriter's paragraphs.
    func paragraphs() -> [MarkdownParagraph] {
        let text = content.string as NSString
        guard text.length > 0 else { return [] }
        var result: [MarkdownParagraph] = []
        text.enumerateSubstrings(in: NSRange(location: 0, length: text.length), options: [.byParagraphs, .substringNotRequired]) { _, range, _, _ in
            var list = MarkdownList.none
            var runs: [MarkdownRun] = []
            self.content.enumerateAttributes(in: range) { attributes, runRange, _ in
                if let marker = attributes[.brMarker] as? String {
                    list = marker == ListKind.number.rawValue ? .numbered : .bulleted
                    return
                }
                let style = TextStyle(attributes)
                runs.append(MarkdownRun(
                    text: text.substring(with: runRange), bold: style.bold, italic: style.italic,
                    strikethrough: style.strike, code: style.code, link: style.link
                ))
            }
            result.append(MarkdownParagraph(runs: runs, list: list))
        }
        return result
    }

    // MARK: Internals

    private func editedProgrammatically() {
        guard let host else { return }
        normalizeMarkers()
        restyle()
        host.forgetUndo()
        host.contentDidChange()
        commit()
    }

    private func commit() {
        guard let host else { return }
        content = NSAttributedString(attributedString: host.storage)
        isEmpty = content.length == 0
        updateToolbar()
        version += 1
        onChange?(paragraphs())
    }

    private func updateToolbar() {
        guard let host else { return }
        let storage = host.storage
        let range = host.selectedRange
        var style = typingStyle
        if range.length > 0 {
            let subs = textRanges(in: range)
            func all(_ key: NSAttributedString.Key) -> Bool {
                !subs.isEmpty && subs.allSatisfy { sub in
                    var every = true
                    storage.enumerateAttribute(key, in: sub) { value, _, stop in
                        if (value as? Bool) != true { every = false; stop.pointee = true }
                    }
                    return every
                }
            }
            style = TextStyle(bold: all(.brBold), italic: all(.brItalic), strike: all(.brStrike), code: all(.brCode))
        }
        let state = ToolbarState(
            style: style,
            isLink: linkRange(around: range) != nil,
            list: markerRange(atParagraphOf: range.location).flatMap { markerKind(at: $0.location) }
        )
        if state != toolbar { toolbar = state }
    }

    /// Fonts, colours and decorations from our attributes, over the whole text.
    private func restyle() {
        guard let host, !host.isComposing else { return }
        let storage = host.storage
        guard storage.length > 0 else { return }
        let text = storage.string as NSString
        storage.beginEditing()
        text.enumerateSubstrings(in: NSRange(location: 0, length: text.length), options: [.byParagraphs, .substringNotRequired]) { _, _, enclosing, _ in
            // A list item is indented, its wrapped lines aligned after the marker (as in Compose).
            var indent: (first: CGFloat, rest: CGFloat)?
            var marker = NSRange()
            if enclosing.length > 0, storage.attribute(.brMarker, at: enclosing.location, longestEffectiveRange: &marker, in: enclosing) != nil {
                let width = (text.substring(with: marker) as NSString).size(withAttributes: self.displayAttributes(TextStyle())).width
                indent = (Self.listIndent, Self.listIndent + ceil(width))
            }
            storage.enumerateAttributes(in: enclosing) { attributes, range, _ in
                var display = self.displayAttributes(TextStyle(attributes), indent: indent)
                if let marker = attributes[.brMarker] {
                    display = self.displayAttributes(TextStyle(), indent: indent)
                    display[.brMarker] = marker
                    display[.foregroundColor] = PlatformColor(self.colors.onSurfaceVariant)
                }
                if !(attributes as NSDictionary).isEqual(to: display) {
                    storage.setAttributes(display, range: range)
                }
            }
        }
        storage.endEditing()
    }

    /// How far list items sit in from the text, as the Compose editor draws them.
    static let listIndent: CGFloat = 20

    /// Keeps list markers valid: at a paragraph start, spelled right, numbered in sequence.
    private func normalizeMarkers() {
        guard let host else { return }
        let storage = host.storage
        let text = storage.string as NSString
        var selection = host.selectedRange
        var number = 0
        var paragraphs: [NSRange] = []
        text.enumerateSubstrings(in: NSRange(location: 0, length: text.length), options: [.byParagraphs, .substringNotRequired]) { _, range, _, _ in
            paragraphs.append(range)
        }
        var shift = 0
        for original in paragraphs {
            let paragraph = NSRange(location: original.location + shift, length: original.length)
            // Marker attributes anywhere but at the start are stray (typed into or pasted).
            storage.enumerateAttribute(.brMarker, in: paragraph) { value, range, _ in
                guard value != nil, range.location != paragraph.location else { return }
                storage.removeAttribute(.brMarker, range: range)
            }
            guard let marker = markerRange(atParagraphOf: paragraph.location), let kind = markerKind(at: marker.location) else {
                number = 0
                continue
            }
            number = kind == .number ? number + 1 : 0
            let expected = markerText(kind, number: number)
            let actual = (storage.string as NSString).substring(with: marker)
            if actual != expected {
                host.programmaticEdit { storage.replaceCharacters(in: marker, with: markerString(kind, number: number)) }
                let delta = (expected as NSString).length - marker.length
                if selection.location >= NSMaxRange(marker) { selection.location += delta } else if selection.location > marker.location { selection.location = marker.location + (expected as NSString).length }
                shift += delta
            }
        }
        if selection != host.selectedRange {
            host.selectedRange = NSRange(location: min(selection.location, storage.length), length: 0)
        }
    }

    private func markerText(_ kind: ListKind, number: Int) -> String {
        kind == .bullet ? "• " : "\(number). "
    }

    private func markerString(_ kind: ListKind, number: Int) -> NSAttributedString {
        var attributes = displayAttributes(TextStyle())
        attributes[.brMarker] = kind.rawValue
        return NSAttributedString(string: markerText(kind, number: number), attributes: attributes)
    }

    private func markerKind(at location: Int) -> ListKind? {
        guard let storage = host?.storage, location < storage.length else { return nil }
        return (storage.attribute(.brMarker, at: location, effectiveRange: nil) as? String).flatMap(ListKind.init(rawValue:))
    }

    /// The marker at the start of the paragraph containing [location], if any.
    private func markerRange(atParagraphOf location: Int) -> NSRange? {
        guard let storage = host?.storage, storage.length > 0 else { return nil }
        let paragraph = paragraphRange(at: location)
        guard paragraph.location < storage.length else { return nil }
        var range = NSRange()
        guard storage.attribute(.brMarker, at: paragraph.location, longestEffectiveRange: &range, in: paragraph) != nil else { return nil }
        return range
    }

    private func paragraphRange(at location: Int) -> NSRange {
        let text = (host?.storage.string ?? "") as NSString
        return text.paragraphRange(for: NSRange(location: min(location, text.length), length: 0))
    }

    /// Where a paragraph's text ends, before its line break.
    private func paragraphContentEnd(_ paragraph: NSRange) -> Int {
        let text = (host?.storage.string ?? "") as NSString
        var end = NSMaxRange(paragraph)
        while end > paragraph.location, ["\n", "\r", "\u{2029}"].contains(text.substring(with: NSRange(location: end - 1, length: 1))) { end -= 1 }
        return end
    }

    private func paragraphRanges(covering selection: NSRange) -> [NSRange] {
        let text = (host?.storage.string ?? "") as NSString
        let covered = text.paragraphRange(for: NSRange(location: min(selection.location, text.length), length: min(selection.length, text.length - min(selection.location, text.length))))
        var ranges: [NSRange] = []
        text.enumerateSubstrings(in: covered, options: [.byParagraphs, .substringNotRequired]) { _, range, _, _ in ranges.append(range) }
        if ranges.isEmpty { ranges.append(NSRange(location: covered.location, length: 0)) }
        return ranges
    }

    /// [range] without list markers: styles never apply to them.
    private func textRanges(in range: NSRange) -> [NSRange] {
        guard let storage = host?.storage else { return [] }
        let clipped = NSIntersectionRange(range, NSRange(location: 0, length: storage.length))
        var result: [NSRange] = []
        storage.enumerateAttribute(.brMarker, in: clipped) { value, sub, _ in
            if value == nil, sub.length > 0 { result.append(sub) }
        }
        return result
    }

    /// The whole link under the cursor or selection, if there is one.
    private func linkRange(around range: NSRange) -> NSRange? {
        guard let storage = host?.storage, storage.length > 0 else { return nil }
        let candidates = range.length > 0 ? [range.location] : [range.location, range.location - 1]
        for index in candidates where index >= 0 && index < storage.length {
            var effective = NSRange()
            if storage.attribute(.brLink, at: index, longestEffectiveRange: &effective, in: NSRange(location: 0, length: storage.length)) != nil {
                return effective
            }
        }
        return nil
    }

    /// What the text view draws for [style]: Material's bodyLarge with a 24 pt line.
    func displayAttributes(_ style: TextStyle, indent: (first: CGFloat, rest: CGFloat)? = nil) -> [NSAttributedString.Key: Any] {
        var attributes = style.attributes
        let size = Typography.bodyLargeSize
        var font: PlatformFont = style.code
            ? .monospacedSystemFont(ofSize: size - 1, weight: style.bold ? .bold : .regular)
            : .systemFont(ofSize: size, weight: style.bold ? .bold : .regular)
        if style.italic { font = font.italicized }
        attributes[.font] = font
        attributes[.foregroundColor] = PlatformColor(style.link != nil ? colors.link : colors.onSurface)
        if style.strike { attributes[.strikethroughStyle] = NSUnderlineStyle.single.rawValue }
        if style.link != nil { attributes[.underlineStyle] = NSUnderlineStyle.single.rawValue }
        if style.code { attributes[.backgroundColor] = PlatformColor(colors.surfaceVariant) }
        let paragraph = NSMutableParagraphStyle()
        paragraph.minimumLineHeight = Typography.bodyLargeLineHeight
        paragraph.maximumLineHeight = Typography.bodyLargeLineHeight
        if let indent {
            paragraph.firstLineHeadIndent = indent.first
            paragraph.headIndent = indent.rest
        }
        attributes[.paragraphStyle] = paragraph
        attributes[.baselineOffset] = (Typography.bodyLargeLineHeight - font.naturalLineHeight) / 4
        return attributes
    }
}

extension PlatformFont {
    var italicized: PlatformFont {
        #if canImport(UIKit)
        guard let descriptor = fontDescriptor.withSymbolicTraits(fontDescriptor.symbolicTraits.union(.traitItalic)) else { return self }
        return UIFont(descriptor: descriptor, size: pointSize)
        #else
        let descriptor = fontDescriptor.withSymbolicTraits(fontDescriptor.symbolicTraits.union(.italic))
        return NSFont(descriptor: descriptor, size: pointSize) ?? self
        #endif
    }

    var naturalLineHeight: CGFloat {
        #if canImport(UIKit)
        return lineHeight
        #else
        return ascender - descender + leading
        #endif
    }
}
