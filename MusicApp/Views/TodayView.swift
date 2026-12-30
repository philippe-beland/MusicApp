import SwiftUI

/// Landing screen: what to pick up next, built from the listening history and the status flags.
struct TodayView: View {
    @Environment(DataProvider.self) private var dataProvider
    @State private var showingSettings = false

    private var recent: [(piece: Piece, work: Work)] { dataProvider.recentlyListenedPieces() }

    /// Pieces heard but not yet analyzed, skipping the one already offered as "Continue".
    private var studyQueue: [(piece: Piece, work: Work)] {
        Array(recent.dropFirst().filter { !$0.piece.analyzed }.prefix(8))
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 28) {
                    if dataProvider.isLoading {
                        ProgressView().frame(maxWidth: .infinity).padding(.top, 60)
                    } else if let latest = recent.first {
                        continueSection(latest)

                        if !studyQueue.isEmpty { studySection }

                        let works = dataProvider.recentlyListenedWorks
                        if !works.isEmpty {
                            WorkCarousel(title: "Recently Listened", works: works)
                                .padding(.horizontal, -20)   // bleed to screen edges
                        }
                    } else {
                        ContentUnavailableView(
                            "Nothing yet",
                            systemImage: "headphones",
                            description: Text("Mark a piece as listened and it will show up here.")
                        )
                        .padding(.top, 40)
                    }
                }
                .padding(.horizontal, 20)
                .padding(.bottom, 24)
            }
            .artworkWash(url: recent.first?.work.artworkURL, key: recent.first?.work.title)
            .navigationTitle("Today")
            .toolbar {
                ToolbarItem(placement: .primaryAction) {
                    Button {
                        showingSettings = true
                    } label: {
                        Label("Settings", systemImage: "gearshape")
                    }
                }
            }
            .sheet(isPresented: $showingSettings) {
                SettingsView()
            }
        }
    }

    // MARK: Continue

    private func continueSection(_ item: (piece: Piece, work: Work)) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Continue")
                .font(.serif(20, .bold))
                .foregroundStyle(Theme.primaryText)

            NavigationLink {
                PieceDetailView(piece: item.piece, work: item.work)
            } label: {
                HStack(spacing: 14) {
                    HueArtwork(
                        hue: Theme.stableHue(for: item.work.title),
                        size: 72, cornerRadius: 10, imageURL: item.work.artworkURL
                    )
                    VStack(alignment: .leading, spacing: 4) {
                        Text(item.piece.title)
                            .font(.serif(17, .bold))
                            .foregroundStyle(Theme.primaryText)
                            .lineLimit(2)
                        Text("\(item.work.artist.name) · \(item.work.title)")
                            .font(.sans(13))
                            .foregroundStyle(Theme.secondaryText)
                            .lineLimit(1)
                        if let step = nextStep(for: item.piece) {
                            Text(step)
                                .font(.sans(13, .medium))
                                .foregroundStyle(Theme.accent)
                        }
                    }
                    Spacer(minLength: 0)
                    Image(systemName: "chevron.right")
                        .font(.footnote.weight(.semibold))
                        .foregroundStyle(Theme.tertiaryText)
                }
                .padding(14)
                .cardSurface(cornerRadius: 14)
            }
            .buttonStyle(.plain)
        }
    }

    /// The first status the piece hasn't reached, in study order.
    private func nextStep(for piece: Piece) -> String? {
        if !piece.scoreRead { return "Next: read the score" }
        if !piece.transcribed { return "Next: transcribe" }
        if !piece.analyzed { return "Next: analyze" }
        if piece.work?.workType == .album, !(piece.playedBass || piece.playedGuitar || piece.playedGuitarSolo) {
            return "Next: practice"
        }
        return nil
    }

    // MARK: Study queue

    private var studySection: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Ready to study")
                .font(.serif(20, .bold))
                .foregroundStyle(Theme.primaryText)

            VStack(spacing: 0) {
                ForEach(Array(studyQueue.enumerated()), id: \.element.piece.id) { index, item in
                    if index > 0 { Divider().padding(.leading, 70) }
                    NavigationLink {
                        PieceDetailView(piece: item.piece, work: item.work)
                    } label: {
                        HStack(spacing: 12) {
                            HueArtwork(
                                hue: Theme.stableHue(for: item.work.title),
                                size: 44, cornerRadius: 8, imageURL: item.work.artworkURL
                            )
                            VStack(alignment: .leading, spacing: 2) {
                                Text(item.piece.title)
                                    .font(.sans(16, .medium))
                                    .foregroundStyle(Theme.primaryText)
                                    .lineLimit(1)
                                Text(item.work.artist.name)
                                    .font(.sans(13))
                                    .foregroundStyle(Theme.secondaryText)
                                    .lineLimit(1)
                            }
                            Spacer(minLength: 0)
                            if let step = nextStep(for: item.piece) {
                                Text(step.replacingOccurrences(of: "Next: ", with: ""))
                                    .font(.sans(12))
                                    .foregroundStyle(Theme.tertiaryText)
                            }
                        }
                        .padding(12)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
            }
            .cardSurface(cornerRadius: 14)
        }
    }
}
