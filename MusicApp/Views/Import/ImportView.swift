import SwiftUI
import UniformTypeIdentifiers

/// Collects files/folders, lets the user correct the inferred artist/work/title, then imports them.
@MainActor
@Observable
final class ImportViewModel {
    var candidates: [ImportCandidate] = []
    var isImporting = false
    var pickerError: String?

    /// Security-scoped roots stay open until the sheet closes so folder contents remain readable.
    private var scopedURLs: [URL] = []

    var importableCount: Int {
        candidates.filter { $0.isImportable && !$0.isFinished }.count
    }

    func add(_ urls: [URL]) {
        for root in urls {
            if root.startAccessingSecurityScopedResource() { scopedURLs.append(root) }
            let isDir = (try? root.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) ?? false
            for file in isDir ? Self.files(in: root) : [root] {
                guard !candidates.contains(where: { $0.url == file }) else { continue }
                candidates.append(Self.candidate(for: file))
            }
        }
    }

    func stopAccess() {
        scopedURLs.forEach { $0.stopAccessingSecurityScopedResource() }
        scopedURLs = []
    }

    func remove(_ id: UUID) { candidates.removeAll { $0.id == id } }

    func runImport(then refresh: () async -> Void) async {
        isImporting = true
        for index in candidates.indices where candidates[index].isImportable && !candidates[index].isFinished {
            candidates[index].status = .importing
            do {
                candidates[index].status = .done(try await ImportService.importFile(candidates[index]))
            } catch {
                candidates[index].status = .failed(error.localizedDescription)
            }
        }
        isImporting = false
        await refresh()
    }

    private static func files(in folder: URL) -> [URL] {
        guard let e = FileManager.default.enumerator(
            at: folder, includingPropertiesForKeys: [.isRegularFileKey],
            options: [.skipsHiddenFiles, .skipsPackageDescendants]
        ) else { return [] }
        return (e.allObjects as? [URL] ?? [])
            .filter { (try? $0.resourceValues(forKeys: [.isRegularFileKey]).isRegularFile) == true }
            .filter { SourceType.from(pathExtension: $0.pathExtension) != nil }
            .sorted { $0.path.localizedStandardCompare($1.path) == .orderedAscending }
    }

    private static func candidate(for url: URL) -> ImportCandidate {
        let meta = FilenameMetadata(url: url)
        let type = SourceType.from(pathExtension: url.pathExtension)
        var status = ImportCandidate.Status.ready
        if type == nil {
            status = .unsupported("Unknown file type")
        } else if type?.bunnyFolder == nil {
            status = .unsupported("\(type!.importLabel) import isn't supported yet")
        }
        return ImportCandidate(
            url: url, sourceType: type,
            artist: meta.artistName, work: meta.workTitle, title: meta.title,
            pieceNumber: meta.pieceNumber, instrumentName: meta.instrumentName,
            status: status
        )
    }
}

extension ImportCandidate {
    var isFinished: Bool {
        if case .done = status { return true }
        return false
    }
}

struct ImportView: View {
    @Environment(DataProvider.self) private var dataProvider
    @Environment(\.dismiss) private var dismiss

    @State private var model = ImportViewModel()
    @State private var showingPicker = false

