import SwiftUI
import UniformTypeIdentifiers

/// What a picture belongs to: a work's cover, one edition's own cover, or an artist's photo.
enum ArtworkTarget {
    case work(Work)
    /// An edition's own cover; the work's cover shows again when it is removed.
    case edition(WorkEdition, in: Work)
    case artist(Artist)

    var currentURL: URL? {
        switch self {
        case .work(let work): work.artworkURL
        case .edition(let edition, _): edition.artworkURL
        case .artist(let artist): artist.imageURL
        }
    }

    var name: String {
        switch self {
        case .work(let work): work.title
        case .edition(let edition, let work): "\(work.title) – \(edition.displayTitle)"
        case .artist(let artist): artist.name
        }
    }

    /// "cover" or "photo", for menus and messages.
    var noun: String {
        switch self {
        case .work, .edition: "cover"
        case .artist: "photo"
        }
    }
}

private struct ArtworkEditing: ViewModifier {
    let target: ArtworkTarget
    let showsBadge: Bool
    let badgeInset: CGFloat

    @Environment(DataProvider.self) private var dataProvider
    @State private var showingFiles = false
    @State private var confirmingRemoval = false
    @State private var isWorking = false
    @State private var isDropTargeted = false

    func body(content: Content) -> some View {
        content
            .overlay {
                if isWorking {
                    ProgressView()
                        .padding(14)
                        .background(.regularMaterial, in: Circle())
                }
            }
            .overlay { if isDropTargeted { dropHighlight } }
            // Images dragged in from Finder, Preview, a browser…
            .onDrop(of: [.image, .fileURL], isTargeted: $isDropTargeted) { providers in
                load(from: providers)
            }
            .overlay(alignment: .bottomTrailing) {
                if showsBadge && !isWorking { badge }
            }
            .contextMenu { actions }
            .fileImporter(isPresented: $showingFiles, allowedContentTypes: [.image]) { result in
                guard case .success(let url) = result else { return }
                let scoped = url.startAccessingSecurityScopedResource()
                defer { if scoped { url.stopAccessingSecurityScopedResource() } }
                if let data = try? Data(contentsOf: url) {
                    apply(data)
                } else {
                    dataProvider.actionError = "Couldn't open that image."
                }
            }
            .confirmationDialog("Remove \(target.noun)?", isPresented: $confirmingRemoval, titleVisibility: .visible) {
                Button("Remove \(target.noun.capitalized)", role: .destructive) { remove() }
                Button("Cancel", role: .cancel) {}
            } message: {
                Text("This deletes the \(target.noun) of “\(target.name)” from your library and from storage. It can't be undone.")
            }
    }

    // MARK: Menu

    private var badge: some View {
        Menu { actions } label: {
            Image(systemName: "camera.fill")
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(Theme.accentOn)
                .frame(width: 32, height: 32)
                .background(Theme.accent, in: Circle())
                .overlay { Circle().strokeBorder(.white.opacity(0.7), lineWidth: 1.5) }
                .shadow(color: .black.opacity(0.25), radius: 3, y: 1)
        }
        .padding(badgeInset)
        .accessibilityLabel("Change \(target.noun)")
    }

    @ViewBuilder private var actions: some View {
        Button { showingFiles = true } label: {
            Label("Choose from Files", systemImage: "folder")
        }
        // Always offered: SwiftUI builds this menu when the view renders, so checking the clipboard here
        // would miss anything copied afterwards. The clipboard is read when the item is chosen.
        Button { paste() } label: {
            Label("Paste Image", systemImage: "doc.on.clipboard")
        }
        if target.currentURL != nil {
            Button(role: .destructive) { confirmingRemoval = true } label: {
                Label("Remove \(target.noun.capitalized)", systemImage: "trash")
            }
        }
    }

    // MARK: Actions

    /// Outline shown while an image is dragged over the picture.
    @ViewBuilder private var dropHighlight: some View {
        switch target {
        case .artist:
            Circle()
                .fill(Theme.accentTint)
                .overlay { Circle().strokeBorder(Theme.accent, lineWidth: 3) }
        case .work, .edition:
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .fill(Theme.accentTint)
                .overlay { RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(Theme.accent, lineWidth: 3) }
        }
    }

    /// Takes the picture from the clipboard: an image copied from an app, or an image file copied in Finder.
    private func paste() {
        if !load(from: Clipboard.itemProviders) {
            dataProvider.actionError = "There's no image on the clipboard."
        }
    }

    /// Reads the first usable image from dragged or pasted items: image data, or else an image file.
    /// Returns false when nothing looks like an image, so the caller can say so.
    @discardableResult
    private func load(from providers: [NSItemProvider]) -> Bool {
        for provider in providers {
            if provider.hasItemConformingToTypeIdentifier(UTType.image.identifier) {
                provider.loadDataRepresentation(forTypeIdentifier: UTType.image.identifier) { data, _ in
                    Task { @MainActor in
                        if let data { apply(data) } else { dataProvider.actionError = "Couldn't read that image." }
                    }
                }
                return true
            }
            if provider.hasItemConformingToTypeIdentifier(UTType.fileURL.identifier) {
                _ = provider.loadObject(ofClass: URL.self) { url, _ in
                    let data: Data? = url.flatMap { url in
                        let scoped = url.startAccessingSecurityScopedResource()
                        defer { if scoped { url.stopAccessingSecurityScopedResource() } }
                        return try? Data(contentsOf: url)
                    }
                    Task { @MainActor in
                        if let data { apply(data) } else { dataProvider.actionError = "Couldn't open that file." }
                    }
                }
                return true
            }
        }
        return false
    }

    private func apply(_ data: Data) {
        run("save the \(target.noun)") {
            switch target {
            case .work(let work): try await dataProvider.setArtwork(of: work, imageData: data)
            case .edition(let edition, _): try await dataProvider.setArtwork(of: edition, imageData: data)
            case .artist(let artist): try await dataProvider.setImage(of: artist, imageData: data)
            }
        }
    }

    private func remove() {
        run("remove the \(target.noun)") {
            switch target {
            case .work(let work): try await dataProvider.removeArtwork(of: work)
            case .edition(let edition, _): try await dataProvider.removeArtwork(of: edition)
            case .artist(let artist): try await dataProvider.removeImage(of: artist)
            }
        }
    }

    private func run(_ action: String, _ work: @escaping () async throws -> Void) {
        isWorking = true
        Task {
            defer { isWorking = false }
            do { try await work() } catch { dataProvider.report(error, while: action) }
        }
    }
}

extension View {
    /// Lets a work's cover or an artist's photo be changed (Files, clipboard) or removed,
    /// from a right-click / long-press menu and, with `badge`, a small camera button.
    /// The picture comes from a file or the clipboard.
    func artworkEditing(_ target: ArtworkTarget, badge: Bool = false, badgeInset: CGFloat = 8) -> some View {
        modifier(ArtworkEditing(target: target, showsBadge: badge, badgeInset: badgeInset))
    }
}
