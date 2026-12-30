import SwiftUI
import AVFoundation
import MediaPlayer

enum PlaybackSpeed: CaseIterable, Identifiable {
    case half, twoThirds, threeQuarters, ninety, normal, oneAndQuarter, oneAndHalf, double

    var id: Float { rate }

    var rate: Float {
        switch self {
        case .half: 0.5
        case .twoThirds: 0.67
        case .threeQuarters: 0.75
        case .ninety: 0.9
        case .normal: 1.0
        case .oneAndQuarter: 1.25
        case .oneAndHalf: 1.5
        case .double: 2.0
        }
    }

    var label: String {
        switch self {
        case .half: "0.5x"
        case .twoThirds: "0.67x"
        case .threeQuarters: "0.75x"
        case .ninety: "0.9x"
        case .normal: "1x"
        case .oneAndQuarter: "1.25x"
        case .oneAndHalf: "1.5x"
        case .double: "2x"
        }
    }

    static func label(for rate: Float) -> String {
        allCases.first { $0.rate == rate }?.label ?? String(format: "%.2fx", rate)
    }
}

@Observable
class AudioPlayerManager {
    private var player: AVPlayer?
    private var timeObserver: Any?
    private var endObserver: NSObjectProtocol?
    private var remoteCommandsConfigured = false

    var isPlaying = false
    var isLoaded = false
    var currentTime: Double = 0
    var duration: Double = 0
    var playbackRate: Float = 1.0

    var volume: Float = 1.0
    var nowPlayingPiece: Piece?
    var nowPlayingWork: Work?

    init() {
        configureAudioSession()
        configureRemoteCommands()
    }

    private func configureAudioSession() {
        #if os(iOS)
        let session = AVAudioSession.sharedInstance()
        do {
            try session.setCategory(.playback, mode: .default)
            try session.setActive(true)
        } catch {
            print("[Audio] Failed to configure audio session: \(error)")
        }
        #endif
    }

    private func configureRemoteCommands() {
        guard !remoteCommandsConfigured else { return }
        remoteCommandsConfigured = true

        let center = MPRemoteCommandCenter.shared()

        center.playCommand.addTarget { [weak self] _ in
            self?.playPause()
            return .success
        }
        center.pauseCommand.addTarget { [weak self] _ in
            self?.playPause()
            return .success
        }
        center.togglePlayPauseCommand.addTarget { [weak self] _ in
            self?.playPause()
            return .success
        }
        center.nextTrackCommand.addTarget { [weak self] _ in
            self?.skipForward()
            return .success
        }
        center.previousTrackCommand.addTarget { [weak self] _ in
            self?.skipBackward()
            return .success
        }
        center.changePlaybackPositionCommand.addTarget { [weak self] event in
            guard let self,
                  let posEvent = event as? MPChangePlaybackPositionCommandEvent else { return .commandFailed }
            let fraction = self.duration > 0 ? posEvent.positionTime / self.duration : 0
            self.seek(to: fraction)
            return .success
        }
    }

    private var cachedArtwork: MPMediaItemArtwork?
    private var cachedArtworkURL: URL?

    private func updateNowPlayingInfo() {
        var info = [String: Any]()
        if let piece = nowPlayingPiece {
            info[MPMediaItemPropertyTitle] = piece.title
        }
        if let work = nowPlayingWork {
            info[MPMediaItemPropertyArtist] = work.artist.name
            info[MPMediaItemPropertyAlbumTitle] = work.title
        }
        info[MPNowPlayingInfoPropertyElapsedPlaybackTime] = currentTime
        info[MPMediaItemPropertyPlaybackDuration] = duration
        info[MPNowPlayingInfoPropertyPlaybackRate] = isPlaying ? Double(playbackRate) : 0.0

        if let artwork = cachedArtwork {
            info[MPMediaItemPropertyArtwork] = artwork
        }

        MPNowPlayingInfoCenter.default().nowPlayingInfo = info
    }

