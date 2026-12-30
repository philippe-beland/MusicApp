import SwiftUI

/// Lists people whose first/last name hasn't been confirmed yet, with a best-guess
/// split the user can correct before saving. Saving keeps `name` in natural order.
struct ArtistNameReview: View {
    @Environment(DataProvider.self) private var dataProvider
    @Environment(\.dismiss) private var dismiss

    private struct Draft {
        var given: String
        var family: String
    }

    @State private var drafts: [UUID: Draft] = [:]
    @State private var pendingIDs: [UUID] = []
    @State private var loaded = false
    @State private var isSaving = false
    @State private var errorMessage: String?

    /// People with no stored family name, sorted by their guessed family name.
    static func needsReview(_ artists: [Artist]) -> [Artist] {
        artists
            .filter { $0.type == .person && ($0.familyName?.trimmedOrNil == nil) }
            .sorted { $0.sortKey.localizedStandardCompare($1.sortKey) == .orderedAscending }
    }

    var body: some View {
        NavigationStack {
            Group {
                if loaded && pendingIDs.isEmpty {
                    ContentUnavailableView("All names reviewed", systemImage: "checkmark.circle",
                                           description: Text("Every person has a first and last name."))
                } else {
                    List {
                        SwiftUI.Section {
                            ForEach(pendingIDs, id: \.self) { id in
                                if let artist = dataProvider.artists.first(where: { $0.id == id }) {
                                    row(for: artist)
                                }
                            }
                        } footer: {
                            Text("Names are shown as First Last and filed by last name. Fix any wrong guesses, then save.")
                        }
                        if let errorMessage {
                            SwiftUI.Section { Text(errorMessage).foregroundStyle(.red) }
                        }
                    }
                }
            }
            .navigationTitle("Review Artist Names")
            .toolbarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Close") { dismiss() }.disabled(isSaving)
                }
                ToolbarItem(placement: .confirmationAction) {
                    if isSaving {
                        ProgressView()
                    } else if !pendingIDs.isEmpty {
                        Button("Save All") { Task { await saveAll() } }
                            .fontWeight(.semibold)
                    }
                }
            }
            .onAppear(perform: load)
        }
    }

    private func row(for artist: Artist) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(artist.name)
                .font(.sans(12))
                .foregroundStyle(Theme.secondaryText)
            HStack {
                TextField("First name", text: binding(for: artist.id, \.given))
                TextField("Last name", text: binding(for: artist.id, \.family))
            }
            .textFieldStyle(.roundedBorder)
        }
        .padding(.vertical, 2)
    }

    private func binding(for id: UUID, _ keyPath: WritableKeyPath<Draft, String>) -> Binding<String> {
        Binding(
            get: { drafts[id]?[keyPath: keyPath] ?? "" },
            set: { drafts[id]?[keyPath: keyPath] = $0 }
        )
    }

    private func load() {
        guard !loaded else { return }
        let artists = Self.needsReview(dataProvider.artists)
        for artist in artists {
            let parts = ArtistNameParser.parse(artist.name)
            drafts[artist.id] = Draft(given: parts?.given ?? "", family: parts?.family ?? artist.name)
        }
        pendingIDs = artists.map(\.id)
        loaded = true
    }

    private func saveAll() async {
        isSaving = true
        errorMessage = nil
        var failures = 0
        for id in pendingIDs {
            guard var artist = dataProvider.artists.first(where: { $0.id == id }),
                  let draft = drafts[id], !draft.family.trimmed.isEmpty else { continue }
            artist.givenName = draft.given.trimmedOrNil
            artist.familyName = draft.family.trimmedOrNil
            do {
                try await dataProvider.saveArtist(artist)
                pendingIDs.removeAll { $0 == id }
            } catch {
                failures += 1
                errorMessage = error.localizedDescription
            }
        }
        if failures > 1 { errorMessage = "\(failures) artists couldn't be saved. Last error: \(errorMessage ?? "")" }
        isSaving = false
    }
}
