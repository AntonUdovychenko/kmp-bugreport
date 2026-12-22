import SwiftUI
#if canImport(PhotosUI) && canImport(UIKit)
import PhotosUI
#endif
import UniformTypeIdentifiers

/// Picks up to [limit] images — PhotosPicker on iOS, an open panel on macOS — and reports them
/// decoded, upright and scaled, with how many could not be read.
struct ImagePickerButton<Label: View>: View {
    let limit: Int
    let maxDimension: Int
    let onPicked: ([PlatformImage], Int) -> Void
    @ViewBuilder let label: Label

    #if canImport(UIKit)
    @State private var selection: [PhotosPickerItem] = []

    var body: some View {
        PhotosPicker(selection: $selection, maxSelectionCount: max(1, limit), matching: .images) {
            label
        }
        .buttonStyle(.plain)
        .onChange(of: selection) { items in
            guard !items.isEmpty else { return }
            selection = []
            Task {
                var images: [PlatformImage] = []
                var failures = 0
                for item in items.prefix(max(1, limit)) {
                    // HEIC, PNG, JPEG: UIImage reads them all, and redrawing applies the orientation.
                    if let data = try? await item.loadTransferable(type: Data.self),
                       let image = await Task.detached(operation: { Unchecked(PlatformImage.decode(data, maxDimension: maxDimension)) }).value.value {
                        images.append(image)
                    } else {
                        failures += 1
                    }
                }
                onPicked(images, failures)
            }
        }
    }
    #else
    @State private var importing = false

    var body: some View {
        Button { importing = true } label: { label }
            .buttonStyle(.plain)
            .fileImporter(isPresented: $importing, allowedContentTypes: [.image], allowsMultipleSelection: true) { result in
                guard case .success(let urls) = result, !urls.isEmpty else { return }
                Task {
                    var images: [PlatformImage] = []
                    var failures = 0
                    for url in urls.prefix(max(1, limit)) {
                        let image = await Task.detached { () -> Unchecked<PlatformImage?> in
                            let scoped = url.startAccessingSecurityScopedResource()
                            defer { if scoped { url.stopAccessingSecurityScopedResource() } }
                            guard let data = try? Data(contentsOf: url) else { return Unchecked(nil) }
                            return Unchecked(PlatformImage.decode(data, maxDimension: maxDimension))
                        }.value.value
                        if let image { images.append(image) } else { failures += 1 }
                    }
                    onPicked(images, failures)
                }
            }
    }
    #endif
}
