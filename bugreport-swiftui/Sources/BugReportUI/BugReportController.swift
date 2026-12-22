import SwiftUI
internal import BugReportCore

/// The handle an app uses to open the bug report form, e.g. from a "Report a bug" button.
///
/// A plain object: keep it wherever the trigger is and pass it to `.bugReportHost`. Use it from the
/// main thread. The rules behind it — what opening, adding images and sending do — are the shared
/// Kotlin `BugReportDraft`, the same one the Compose UI drives.
@MainActor
public final class BugReportController: ObservableObject {
    let text = TextDescription()
    let draft: BugReportDraft<PlatformImage>
    let editor = RichTextModel()
    private var observer: StateObserver?
    private var seenRevision: Int32 = 0

    public init() {
        draft = BugReportDraft(description: text)
        editor.onChange = { [text] paragraphs in
            text.update(
                markdown: MarkdownWriter.shared.markdown(paragraphs: paragraphs),
                plainText: MarkdownWriter.shared.plainText(paragraphs: paragraphs)
            )
        }
        observer = StateObserver { [weak self] in self?.stateChanged() }
    }

    deinit {
        observer?.close()
    }

    /// Whether the form (or its image editor) is showing.
    public var isOpen: Bool { draft.isOpen }

    /// Opens an empty report. Does nothing while one is already open.
    public func open() {
        draft.open()
    }

    /// Closes the form and discards the draft. Ignored while a report is being sent.
    public func dismiss() {
        draft.dismiss()
    }

    private func stateChanged() {
        // The draft cleared the description (opened, dismissed or sent): empty the editor too.
        if text.revision != seenRevision {
            seenRevision = text.revision
            editor.clear()
        }
        objectWillChange.send()
    }
}
