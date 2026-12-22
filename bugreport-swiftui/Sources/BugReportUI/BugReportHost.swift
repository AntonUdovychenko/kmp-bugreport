import SwiftUI
internal import BugReportCore

extension View {
    /// Adds in-app bug reporting on top of this view — the SwiftUI counterpart of the Compose
    /// `BugReportHost`, with the same form, editor and rules.
    ///
    /// When the form opens — from [BugReportController.open], or by itself when the user takes a
    /// screenshot on iOS (see [BugReportConfig.openOnSystemScreenshot]) — the window is captured and
    /// attached, and the user describes the problem in Markdown, marks up or crops images, adds more,
    /// and sends it through [sender]. Apply it to the root view, so the form covers the whole window.
    ///
    /// - Parameters:
    ///   - controller: opens and closes the form; keep it wherever the trigger is.
    ///   - config: limits, behaviour and colours.
    ///   - logs: read once when the form opens, so the logs describe the moment of the bug. Return nil
    ///     for none. When given, the form offers an opt-out checkbox.
    ///   - metadata: read when the report is sent — build number, environment, user id, ...
    ///   - sender: delivers the report. Throw to keep the draft and show an error; throw
    ///     [BugReportSendError] to show your own message.
    public func bugReportHost(
        controller: BugReportController,
        config: BugReportConfig = BugReportConfig(),
        logs: (() -> String?)? = nil,
        metadata: @escaping () -> [String: String] = { [:] },
        sender: @escaping (BugReport) async throws -> Void
    ) -> some View {
        modifier(BugReportHostModifier(controller: controller, config: config, logs: logs, metadata: metadata, sender: sender))
    }
}

private struct BugReportHostModifier: ViewModifier {
    @ObservedObject var controller: BugReportController
    let config: BugReportConfig
    let logs: (() -> String?)?
    let metadata: () -> [String: String]
    let sender: (BugReport) async throws -> Void

    @State private var window: WindowHandle?
    /// The opening whose capture is taken; the form shows only then, so it is never in the capture.
    @State private var readyGeneration: Int32 = 0
    @State private var editingIndex: Int?

    func body(content: Content) -> some View {
        let draft = controller.draft
        content
            .background(WindowReader { window = $0 })
            .overlay {
                ThemeProvider(theme: config.theme) {
                    ZStack {
                        if draft.isOpen && readyGeneration == draft.openGeneration {
                            if let index = editingIndex, index < draft.images.count {
                                ImageMarkupEditor(
                                    image: draft.images[index], penColor: config.penColor, penWidth: config.penWidth,
                                    onDone: { edited in
                                        draft.replaceImage(index: Int32(index), image: edited)
                                        editingIndex = nil
                                    },
                                    onCancel: { editingIndex = nil }
                                )
                                .transition(.opacity)
                            } else {
                                BugReportForm(controller: controller, config: config, onSubmit: submit, onEditImage: { editingIndex = $0 })
                                    .transition(.opacity)
                            }
                        }
                        LinkDialogLayer(model: controller.editor)
                        if draft.showSuccess {
                            SuccessDialog { draft.dismissSuccess() }
                        }
                    }
                    .animation(.easeOut(duration: 0.15), value: draft.isOpen && readyGeneration == draft.openGeneration)
                    .environment(\.bugReportTexts, .current)
                }
            }
            .onChange(of: draft.openGeneration) { _ in opened() }
            .onChange(of: draft.isOpen) { open in
                if !open {
                    editingIndex = nil
                    controller.editor.linkRequest = nil
                }
            }
            #if canImport(UIKit)
            .onReceive(NotificationCenter.default.publisher(for: UIApplication.userDidTakeScreenshotNotification)) { _ in
                if config.openOnSystemScreenshot && !controller.isOpen { controller.open() }
            }
            #endif
    }

    /// Once per opening: snapshot the logs, capture the window as it is (before the form is drawn
    /// over it), then show the form while the capture is scaled.
    private func opened() {
        let draft = controller.draft
        let generation = draft.openGeneration
        guard draft.isOpen else { return }
        draft.snapshotLogs(logs: logs?(), attachLogsByDefault: config.attachLogsByDefault)
        guard draft.shouldCapture(captureScreenshotOnOpen: config.captureScreenshotOnOpen, maxImages: Int32(config.maxImages)) else {
            readyGeneration = generation
            return
        }
        draft.captureStarted()
        let raw = Unchecked(window?.capture())
        readyGeneration = generation
        let maxDimension = config.maxImageDimension
        let maxImages = Int32(config.maxImages)
        Task {
            let screenshot = await Task.detached { Unchecked(raw.value?.redrawn(maxDimension: maxDimension)) }.value.value
            if draft.openGeneration == generation {
                draft.captureFinished(screenshot: screenshot, maxImages: maxImages)
            }
        }
    }

    private func submit() {
        let draft = controller.draft
        guard draft.beginSubmit() else { return }
        let images = Unchecked(draft.images)
        let quality = config.jpegQuality
        let showSuccess = config.showSuccessDialog
        Task {
            let encoded = await Task.detached { images.value.map { $0.jpegData(quality: quality) ?? Data() } }.value
            let report = BugReport(AppleBridge.shared.buildReport(draft: draft as! BugReportDraft<AnyObject>, encodedImages: encoded, metadata: metadata()))
            do {
                try await sender(report)
                draft.submitSucceeded(showSuccessDialog: showSuccess)
            } catch is CancellationError {
                draft.submitCancelled()
            } catch let error as BugReportSendError {
                draft.submitFailed(userMessage: error.userMessage)
            } catch {
                draft.submitFailed(userMessage: nil)
            }
        }
    }
}

/// Observes the editor itself: the host observes only the controller.
private struct LinkDialogLayer: View {
    @ObservedObject var model: RichTextModel

    var body: some View {
        if let request = model.linkRequest {
            LinkDialog(request: request, model: model)
        }
    }
}

private struct SuccessDialog: View {
    let onDismiss: () -> Void
    @Environment(\.bugReportTexts) private var texts

    var body: some View {
        MaterialAlertDialog(title: texts.core.sentTitle, onDismiss: onDismiss) {
            Text(texts.core.sentMessage)
        } buttons: {
            MaterialTextButton(title: texts.core.ok, action: onDismiss)
                .keyboardShortcut(.defaultAction)
        }
    }
}
