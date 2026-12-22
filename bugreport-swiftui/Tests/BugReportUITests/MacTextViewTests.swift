#if os(macOS)
import AppKit
import XCTest
@testable import BugReportUI
internal import BugReportCore

/// The editor on a real NSTextView, whose callback order and typing attributes a fake can't show.
@MainActor
final class MacTextViewTests: XCTestCase {
    func testTypingStylesAndListsInATextView() {
        let model = RichTextModel()
        var markdown = ""
        model.onChange = { markdown = MarkdownWriter.shared.markdown(paragraphs: $0) }
        let view = RichTextEditor.TextView(frame: NSRect(x: 0, y: 0, width: 300, height: 120))
        let coordinator = RichTextEditor.Coordinator(model: model)
        view.delegate = coordinator
        view.model = model
        model.attach(view)

        func type(_ text: String) {
            for character in text { view.insertText(String(character), replacementRange: view.selectedRange()) }
        }

        type("Tapping ")
        model.toggle(.brBold)
        type("Book")
        model.toggle(.brBold)
        type(" fails.\n")
        model.toggleList(.number)
        type("Open Trips\nTap Book")

        XCTAssertEqual(markdown, "Tapping **Book** fails.\n1. Open Trips\n2. Tap Book")
        XCTAssertEqual(view.selectedRange().location, (view.string as NSString).length)
    }
}
#endif
