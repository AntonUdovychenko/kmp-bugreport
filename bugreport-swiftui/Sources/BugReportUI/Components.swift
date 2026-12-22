import SwiftUI

/*
 * Small Material 3 pieces the Compose form is built from, so the SwiftUI form matches it: icon
 * buttons, the checkbox, the progress indicator, alert dialogs and outlined text fields.
 */

/// Material's IconButton: a 24 pt icon centred in a 48 pt target, dimmed when disabled.
struct MaterialIconButton: View {
    let systemName: String
    let label: String
    var enabled = true
    var rotation: Angle = .zero
    var color: Color?
    let action: () -> Void
    @Environment(\.bugReportColors) private var colors

    var body: some View {
        Button(action: action) {
            Image(systemName: systemName)
                .font(.system(size: 18, weight: .medium))
                .rotationEffect(rotation)
                .foregroundStyle((color ?? colors.onSurfaceVariant).opacity(enabled ? 1 : 0.38))
                .frame(width: 48, height: 48)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(!enabled)
        .accessibilityLabel(label)
    }
}

/// Material's indeterminate CircularProgressIndicator.
struct MaterialSpinner: View {
    var size: CGFloat = 24
    @Environment(\.bugReportColors) private var colors
    @State private var spinning = false

    var body: some View {
        Circle()
            .trim(from: 0, to: 0.75)
            .stroke(colors.primary, style: StrokeStyle(lineWidth: size / 6, lineCap: .square))
            .frame(width: size - size / 6, height: size - size / 6)
            .rotationEffect(.degrees(spinning ? 360 : 0))
            .animation(.linear(duration: 1).repeatForever(autoreverses: false), value: spinning)
            .frame(width: size, height: size)
            .onAppear { spinning = true }
    }
}

/// Material's Checkbox: an 18 pt rounded square in a 48 pt target.
struct MaterialCheckbox: View {
    let checked: Bool
    var enabled = true
    @Environment(\.bugReportColors) private var colors

    var body: some View {
        ZStack {
            if checked {
                RoundedRectangle(cornerRadius: 2).fill(colors.primary)
                Image(systemName: "checkmark")
                    .font(.system(size: 12, weight: .bold))
                    .foregroundStyle(colors.onPrimary)
            } else {
                RoundedRectangle(cornerRadius: 2).strokeBorder(colors.onSurfaceVariant, lineWidth: 2)
            }
        }
        .frame(width: 18, height: 18)
        .opacity(enabled ? 1 : 0.38)
        .frame(width: 48, height: 48)
    }
}

/// Material's TextButton label.
struct MaterialTextButton: View {
    let title: String
    var enabled = true
    var color: Color?
    let action: () -> Void
    @Environment(\.bugReportColors) private var colors

    var body: some View {
        Button(action: action) {
            Text(title)
                .font(Typography.labelLarge)
                .foregroundStyle((color ?? colors.primary).opacity(enabled ? 1 : 0.38))
                .padding(.horizontal, 12)
                .frame(minHeight: 40)
                .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .disabled(!enabled)
    }
}

/// Material's AlertDialog over a scrim: title, content, and the buttons at the bottom end.
struct MaterialAlertDialog<Content: View, Buttons: View>: View {
    let title: String
    let onDismiss: () -> Void
    @ViewBuilder let content: Content
    @ViewBuilder let buttons: Buttons
    @Environment(\.bugReportColors) private var colors

    var body: some View {
        ZStack {
            Scrim().onTapGesture(perform: onDismiss)
            VStack(alignment: .leading, spacing: 16) {
                Text(title)
                    .font(Typography.headlineSmall)
                    .foregroundStyle(colors.onSurface)
                content
                    .font(Typography.bodyMedium)
                    .foregroundStyle(colors.onSurfaceVariant)
                HStack(spacing: 8) {
                    Spacer(minLength: 0)
                    buttons
                }
                .padding(.top, 8)
            }
            .padding(24)
            .frame(minWidth: 280, maxWidth: 560, alignment: .leading)
            .background(colors.surfaceContainerHigh, in: RoundedRectangle(cornerRadius: 28))
            .padding(.horizontal, 48)
        }
    }
}

/// The dimmed backdrop behind dialogs, over the whole window.
struct Scrim: View {
    var body: some View {
        Color.black.opacity(0.32).ignoresSafeArea().contentShape(Rectangle())
    }
}

/// Material's OutlinedTextField: a rounded outline, the label sitting in it.
struct OutlinedField: View {
    let label: String
    @Binding var text: String
    var placeholder = ""
    var enabled = true
    var isURL = false
    var onSubmit: () -> Void = {}
    @FocusState.Binding var focused: Bool
    @Environment(\.bugReportColors) private var colors

    var body: some View {
        ZStack(alignment: .topLeading) {
            TextField("", text: $text, prompt: Text(placeholder).foregroundColor(colors.onSurfaceVariant))
                .textFieldStyle(.plain)
                .font(Typography.bodyLarge)
                .foregroundStyle(colors.onSurface.opacity(enabled ? 1 : 0.38))
                .disabled(!enabled)
                .focused($focused)
                .autocorrectionDisabled(isURL)
                #if canImport(UIKit)
                .keyboardType(isURL ? .URL : .default)
                .textInputAutocapitalization(isURL ? .never : .sentences)
                .submitLabel(isURL ? .done : .next)
                #endif
                .onSubmit(onSubmit)
                .padding(.horizontal, 16)
                .frame(height: 56)
                .overlay(
                    RoundedRectangle(cornerRadius: 4)
                        .strokeBorder(focused ? colors.primary : colors.outline.opacity(enabled ? 1 : 0.38), lineWidth: focused ? 2 : 1)
                )
            Text(label)
                .font(Typography.bodySmall)
                .foregroundStyle(focused ? colors.primary : colors.onSurfaceVariant.opacity(enabled ? 1 : 0.38))
                .padding(.horizontal, 4)
                .background(colors.surfaceContainerHigh)
                .padding(.leading, 12)
                .offset(y: -8)
        }
    }
}

/// A vertical scroll view as tall as its content, up to what is offered — Compose's
/// `Modifier.verticalScroll` inside a wrap-content Surface.
struct FittingScrollView<Content: View>: View {
    @ViewBuilder let content: Content
    @State private var contentHeight: CGFloat = 0

    var body: some View {
        ScrollView(.vertical) {
            content.background(
                GeometryReader { proxy in
                    Color.clear.preference(key: HeightKey.self, value: proxy.size.height)
                }
            )
        }
        // As tall as the content (measured below), less when less is offered.
        .frame(maxHeight: max(contentHeight, 1))
        .onPreferenceChange(HeightKey.self) { contentHeight = $0 }
    }
}

private struct HeightKey: PreferenceKey {
    static let defaultValue: CGFloat = 0
    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) { value = max(value, nextValue()) }
}