    private func loadArtwork() {
        guard let url = nowPlayingWork?.artworkURL else {
            cachedArtwork = nil
            cachedArtworkURL = nil
            return
        }
        // Don't reload if already cached for this URL
        guard url != cachedArtworkURL else { return }
        cachedArtworkURL = url

        Task {
            do {
                let (data, _) = try await URLSession.shared.data(from: url)
                guard let pixels = ImageDecoding.cgImage(from: data) else { return }
                let size = CGSize(width: pixels.width, height: pixels.height)
                #if canImport(UIKit)
                let image = UIImage(cgImage: pixels)
                #else
                let image = NSImage(cgImage: pixels, size: size)
                #endif
                let artwork = MPMediaItemArtwork(boundsSize: size) { _ in image }
                await MainActor.run {
                    self.cachedArtwork = artwork
                    self.updateNowPlayingInfo()
                }
            } catch {
                print("[Audio] Failed to load artwork: \(error)")
            }
        }
    }

    /// Play a piece's first audio file. Toggles play/pause if already playing this piece.
    func play(piece: Piece, work: Work) {
        if nowPlayingPiece?.id == piece.id {
            playPause()
            return
        }
        guard let audioFile = piece.files?.first(where: { $0.sourceType == .audio }),
              let url = audioFile.storageURL else { return }
        load(url: url)
        nowPlayingPiece = piece
        nowPlayingWork = work
        loadArtwork()
        updateNowPlayingInfo()
        playPause()
    }

    func load(url: URL) {
        stop()
        let item = AVPlayerItem(url: url)
        player = AVPlayer(playerItem: item)
        player?.volume = volume
        isLoaded = true

        // Observe duration once ready
        Task { @MainActor in
            guard let item = player?.currentItem else { return }
            let dur = try? await item.asset.load(.duration)
            if let dur, dur.isNumeric {
                duration = CMTimeGetSeconds(dur)
            }
        }

        // Periodic time updates
        timeObserver = player?.addPeriodicTimeObserver(
            forInterval: CMTime(seconds: 0.25, preferredTimescale: 600),
            queue: .main
        ) { [weak self] time in
            self?.currentTime = CMTimeGetSeconds(time)
            // Save position and update Now Playing every few seconds
            if let self, Int(self.currentTime) % 3 == 0 {
                self.saveState()
                self.updateNowPlayingInfo()
            }
        }

        // Auto-advance when piece ends
        endObserver = NotificationCenter.default.addObserver(
            forName: .AVPlayerItemDidPlayToEndTime,
            object: item,
            queue: .main
        ) { [weak self] _ in
            self?.playNextInWork()
        }
    }

    /// Advance to the next piece in the current work, or stop if at the end.
    private func playNextInWork() {
        guard let work = nowPlayingWork,
              let currentPiece = nowPlayingPiece else {
            stop()
            return
        }
        // Tracks follow each other within one edition, not across the work's editions.
        let siblings = work.pieces(in: currentPiece.editionId)
        guard let currentIndex = siblings.firstIndex(where: { $0.id == currentPiece.id }),
              currentIndex + 1 < siblings.count else {
            // End of edition — stop playback
            stop()
            return
        }
        let nextPiece = siblings[currentIndex + 1]
        // Only advance if the next piece has audio
        guard nextPiece.files?.contains(where: { $0.sourceType == .audio }) == true else {
            stop()
            return
        }
        play(piece: nextPiece, work: work)
    }

    func playPause() {
        guard let player else { return }
        if isPlaying {
            player.pause()
        } else {
            player.rate = playbackRate
        }
        isPlaying.toggle()
        updateNowPlayingInfo()
    }

    func setRate(_ rate: Float) {
        playbackRate = rate
        if isPlaying {
            player?.rate = rate
        }
    }

    func setVolume(_ value: Float) {
        volume = value
        player?.volume = value
    }

    func seek(to fraction: Double) {
        guard duration > 0 else { return }
        let target = CMTime(seconds: fraction * duration, preferredTimescale: 600)
        player?.seek(to: target)
    }

    /// Skip to the previous piece, or restart if more than 3 seconds in.
    func skipBackward() {
        if currentTime > 3 {
            player?.seek(to: .zero)
            return
        }
        guard let work = nowPlayingWork,
              let currentPiece = nowPlayingPiece,
              case let siblings = work.pieces(in: currentPiece.editionId),
              let currentIndex = siblings.firstIndex(where: { $0.id == currentPiece.id }),
              currentIndex > 0 else {
            player?.seek(to: .zero)
            return
        }
        let prevPiece = siblings[currentIndex - 1]
        guard prevPiece.files?.contains(where: { $0.sourceType == .audio }) == true else { return }
        play(piece: prevPiece, work: work)
    }