    var body: some View {
        NavigationStack {
            Group {
                if model.candidates.isEmpty {
                    emptyState
                } else {
                    list
                }
            }
            .background(Theme.background.ignoresSafeArea())
            .navigationTitle("Import")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Close") { dismiss() }.disabled(model.isImporting)
                }
                ToolbarItem(placement: .primaryAction) {
                    if model.isImporting {
                        ProgressView()
                    } else {
                        Menu {
                            Button { showingPicker = true } label: {
                                Label("Add Files or Folders", systemImage: "doc.badge.plus")
                            }
                            if model.importableCount > 0 {
                                Button { start() } label: {
                                    Label("Import \(model.importableCount)", systemImage: "square.and.arrow.down")
                                }
                            }
                        } label: {
                            Image(systemName: "ellipsis.circle")
                        }
                    }
                }
            }
            .safeAreaInset(edge: .bottom) {
                if model.importableCount > 0 && !model.isImporting {
                    Button(action: start) {
                        Text("Import \(model.importableCount) file\(model.importableCount == 1 ? "" : "s")")
                            .font(.headline)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 14)
                            .background(Theme.accent, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                            .foregroundStyle(Theme.accentOn)
                    }
                    .padding(.horizontal, 20)
                    .padding(.bottom, 8)
                }
            }
            .fileImporter(
                isPresented: $showingPicker,
                allowedContentTypes: [.item, .folder],
                allowsMultipleSelection: true
            ) { result in
                switch result {
                case .success(let urls): model.add(urls)
                case .failure(let error): model.pickerError = error.localizedDescription
                }
            }
            .alert("Couldn't open files", isPresented: .constant(model.pickerError != nil)) {
                Button("OK") { model.pickerError = nil }
            } message: {
                Text(model.pickerError ?? "")
            }
        }
        .interactiveDismissDisabled(model.isImporting)
        .onDisappear { model.stopAccess() }
    }

    private var emptyState: some View {
        VStack(spacing: 14) {
            Image(systemName: "square.and.arrow.down.on.square")
                .font(.system(size: 42))
                .foregroundStyle(Theme.tertiaryText)
            Text("Import music files")
                .font(.serif(22, .bold))
            Text("Audio, PDF scores, MusicXML, MuseScore and MIDI.\nFolders laid out as Artist / Work / Track are matched automatically.")
                .font(.subheadline)
                .multilineTextAlignment(.center)
                .foregroundStyle(Theme.secondaryText)
            Button("Choose Files or Folders") { showingPicker = true }
                .buttonStyle(.borderedProminent)
                .tint(Theme.accent)
        }
        .padding(32)
    }

    private var list: some View {
        List {
            ForEach($model.candidates) { $candidate in
                ImportRow(candidate: $candidate, editable: !model.isImporting)
            }
            .onDelete { offsets in
                guard !model.isImporting else { return }
                model.candidates.remove(atOffsets: offsets)
            }
        }
        .scrollContentBackground(.hidden)
    }

    private func start() {
        Task { await model.runImport { await dataProvider.loadAll() } }
    }
}

private struct ImportRow: View {
    @Binding var candidate: ImportCandidate
    let editable: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text(candidate.fileName)
                    .font(.subheadline.weight(.semibold))
                    .lineLimit(1)
                    .truncationMode(.middle)
                Spacer()
                if let type = candidate.sourceType {
                    Text(type.importLabel)
                        .font(.caption2.weight(.medium))
                        .padding(.horizontal, 6).padding(.vertical, 2)
                        .background(Theme.cardFill, in: Capsule())
                }
            }

            if candidate.isImportable && !candidate.isFinished {
                field("Artist", $candidate.artist)
                if candidate.sourceType != .artwork {
                    field("Work", $candidate.work)
                    field("Title", $candidate.title)
                } else {
                    field("Work", $candidate.work)
                }
            }

            statusLine
        }
        .padding(.vertical, 4)
    }

    private func field(_ label: String, _ text: Binding<String>) -> some View {
        HStack {
            Text(label).font(.caption).foregroundStyle(Theme.tertiaryText).frame(width: 44, alignment: .leading)
            TextField(label, text: text)
                .font(.subheadline)
                .disabled(!editable || candidate.status == .importing)
        }
    }

    @ViewBuilder private var statusLine: some View {
        switch candidate.status {
        case .ready:
            EmptyView()
        case .importing:
            HStack(spacing: 6) { ProgressView().controlSize(.small); Text("Importing…").font(.caption) }
        case .done(let message):
            Label(message, systemImage: "checkmark.circle.fill").font(.caption).foregroundStyle(.green)
        case .failed(let message):
            Label(message, systemImage: "exclamationmark.triangle.fill").font(.caption).foregroundStyle(.red)
        case .unsupported(let message):
            Label(message, systemImage: "slash.circle").font(.caption).foregroundStyle(Theme.tertiaryText)
        }
    }
}
