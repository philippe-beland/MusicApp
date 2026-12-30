import SwiftUI

struct SettingsView: View {
    @Environment(AuthManager.self) private var auth
    @Environment(DataProvider.self) private var dataProvider
    @State private var isRefreshing = false
    @State private var showScoreSpike = false
    @State private var showNameReview = false

    private var pieces: [Piece] {
        dataProvider.works.flatMap(\.pieces)
    }

    /// Pieces the user "owns" — i.e. that have at least one audio file attached.
    private var ownedCount: Int {
        pieces.filter { $0.files?.contains(where: { $0.sourceType == .audio }) ?? false }.count
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    Text("Settings")
                        .font(.serif(30, .bold))
                        .foregroundStyle(Theme.primaryText)

                    // Data group
                    VStack(spacing: 0) {
                        SettingsActionRow(title: "Refresh Data", isBusy: isRefreshing, action: refresh)
                        rowDivider
                        SettingsValueRow(title: "Pieces", value: "\(pieces.count)")
                        rowDivider
                        SettingsValueRow(title: "Owned", value: "\(ownedCount)")
                    }
                    .cardSurface(cornerRadius: 10)

                    let unreviewed = ArtistNameReview.needsReview(dataProvider.artists).count
                    if unreviewed > 0 {
                        SettingsActionRow(title: "Review artist names (\(unreviewed))") {
                            showNameReview = true
                        }
                        .cardSurface(cornerRadius: 10)
                    }

                    // TEMPORARY: swift-sheet-music spike (remove after Phase 0)
                    SettingsActionRow(title: "Score Spike (MusicXML / MuseScore)") {
                        showScoreSpike = true
                    }
                    .cardSurface(cornerRadius: 10)

                    // Account group
                    Button(role: .destructive) {
                        Task { await auth.signOut() }
                    } label: {
                        HStack {
                            Text("Sign Out")
                                .font(.sans(15))
                                .foregroundStyle(.red)
                            Spacer()
                        }
                        .padding(.horizontal, 14)
                        .padding(.vertical, 13)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .cardSurface(cornerRadius: 10)
                }
                .padding(.horizontal, 20)
                .padding(.top, 8)
                .padding(.bottom, 24)
            }
            .background(Theme.background.ignoresSafeArea())
            .hidesNavigationBar()
            .fullScreenCoverOrSheet(isPresented: $showScoreSpike) {
                ScoreSpikeView()
                    .overlay(alignment: .topLeading) {
                        Button("Close") { showScoreSpike = false }
                            .padding()
                    }
            }
        }
    }

    private var rowDivider: some View {
        Rectangle()
            .fill(Theme.divider)
            .frame(height: 1)
            .padding(.leading, 14)
    }

    private func refresh() {
        guard !isRefreshing else { return }
        isRefreshing = true
        Task {
            await dataProvider.loadAll()
            isRefreshing = false
        }
    }
}

// MARK: - Rows

/// A tappable settings row (no trailing value), with an optional busy spinner.
private struct SettingsActionRow: View {
    let title: String
    var isBusy: Bool = false
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack {
                Text(title)
                    .font(.sans(15))
                    .foregroundStyle(Theme.primaryText)
                Spacer()
                if isBusy {
                    ProgressView()
                        .controlSize(.small)
                }
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 13)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(isBusy)
    }
}

/// A settings row showing a right-aligned monospaced value.
private struct SettingsValueRow: View {
    let title: String
    let value: String

    var body: some View {
        HStack {
            Text(title)
                .font(.sans(15))
                .foregroundStyle(Theme.primaryText)
            Spacer()
            Text(value)
                .font(.mono(14))
                .foregroundStyle(Theme.secondaryText)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 13)
    }
}

#Preview {
    SettingsView()
        .environment(AuthManager())
        .environment(DataProvider())
}