    /// Skip to the next piece in the work.
    func skipForward() {
        playNextInWork()
    }

    func stop() {
        player?.pause()
        if let observer = timeObserver {
            player?.removeTimeObserver(observer)
        }
        if let observer = endObserver {
            NotificationCenter.default.removeObserver(observer)
        }
        timeObserver = nil
        endObserver = nil
        player = nil
        isPlaying = false
        isLoaded = false
        currentTime = 0
        duration = 0
        nowPlayingPiece = nil
        nowPlayingWork = nil
        cachedArtwork = nil
        cachedArtworkURL = nil
        MPNowPlayingInfoCenter.default().nowPlayingInfo = nil
        clearSavedState()
    }

    // MARK: - Persistence

    private enum Keys {
        static let pieceID = "player.pieceID"
        static let workID = "player.workID"
        static let position = "player.position"
    }

    func saveState() {
        guard let pieceID = nowPlayingPiece?.id,
              let workID = nowPlayingWork?.id else { return }
        UserDefaults.standard.set(pieceID.uuidString, forKey: Keys.pieceID)
        UserDefaults.standard.set(workID.uuidString, forKey: Keys.workID)
        UserDefaults.standard.set(currentTime, forKey: Keys.position)
    }

    private func clearSavedState() {
        UserDefaults.standard.removeObject(forKey: Keys.pieceID)
        UserDefaults.standard.removeObject(forKey: Keys.workID)
        UserDefaults.standard.removeObject(forKey: Keys.position)
    }

    /// Restore the last played piece without auto-playing. Call after data is loaded.
    func restoreState(from works: [Work]) {
        guard let pieceString = UserDefaults.standard.string(forKey: Keys.pieceID),
              let workString = UserDefaults.standard.string(forKey: Keys.workID),
              let pieceID = UUID(uuidString: pieceString),
              let workID = UUID(uuidString: workString),
              let work = works.first(where: { $0.id == workID }),
              let piece = work.pieces.first(where: { $0.id == pieceID }),
              let audioFile = piece.files?.first(where: { $0.sourceType == .audio }),
              let url = audioFile.storageURL else { return }

        let savedPosition = UserDefaults.standard.double(forKey: Keys.position)

        load(url: url)
        nowPlayingPiece = piece
        nowPlayingWork = work
        loadArtwork()

        // Seek to saved position once duration is known
        Task { @MainActor in
            // Wait briefly for the player item to be ready
            try? await Task.sleep(for: .milliseconds(500))
            if savedPosition > 0 && duration > 0 {
                let target = CMTime(seconds: min(savedPosition, duration), preferredTimescale: 600)
                await player?.seek(to: target)
            }
        }
    }
}

// MARK: - Now Playing (expanded player, presented from the mini bar)

struct NowPlayingView: View {
    let manager: AudioPlayerManager
    @Environment(\.dismiss) private var dismiss

    private var hue: Double {
        Theme.stableHue(for: manager.nowPlayingWork?.title ?? manager.nowPlayingPiece?.title ?? "")
    }

