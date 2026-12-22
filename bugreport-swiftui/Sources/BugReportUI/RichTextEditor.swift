import SwiftUI

/// The text view under [RichTextModel]: a growing, unscrolled UITextView or NSTextView at least
/// [minLines] tall, so the form's scroll view scrolls it with everything else (as in Compose).
struct RichTextEditor {
    @ObservedObject var model: RichTextModel
    let minLines: Int

    var minHeight: CGFloat { CGFloat(minLines) * Typography.bodyLargeLineHeight }
}

#if canImport(UIKit)
extension RichTextEditor: UIViewRepresentable {
    func makeUIView(context: Context) -> TextView {
        let view = TextView()
        view.isScrollEnabled = false
        view.backgroundColor = .clear
        view.textContainerInset = .zero
        view.textContainer.lineFragmentPadding = 0
        view.autocorrectionType = .yes
        view.keyboardType = .default
        view.tintColor = PlatformColor(model.colors.primary)
        view.delegate = context.coordinator
        view.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        view.model = model
        model.attach(view)
        return view
    }

    func updateUIView(_ uiView: TextView, context: Context) {
        uiView.tintColor = PlatformColor(model.colors.primary)
    }

    static func dismantleUIView(_ uiView: TextView, coordinator: Coordinator) {
        uiView.model?.detach(uiView)
    }

    func sizeThatFits(_ proposal: ProposedViewSize, uiView: TextView, context: Context) -> CGSize? {
        let width = proposal.width ?? 320
        let fitted = uiView.sizeThatFits(CGSize(width: width, height: .greatestFiniteMagnitude))
        return CGSize(width: width, height: max(minHeight, ceil(fitted.height)))
    }

    func makeCoordinator() -> Coordinator { Coordinator(model: model) }

    final class TextView: UITextView, RichTextHost {
        weak var model: RichTextModel?
        var storage: NSTextStorage { textStorage }
        var isComposing: Bool { markedTextRange != nil }
        func forgetUndo() { undoManager?.removeAllActions() }
        func contentDidChange() { invalidateIntrinsicContentSize() }
        func programmaticEdit(_ edit: () -> Void) {
            inputDelegate?.textWillChange(self)
            edit()
            inputDelegate?.textDidChange(self)
        }
        func focus() { _ = becomeFirstResponder() }
    }

    final class Coordinator: NSObject, UITextViewDelegate {
        let model: RichTextModel
        init(model: RichTextModel) { self.model = model }

        func textViewDidChange(_ textView: UITextView) { MainActor.assumeIsolated { model.textDidChange() } }
        func textViewDidChangeSelection(_ textView: UITextView) { MainActor.assumeIsolated { model.selectionDidChange() } }
        func textViewDidBeginEditing(_ textView: UITextView) { MainActor.assumeIsolated { model.isFocused = true } }
        func textViewDidEndEditing(_ textView: UITextView) { MainActor.assumeIsolated { model.isFocused = false } }
        func textView(_ textView: UITextView, shouldChangeTextIn range: NSRange, replacementText text: String) -> Bool {
            MainActor.assumeIsolated { model.shouldChange(range: range, replacement: text) }
        }
    }
}
#else
extension RichTextEditor: NSViewRepresentable {
    func makeNSView(context: Context) -> TextView {
        let view = TextView()
        view.drawsBackground = false
        view.isRichText = true
        view.allowsUndo = true
        view.isVerticallyResizable = true
        view.isHorizontallyResizable = false
        view.textContainerInset = .zero
        view.textContainer?.lineFragmentPadding = 0
        view.textContainer?.widthTracksTextView = true
        view.isAutomaticQuoteSubstitutionEnabled = false
        view.isAutomaticDashSubstitutionEnabled = false
        view.insertionPointColor = PlatformColor(model.colors.primary)
        view.delegate = context.coordinator
        view.model = model
        model.attach(view)
        return view
    }

    func updateNSView(_ nsView: TextView, context: Context) {
        nsView.insertionPointColor = PlatformColor(model.colors.primary)
    }

    static func dismantleNSView(_ nsView: TextView, coordinator: Coordinator) {
        nsView.model?.detach(nsView)
    }

    func sizeThatFits(_ proposal: ProposedViewSize, nsView: TextView, context: Context) -> CGSize? {
        let width = proposal.width ?? 320
        guard let container = nsView.textContainer, let layout = nsView.layoutManager else { return nil }
        container.containerSize = CGSize(width: width, height: .greatestFiniteMagnitude)
        layout.ensureLayout(for: container)
        let used = layout.usedRect(for: container).height
        return CGSize(width: width, height: max(minHeight, ceil(used)))
    }

    func makeCoordinator() -> Coordinator { Coordinator(model: model) }

    final class TextView: NSTextView, RichTextHost {
        weak var model: RichTextModel?
        var storage: NSTextStorage { textStorage! }
        var isComposing: Bool { hasMarkedText() }
        func forgetUndo() { undoManager?.removeAllActions(withTarget: textStorage!) }
        func contentDidChange() { invalidateIntrinsicContentSize() }
        func programmaticEdit(_ edit: () -> Void) {
            edit()
            inputContext?.discardMarkedText()
            inputContext?.invalidateCharacterCoordinates()
        }
        func focus() { window?.makeFirstResponder(self) }

        override func becomeFirstResponder() -> Bool {
            let became = super.becomeFirstResponder()
            if became { model?.isFocused = true }
            return became
        }

        override func resignFirstResponder() -> Bool {
            let resigned = super.resignFirstResponder()
            if resigned { model?.isFocused = false }
            return resigned
        }
    }

    final class Coordinator: NSObject, NSTextViewDelegate {
        let model: RichTextModel
        init(model: RichTextModel) { self.model = model }

        func textDidChange(_ notification: Notification) { MainActor.assumeIsolated { model.textDidChange() } }
        func textViewDidChangeSelection(_ notification: Notification) { MainActor.assumeIsolated { model.selectionDidChange() } }
        func textView(_ textView: NSTextView, shouldChangeTextIn affectedCharRange: NSRange, replacementString: String?) -> Bool {
            MainActor.assumeIsolated { model.shouldChange(range: affectedCharRange, replacement: replacementString ?? "") }
        }
    }
}
#endif
