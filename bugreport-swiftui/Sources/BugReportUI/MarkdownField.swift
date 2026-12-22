import SwiftUI

/// A bordered rich-text field whose content becomes Markdown, with a formatting toolbar underneath.
/// Shortcuts: Cmd+B bold, Cmd+I italic, Cmd+K link (with a selection).
struct MarkdownField: View {
    @ObservedObject var model: RichTextModel
    let placeholder: String
    let minLines: Int
    @Environment(\.bugReportColors) private var colors

    var body: some View {
        VStack(spacing: 0) {
            ZStack(alignment: .topLeading) {
                if model.isEmpty {
                    Text(placeholder)
                        .font(Typography.bodyLarge)
                        .lineSpacing(Typography.bodyLargeLineHeight - 19)
                        .foregroundStyle(colors.onSurfaceVariant)
                        .allowsHitTesting(false)
                        .padding(.top, 2)
                }
                RichTextEditor(model: model, minLines: minLines)
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 10)
            Rectangle().fill(colors.outlineVariant).frame(height: 1)
            FormattingToolbar(model: model)
        }
        .clipShape(RoundedRectangle(cornerRadius: 8))
        .overlay(
            RoundedRectangle(cornerRadius: 8)
                .strokeBorder(model.isFocused ? colors.primary : colors.outline, lineWidth: model.isFocused ? 2 : 1)
        )
        .onAppear { model.setColors(colors) }
        .onChange(of: colors) { model.setColors($0) }
    }
}

private struct FormattingToolbar: View {
    @ObservedObject var model: RichTextModel
    @Environment(\.bugReportTexts) private var texts

    var body: some View {
        let state = model.toolbar
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 0) {
                ToolbarToggle(systemName: "bold", label: texts.core.bold, selected: state.style.bold) { model.toggle(.brBold) }
                    .keyboardShortcut("b", modifiers: .command)
                ToolbarToggle(systemName: "italic", label: texts.core.italic, selected: state.style.italic) { model.toggle(.brItalic) }
                    .keyboardShortcut("i", modifiers: .command)
                ToolbarToggle(systemName: "strikethrough", label: texts.core.strikethrough, selected: state.style.strike) { model.toggle(.brStrike) }
                ToolbarToggle(systemName: "chevron.left.forwardslash.chevron.right", label: texts.core.code, selected: state.style.code) { model.toggle(.brCode) }
                ToolbarDivider()
                ToolbarToggle(systemName: "link", label: texts.core.insertLink, selected: state.isLink) { model.requestLink() }
                    .keyboardShortcut("k", modifiers: .command)
                if state.isLink {
                    ToolbarToggle(systemName: "personalhotspot.slash", label: texts.core.removeLink, selected: false) { model.removeLink() }
                }
                ToolbarDivider()
                ToolbarToggle(systemName: "list.bullet", label: texts.core.bulletedList, selected: state.list == .bullet) { model.toggleList(.bullet) }
                ToolbarToggle(systemName: "list.number", label: texts.core.numberedList, selected: state.list == .number) { model.toggleList(.number) }
            }
            .padding(.horizontal, 4)
            .padding(.vertical, 2)
        }
    }
}

private struct ToolbarToggle: View {
    let systemName: String
    let label: String
    let selected: Bool
    let action: () -> Void
    @Environment(\.bugReportColors) private var colors

    var body: some View {
        Button(action: action) {
            Image(systemName: systemName)
                .font(.system(size: 15, weight: .medium))
                .foregroundStyle(selected ? colors.onSurface : colors.onSurfaceVariant)
                .frame(width: 40, height: 40)
                .background(selected ? colors.surfaceVariant : .clear, in: RoundedRectangle(cornerRadius: 6))
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        #if os(macOS)
        // Unfocusable so a click keeps the text view's focus and selection (iOS buttons never take it).
        .focusable(false)
        #endif
        .padding(2)
        .accessibilityLabel(label)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}

private struct ToolbarDivider: View {
    @Environment(\.bugReportColors) private var colors

    var body: some View {
        Rectangle().fill(colors.outlineVariant).frame(width: 1, height: 24).padding(.horizontal, 4)
    }
}

/// Insert or edit a link: the text (when nothing was selected) and the URL.
struct LinkDialog: View {
    let request: LinkRequest
    let model: RichTextModel
    @Environment(\.bugReportTexts) private var texts
    @State private var text: String
    @State private var url = ""
    @FocusState private var textFocused: Bool
    @FocusState private var urlFocused: Bool

    init(request: LinkRequest, model: RichTextModel) {
        self.request = request
        self.model = model
        _text = State(initialValue: request.selectedText)
    }

    private var isEditingExisting: Bool { request.existingLink != nil }
    private var canSubmit: Bool { !url.trimmingCharacters(in: .whitespaces).isEmpty }

    var body: some View {
        MaterialAlertDialog(
            title: isEditingExisting ? texts.core.editLink : texts.core.insertLink,
            onDismiss: { model.closeLinkDialog() }
        ) {
            VStack(spacing: 16) {
                OutlinedField(
                    label: texts.core.linkText, text: $text,
                    enabled: request.selectedText.isEmpty && !isEditingExisting,
                    onSubmit: { urlFocused = true }, focused: $textFocused
                )
                OutlinedField(
                    label: texts.core.linkUrl, text: $url, placeholder: "https://", isURL: true,
                    onSubmit: submit, focused: $urlFocused
                )
            }
            .padding(.top, 8)
        } buttons: {
            MaterialTextButton(title: texts.core.cancel) { model.closeLinkDialog() }
                .keyboardShortcut(.cancelAction)
            MaterialTextButton(title: texts.core.ok, enabled: canSubmit, action: submit)
        }
        .onAppear {
            // The text view would otherwise keep the keyboard, and a paste would land in it.
            DispatchQueue.main.async { urlFocused = true }
        }
    }

    private func submit() {
        guard canSubmit else { return }
        model.applyLink(request, text: text, url: url)
    }
}
