import SwiftUI
internal import BugReportCore

private let formMaxWidth: CGFloat = 560
private let thumbnailSize: CGFloat = 80

/// The report form: header, Markdown description, images, log opt-in. A centred rounded card over a
/// scrim, or — full screen — a surface over the whole window, padded for the safe area. A port of the
/// Compose `BugReportForm`, element for element.
struct BugReportForm: View {
    @ObservedObject var controller: BugReportController
    let config: BugReportConfig
    let onSubmit: () -> Void
    let onEditImage: (Int) -> Void
    @Environment(\.bugReportColors) private var colors

    var body: some View {
        if config.displayMode == .fullScreen {
            ZStack(alignment: .top) {
                colors.surface.ignoresSafeArea()
                ScrollView(.vertical) {
                    content(minLines: 10)
                        .frame(maxWidth: formMaxWidth)
                        .frame(maxWidth: .infinity)
                }
            }
        } else {
            ZStack {
                // Closing discards the draft, so a stray tap beside the form must not close it.
                Scrim()
                FittingScrollView {
                    content(minLines: 5)
                }
                .background(colors.surface)
                .clipShape(RoundedRectangle(cornerRadius: 16))
                .frame(maxWidth: formMaxWidth)
                .padding(16)
            }
        }
    }

    private func content(minLines: Int) -> some View {
        FormContent(controller: controller, config: config, minLines: minLines, onSubmit: onSubmit, onEditImage: onEditImage)
    }
}

private struct FormContent: View {
    @ObservedObject var controller: BugReportController
    let config: BugReportConfig
    let minLines: Int
    let onSubmit: () -> Void
    let onEditImage: (Int) -> Void
    @Environment(\.bugReportColors) private var colors
    @Environment(\.bugReportTexts) private var texts

    var body: some View {
        let draft = controller.draft
        let sending = draft.sending
        VStack(alignment: .leading, spacing: 0) {
            Header(controller: controller, onSubmit: onSubmit)
            Spacer().frame(height: 12)
            MarkdownField(model: controller.editor, placeholder: texts.core.descriptionPlaceholder, minLines: minLines)
            if let error = draft.error {
                Text(texts.message(for: error))
                    .font(Typography.bodySmall)
                    .foregroundStyle(colors.error)
                    .padding(.top, 8)
            }
            Spacer().frame(height: 12)
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(alignment: .top, spacing: 12) {
                    if draft.capturing { CapturingTile() }
                    ForEach(Array(draft.images.enumerated()), id: \.offset) { index, image in
                        Thumbnail(
                            image: image,
                            enabled: !sending,
                            onClick: { onEditImage(index) },
                            onRemove: { draft.removeImage(index: Int32(index)) }
                        )
                    }
                    if config.allowImagePicking && draft.canAddImages(maxImages: Int32(config.maxImages)) {
                        AddImageTile(controller: controller, config: config)
                    }
                }
            }
            if draft.logsSnapshot != nil {
                Button {
                    draft.includeLogs.toggle()
                } label: {
                    HStack(spacing: 0) {
                        MaterialCheckbox(checked: draft.includeLogs, enabled: !sending)
                        Text(texts.core.attachLogs)
                            .font(Typography.bodyMedium)
                            .foregroundStyle(colors.onSurface)
                            .padding(.trailing, 12)
                    }
                    .contentShape(RoundedRectangle(cornerRadius: 8))
                }
                .buttonStyle(.plain)
                .disabled(sending)
                .padding(.top, 8)
            }
        }
        .padding(16)
    }
}

private struct Header: View {
    @ObservedObject var controller: BugReportController
    let onSubmit: () -> Void
    @Environment(\.bugReportColors) private var colors
    @Environment(\.bugReportTexts) private var texts

    var body: some View {
        let draft = controller.draft
        HStack(spacing: 0) {
            MaterialIconButton(systemName: "xmark", label: texts.core.close, enabled: !draft.sending, color: colors.onSurface) {
                controller.dismiss()
            }
            .keyboardShortcut(.cancelAction)
            Text(texts.core.title)
                .font(Typography.titleLarge)
                .foregroundStyle(colors.onSurface)
                .multilineTextAlignment(.center)
                .frame(maxWidth: .infinity)
            if draft.sending {
                MaterialSpinner().frame(width: 48, height: 48)
            } else {
                // Material's Send points right; the SF paper plane points up and to the right.
                MaterialIconButton(
                    systemName: "paperplane.fill", label: texts.core.send, enabled: draft.canSend,
                    rotation: .degrees(45), color: colors.onSurface, action: onSubmit
                )
                .keyboardShortcut(.return, modifiers: .command)
            }
        }
    }
}

private struct Thumbnail: View {
    let image: PlatformImage
    let enabled: Bool
    let onClick: () -> Void
    let onRemove: () -> Void
    @Environment(\.bugReportColors) private var colors
    @Environment(\.bugReportTexts) private var texts

    var body: some View {
        ZStack(alignment: .topTrailing) {
            Button(action: onClick) {
                Image(platformImage: image)
                    .resizable()
                    .scaledToFill()
                    .frame(width: thumbnailSize, height: thumbnailSize)
                    .clipShape(RoundedRectangle(cornerRadius: 8))
                    .contentShape(RoundedRectangle(cornerRadius: 8))
            }
            .buttonStyle(.plain)
            .disabled(!enabled)
            .accessibilityLabel(texts.core.screenshot)
            .padding(.top, 8)
            .padding(.trailing, 8)
            if enabled {
                Button(action: onRemove) {
                    Image(systemName: "xmark")
                        .font(.system(size: 10, weight: .bold))
                        .foregroundStyle(colors.onPrimary)
                        .frame(width: 24, height: 24)
                        .background(colors.primary, in: Circle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(texts.core.removeImage)
            }
        }
        .frame(width: thumbnailSize + 8, height: thumbnailSize + 8)
    }
}

private struct CapturingTile: View {
    @Environment(\.bugReportColors) private var colors

    var body: some View {
        MaterialSpinner()
            .frame(width: thumbnailSize, height: thumbnailSize)
            .background(colors.surfaceVariant, in: RoundedRectangle(cornerRadius: 8))
            .padding(.top, 8)
    }
}

/// The "+" tile: the photo picker on iOS, an open panel on macOS.
private struct AddImageTile: View {
    @ObservedObject var controller: BugReportController
    let config: BugReportConfig
    @Environment(\.bugReportColors) private var colors
    @Environment(\.bugReportTexts) private var texts

    var body: some View {
        ImagePickerButton(
            limit: Int(controller.draft.pickerLimit(maxImages: Int32(config.maxImages))),
            maxDimension: config.maxImageDimension
        ) { images, failures in
            controller.draft.addPicked(images: images, failures: Int32(failures), maxImages: Int32(config.maxImages))
        } label: {
            Image(systemName: "photo.badge.plus")
                .font(.system(size: 20))
                .foregroundStyle(colors.onSurfaceVariant)
                .frame(width: thumbnailSize, height: thumbnailSize)
                .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(colors.outline, lineWidth: 1))
                .contentShape(RoundedRectangle(cornerRadius: 8))
        }
        .accessibilityLabel(texts.core.addImage)
        .padding(.top, 8)
    }
}