    var body: some View {
        VStack(spacing: 22) {
            // Top bar: collapse + label
            HStack {
                Button { dismiss() } label: {
                    Image(systemName: "chevron.down")
                        .font(.system(size: 17, weight: .semibold))
                        .foregroundStyle(Theme.secondaryText)
                }
                Spacer()
                Text("NOW PLAYING")
                    .font(.mono(10, .medium))
                    .tracking(2)
                    .foregroundStyle(Theme.secondaryText)
                Spacer()
                // Symmetry spacer
                Image(systemName: "chevron.down")
                    .font(.system(size: 17, weight: .semibold))
                    .opacity(0)
            }
            .padding(.horizontal, 20)
            .padding(.top, 16)

            Spacer(minLength: 0)

            // Artwork
            HueArtwork(hue: hue, size: 240, cornerRadius: 16, imageURL: manager.nowPlayingWork?.artworkURL)
                .shadow(color: .black.opacity(0.18), radius: 24, y: 12)

            // Title
            VStack(spacing: 4) {
                Text(manager.nowPlayingPiece?.title ?? "")
                    .font(.serif(22, .bold))
                    .foregroundStyle(Theme.primaryText)
                    .multilineTextAlignment(.center)
                if let work = manager.nowPlayingWork {
                    Text("\(work.artist.name) · \(work.title)")
                        .font(.sans(13))
                        .foregroundStyle(Theme.secondaryText)
                        .multilineTextAlignment(.center)
                }
            }
            .padding(.horizontal, 24)

            // Scrubber
            VStack(spacing: 6) {
                SeekBar(manager: manager, height: 5)
                HStack {
                    Text(formatTime(manager.currentTime))
                    Spacer()
                    Text("-\(formatTime(max(0, manager.duration - manager.currentTime)))")
                }
                .font(.mono(11))
                .foregroundStyle(Theme.secondaryText)
            }
            .padding(.horizontal, 24)

            // Transport
            HStack(spacing: 48) {
                Button { manager.skipBackward() } label: {
                    Image(systemName: "backward.fill").font(.system(size: 24))
                }
                Button { manager.playPause() } label: {
                    Image(systemName: manager.isPlaying ? "pause.fill" : "play.fill")
                        .font(.system(size: 40, weight: .semibold))
                }
                Button { manager.skipForward() } label: {
                    Image(systemName: "forward.fill").font(.system(size: 24))
                }
            }
            .foregroundStyle(Theme.accent)

            Spacer(minLength: 0)

            // Advanced controls: playback rate + volume
            VStack(spacing: 18) {
                HStack {
                    Text("Playback Speed")
                        .font(.sans(12))
                        .foregroundStyle(Theme.secondaryText)
                    Spacer()
                    SpeedMenuView(manager: manager)
                }
                HStack(spacing: 10) {
                    Image(systemName: "speaker.fill")
                        .font(.system(size: 12))
                        .foregroundStyle(Theme.secondaryText)
                    VolumeSliderView(manager: manager)
                }
            }
            .padding(.horizontal, 24)
            .padding(.bottom, 28)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Theme.background.ignoresSafeArea())
    }
}

// MARK: - Mini player bar (global bar)

struct MiniPlayerBar: View {
    let manager: AudioPlayerManager
    /// Tap-to-expand handler. When nil, the bar body isn't tappable (e.g. inside the PDF viewer).
    var onExpand: (() -> Void)?

    private var hue: Double {
        Theme.stableHue(for: manager.nowPlayingWork?.title ?? manager.nowPlayingPiece?.title ?? "")
    }

