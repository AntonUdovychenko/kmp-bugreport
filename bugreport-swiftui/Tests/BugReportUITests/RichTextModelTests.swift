import XCTest
@testable import BugReportUI
internal import BugReportCore

/// The SwiftUI editor's content, through the shared Kotlin MarkdownWriter, gives the same Markdown
/// the Compose editor sends.
@MainActor
final class RichTextModelTests: XCTestCase {
    private final class Host: RichTextHost {
        let storage = NSTextStorage()
        var selectedRange = NSRange(location: 0, length: 0)
        var typingAttributes: [NSAttributedString.Key: Any] = [:]
        var isComposing: Bool { false }
        func forgetUndo() {}
        func programmaticEdit(_ edit: () -> Void) { edit() }
        func focus() {}
        func contentDidChange() {}

        /// What typing does: insert with the typing attributes, move the cursor, tell the model.
        func type(_ text: String, into model: RichTextModel) {
            for character in text {
                let piece = String(character)
                let range = selectedRange
                guard model.shouldChange(range: range, replacement: piece) else { continue }
                storage.replaceCharacters(in: range, with: NSAttributedString(string: piece, attributes: typingAttributes))
                selectedRange = NSRange(location: range.location + (piece as NSString).length, length: 0)
                model.textDidChange()
                model.selectionDidChange()
            }
        }

        func select(_ range: NSRange, in model: RichTextModel) {
            selectedRange = range
            model.selectionDidChange()
        }
    }

    private var markdown = ""
    private var plain = ""

    private func makeModel() -> (RichTextModel, Host) {
        let model = RichTextModel()
        let host = Host()
        model.attach(host)
        model.onChange = { [unowned self] paragraphs in
            markdown = MarkdownWriter.shared.markdown(paragraphs: paragraphs)
            plain = MarkdownWriter.shared.plainText(paragraphs: paragraphs)
        }
        return (model, host)
    }

    func testStylesFromTheToolbarBecomeMarkdown() {
        let (model, host) = makeModel()
        host.type("The ", into: model)
        model.toggle(.brBold)
        host.type("save", into: model)
        model.toggle(.brBold)
        host.type(" button ", into: model)
        model.toggle(.brCode)
        host.type("store()", into: model)

        XCTAssertEqual(markdown, "The **save** button `store()`")
        XCTAssertEqual(plain, "The save button store()")
    }

    func testStylingASelection() {
        let (model, host) = makeModel()
        host.type("Crash when saving", into: model)
        host.select(NSRange(location: 0, length: 5), in: model)
        model.toggle(.brItalic)
        XCTAssertTrue(model.toolbar.style.italic)
        model.toggle(.brStrike)

        XCTAssertEqual(markdown, "*~~Crash~~* when saving")
    }

    func testListsContinueOnReturnAndEndOnAnEmptyItem() {
        let (model, host) = makeModel()
        host.type("Steps:\n", into: model)
        model.toggleList(.number)
        host.type("Open\nSave\n\nDone", into: model)

        XCTAssertEqual(markdown, "Steps:\n1. Open\n2. Save\nDone")
        XCTAssertEqual(model.toolbar.list, nil)
    }

    func testBackspaceAfterAMarkerRemovesIt() {
        let (model, host) = makeModel()
        model.toggleList(.bullet)
        host.type("item", into: model)
        XCTAssertEqual(markdown, "- item")

        host.select(NSRange(location: 2, length: 0), in: model)
        let range = NSRange(location: 1, length: 1)
        if model.shouldChange(range: range, replacement: "") {
            host.storage.replaceCharacters(in: range, with: "")
            model.textDidChange()
        }
        XCTAssertEqual(markdown, "item")
    }

    func testLinksAreInsertedOrApplied() {
        let (model, host) = makeModel()
        host.type("see ", into: model)
        model.requestLink()
        model.applyLink(model.linkRequest!, text: "docs", url: "example.com")
        XCTAssertEqual(markdown, "see [docs](https://example.com)")

        host.select(NSRange(location: 0, length: 3), in: model)
        model.requestLink()
        model.applyLink(model.linkRequest!, text: "", url: "https://a.b")
        XCTAssertEqual(markdown, "[see](https://a.b) [docs](https://example.com)")
    }

    func testClearEmptiesEverything() {
        let (model, host) = makeModel()
        host.type("draft", into: model)
        model.clear()
        XCTAssertTrue(model.isEmpty)
        XCTAssertEqual(host.storage.length, 0)
    }
}