    var body: some View {
        VStack(spacing: 0) {
            // Slim progress bar
            SeekBar(manager: manager, height: 3)

            HStack(spacing: 12) {
                // Artwork + title — tap to expand
                Button {
                    onExpand?()
                } label: {
                    HStack(spacing: 10) {
                        HueArtwork(
                            hue: hue,
                            size: 40,
                            cornerRadius: 7,
                            imageURL: manager.nowPlayingWork?.artworkURL
                        )

                        if let piece = manager.nowPlayingPiece {
                            VStack(alignment: .leading, spacing: 1) {
                                Text(piece.title)
                                    .font(.serif(13, .bold))
                                    .foregroundStyle(Theme.primaryText)
                                    .lineLimit(1)
                                if let work = manager.nowPlayingWork {
                                    Text("\(work.artist.name) · \(work.title)")
                                        .font(.sans(10))
                                        .foregroundStyle(Theme.secondaryText)
                                        .lineLimit(1)
                                }
                            }
                        }

                        Spacer(minLength: 0)
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .disabled(onExpand == nil)

                // Transport
                HStack(spacing: 18) {
                    Button { manager.skipBackward() } label: {
                        Image(systemName: "backward.fill").font(.system(size: 15))
                    }
                    Button { manager.playPause() } label: {
                        Image(systemName: manager.isPlaying ? "pause.fill" : "play.fill")
                            .font(.system(size: 20, weight: .semibold))
                    }
                    Button { manager.skipForward() } label: {
                        Image(systemName: "forward.fill").font(.system(size: 15))
                    }
                }
                .foregroundStyle(Theme.accent)
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 8)
        }
        .background(.regularMaterial)
    }
}

// MARK: - Shared speed menu

struct SpeedMenuView: View {
    let manager: AudioPlayerManager

    var body: some View {
        Menu {
            ForEach(PlaybackSpeed.allCases) { speed in
                Button {
                    manager.setRate(speed.rate)
                } label: {
                    HStack {
                        Text(speed.label)
                        if manager.playbackRate == speed.rate {
                            Image(systemName: "checkmark")
                        }
                    }
                }
            }
        } label: {
            Text(PlaybackSpeed.label(for: manager.playbackRate))
                .font(.mono(12, .semibold))
                .foregroundStyle(Theme.accent)
                .padding(.horizontal, 12)
                .padding(.vertical, 5)
                .background(Theme.cardFill, in: Capsule())
        }
    }
}

// MARK: - Volume slider

struct VolumeSliderView: View {
    let manager: AudioPlayerManager

    var body: some View {
        HStack(spacing: 6) {
            Button {
                manager.setVolume(manager.volume == 0 ? 1.0 : 0)
            } label: {
                Image(systemName: volumeIcon)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .frame(width: 16)
            }
            .buttonStyle(.plain)

            Slider(value: Binding(
                get: { Double(manager.volume) },
                set: { manager.setVolume(Float($0)) }
            ), in: 0...1)
            .tint(Theme.accent)
        }
    }

    private var volumeIcon: String {
        if manager.volume == 0 { return "speaker.slash.fill" }
        if manager.volume < 0.33 { return "speaker.fill" }
        if manager.volume < 0.66 { return "speaker.wave.1.fill" }
        return "speaker.wave.3.fill"
    }
}

// MARK: - Seekable progress bar

struct SeekBar: View {
    let manager: AudioPlayerManager
    var height: CGFloat = 6

    @State private var isSeeking = false

    private var progress: Double {
        guard manager.duration > 0 else { return 0 }
        return manager.currentTime / manager.duration
    }

    private var barHeight: CGFloat {
        isSeeking ? height * 1.8 : height
    }

    var body: some View {
        GeometryReader { geo in
            ZStack(alignment: .leading) {
                Capsule()
                    .fill(Theme.divider)
                    .frame(height: barHeight)

                Capsule()
                    .fill(Theme.accent)
                    .frame(width: max(0, geo.size.width * progress), height: barHeight)

                // Thumb handle
                Circle()
                    .fill(Theme.accent)
                    .frame(width: isSeeking ? 20 : 12, height: isSeeking ? 20 : 12)
                    .shadow(radius: 2)
                    .offset(x: max(0, geo.size.width * progress - (isSeeking ? 10 : 6)))
            }
            .frame(height: 30)
            .contentShape(Rectangle())
            .gesture(
                DragGesture(minimumDistance: 0)
                    .onChanged { value in
                        isSeeking = true
                        let fraction = min(max(value.location.x / geo.size.width, 0), 1)
                        manager.seek(to: fraction)
                    }
                    .onEnded { _ in
                        isSeeking = false
                    }
            )
            .animation(.easeOut(duration: 0.15), value: isSeeking)
        }
        .frame(height: 30)
    }
}

// MARK: - Section Type Picker

struct SectionTypePicker: View {
    let genre: Genre
    let onSelect: (SectionType) -> Void

    private var types: [SectionType] {
        SectionType.types(for: genre)
    }

    var body: some View {
        ScrollView {
            VStack(spacing: 4) {
                ForEach(types, id: \.self) { type in
                    Button {
                        onSelect(type)
                    } label: {
                        Text(type.displayName)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(.horizontal, 12)
                            .padding(.vertical, 8)
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.vertical, 8)
        }
        .frame(width: 180, height: min(CGFloat(types.count) * 36 + 16, 400))
    }
}

// MARK: - Helpers

func formatTime(_ seconds: Double) -> String {
    guard seconds.isFinite && seconds >= 0 else { return "0:00" }
    let mins = Int(seconds) / 60
    let secs = Int(seconds) % 60
    return String(format: "%d:%02d", mins, secs)
}
