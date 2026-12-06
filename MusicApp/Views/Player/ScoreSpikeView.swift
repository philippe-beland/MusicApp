import SwiftUI
import UniformTypeIdentifiers
import SheetMusicCore
import SheetMusicLayout
import SheetMusicLayoutApple
import SheetMusicLoader
import SheetMusicUI

/// The kind of annotation placed by tapping the score. `.view` is plain reading.
private enum AnnotationTool: String, CaseIterable, Identifiable {
    case view, chord, roman, text, rehearsal

    var id: String { rawValue }

    var title: String {
        switch self {
        case .view: "View"
        case .chord: "Chord"
        case .roman: "Roman"
        case .text: "Note"
        case .rehearsal: "Mark"
        }
    }

    var symbol: String {
        switch self {
        case .view: "eye"
        case .chord: "guitars"
        case .roman: "textformat.123"
        case .text: "text.bubble"
        case .rehearsal: "flag"
        }
    }

    var prompt: String {
        switch self {
        case .view: ""
        case .chord: "Chord symbol"
        case .roman: "Roman numeral"
        case .text: "Note"
        case .rehearsal: "Rehearsal mark"
        }
    }

    var placeholder: String {
        switch self {
        case .view: ""
        case .chord: "Am7, F#m, Bb/D…"
        case .roman: "i, bVII, V7/iv…"
        case .text: "Any text"
        case .rehearsal: "A, B, Verse…"
        }
    }
}

/// A draft annotation anchored like a database row: staff, measure and tick, never a screen position.
private struct DraftAnnotation: Identifiable, Equatable {
    let id = UUID()
    var tool: AnnotationTool
    /// Address in the parsed (unfiltered) score.
    var staff: StaffAddress
    var measureIndex: Int
    var voiceIndex: Int
    var tick: Int
    var text: String
}

/// Phase 0 spike for swift-sheet-music. Throwaway: pick a local MusicXML / MXL / MuseScore file,
/// render it, and try placing annotations by tapping the score. They are merged into the score before layout.
struct ScoreSpikeView: View {
    @State private var showImporter = false
    /// The parsed file, never modified: annotations are applied to a copy.
    @State private var score: Score?
    /// What is actually rendered: `score` plus the draft annotations, minus tab staves.
    @State private var displayedScore: Score?
    /// Bumped whenever `displayedScore` changes, so the tappable view knows to relayout.
    @State private var revision = 0
    @State private var status = "Pick a .musicxml, .mxl, .mscx or .mscz file"
    @State private var diagnosticsCount = 0
    @State private var pageIndex = 0
    @State private var totalPages = 1
    @State private var paged = true
    /// The library draws tab staves as pitched staves (see Phase 0 notes), so hide them by default.
    @State private var hideTab = true

    // Annotation drafts
    @State private var tool: AnnotationTool = .view
    @State private var drafts: [DraftAnnotation] = []
    @State private var showAnnotations = true
    @State private var showList = false
    @State private var highlight: ScoreSelection = .none
    @State private var pending: DraftAnnotation?
    @State private var pendingText = ""

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                if let score = displayedScore {
                    if tool != .view {
                        TappableScoreView(score: score, revision: revision, selection: highlight, onTap: handleTap)
                    } else if paged {
                        PagedScoreView(
                            score: score,
                            pageIndex: $pageIndex,
                            totalPages: $totalPages
                        )
                    } else {
                        ScrollView([.vertical, .horizontal]) {
                            ScoreView(score: score)
                        }
                    }
                } else {
                    ContentUnavailableView("No score", systemImage: "music.note.list", description: Text(status))
                }

                Divider()
                HStack {
                    if tool != .view {
                        Text("Tap a note or rest to add: \(tool.prompt)").font(.caption)
                    } else {
                        Text(status).font(.caption).lineLimit(2)
                    }
                    Spacer()
                    if tool == .view, paged, score != nil {
                        Button("Prev") { pageIndex = max(0, pageIndex - 1) }
                            .disabled(pageIndex == 0)
                        Text("\(pageIndex + 1) / \(totalPages)").monospacedDigit()
                        Button("Next") { pageIndex = min(totalPages - 1, pageIndex + 1) }
                            .disabled(pageIndex >= totalPages - 1)
                    }
                }
                .padding(8)
            }
            .navigationTitle("Score spike")
            .toolbar {
                ToolbarItem(placement: .primaryAction) {
                    Button("Open", systemImage: "folder") { showImporter = true }
                }
                ToolbarItem(placement: .primaryAction) {
                    Button("Annotations", systemImage: "list.bullet") { showList = true }
                        .disabled(score == nil)
                }
                ToolbarItem(placement: .secondaryAction) {
                    Toggle("Paged", isOn: $paged)
                }
                ToolbarItem(placement: .secondaryAction) {
                    Toggle("Hide tab", isOn: $hideTab)
                }
                ToolbarItem(placement: .secondaryAction) {
                    Toggle("Show annotations", isOn: $showAnnotations)
                }
                ToolbarItem(placement: .bottomBar) {
                    Picker("Tool", selection: $tool) {
                        ForEach(AnnotationTool.allCases) { tool in
                            Text(tool.title).tag(tool)
                        }
                    }
                    .pickerStyle(.segmented)
                    .disabled(score == nil)
                }
            }
            .fileImporter(isPresented: $showImporter, allowedContentTypes: [.data]) { result in
                switch result {
                case .success(let url): Task { await load(url) }
                case .failure(let error): status = error.localizedDescription
                }
            }
            .sheet(isPresented: $showList) { annotationList }
            .alert(
                pending?.tool.prompt ?? "Annotation",
                isPresented: Binding(get: { pending != nil }, set: { if !$0 { cancelPending() } })
            ) {
                TextField(pending?.tool.placeholder ?? "", text: $pendingText)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                Button("Add") { commitPending() }
                Button("Cancel", role: .cancel) { cancelPending() }
            } message: {
                if let pending { Text("Measure \(pending.measureIndex + 1)") }
            }
            .onChange(of: hideTab) { refreshDisplay() }
            .onChange(of: showAnnotations) { refreshDisplay() }
            .onChange(of: drafts) { refreshDisplay() }
            .onChange(of: tool) { cancelPending() }
        }
    }

    // MARK: - Annotation list

    private var annotationList: some View {
        NavigationStack {
            List {
                if drafts.isEmpty {
                    Text("Pick a tool, then tap a note or rest in the score.")
                        .foregroundStyle(.secondary)
                }
                ForEach(drafts) { draft in
                    HStack {
                        Label(draft.tool.title, systemImage: draft.tool.symbol)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                        Text("m.\(draft.measureIndex + 1)")
                            .font(.caption.monospacedDigit())
                            .foregroundStyle(.secondary)
                        Spacer()
                        Text(draft.text).font(.body.weight(.semibold))
                    }
                }
                .onDelete { drafts.remove(atOffsets: $0) }
            }
            .navigationTitle("Annotations (\(drafts.count))")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { showList = false }
                }
            }
        }
        .presentationDetents([.medium, .large])
    }

    // MARK: - Tap handling

    /// A tap landed on a score element: remember where, highlight it, and ask for the text.
    private func handleTap(_ target: ScoreHitTarget) {
        guard tool != .view,
              let displayed = displayedScore,
              let anchor = Self.anchor(of: target),
              let item = DraftAnnotationApplier.itemID(for: anchor, in: displayed),
              let tick = displayed.resolveTickInMeasure(for: item),
              let staff = baseAddress(for: anchor.staff, in: displayed) else { return }
        highlight = .single(item)
        pendingText = ""
        pending = DraftAnnotation(
            tool: tool, staff: staff, measureIndex: anchor.measureIndex,
            voiceIndex: anchor.voiceIndex, tick: tick, text: ""
        )
    }

    private static func anchor(of target: ScoreHitTarget) -> VoiceElementID? {
        switch target {
        case .note(let id): VoiceElementID(id)
        case .rest(let id): VoiceElementID(id)
        case .stem(let notes), .flag(let notes), .beam(let notes):
            notes.first.map { (id: NoteID) in VoiceElementID(id) }
        case .harmony(let anchor): anchor
        case .staffText(let anchor, _): anchor
        default: nil
        }
    }

    /// Maps a staff of the displayed score back to the parsed score (they differ while tab staves are hidden).
    private func baseAddress(for address: StaffAddress, in displayed: Score) -> StaffAddress? {
        guard let score,
              let ordinal = displayed.allStaves.firstIndex(where: { $0.address == address }) else { return nil }
        let base = score.allStaves
            .filter { !(hideTab && $0.staff.group == "tablature") }
            .map(\.address)
        return base.indices.contains(ordinal) ? base[ordinal] : nil
    }

    private func commitPending() {
        let text = pendingText.trimmingCharacters(in: .whitespaces)
        if var draft = pending, !text.isEmpty {
            draft.text = text
            drafts.append(draft)
        }
        cancelPending()
    }

    private func cancelPending() {
        pending = nil
        pendingText = ""
        highlight = .none
    }

    // MARK: - Display pipeline

    /// `displayedScore = hideTab(apply(drafts, to: score))`. The parsed score is never mutated.
    private func refreshDisplay() {
        guard let score else {
            displayedScore = nil
            return
        }
        let tabStaves = hideTab
            ? Set(score.allStaves.filter { $0.staff.group == "tablature" }.map(\.address))
            : []
        var result = showAnnotations
            ? DraftAnnotationApplier.apply(drafts, to: score, hiddenStaves: tabStaves)
            : score
        if !tabStaves.isEmpty { result = result.filtered(hidingStaves: tabStaves) }
        displayedScore = result
        revision += 1
    }

    private func load(_ url: URL) async {
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }
        let start = ContinuousClock.now
        do {
            let data = try Data(contentsOf: url)
            let name = url.lastPathComponent
            // Parse off the main thread.
            let loaded = try await Task.detached {
                try ScoreLoader.loadScoreWithDiagnostics(bytes: data, sourceFilename: name)
            }.value
            score = loaded.score
            drafts = []
            tool = .view
            diagnosticsCount = loaded.diagnostics.count
            pageIndex = 0
            refreshDisplay()
            status = "\(name): parsed in \(start.duration(to: .now)), \(diagnosticsCount) diagnostics"
        } catch {
            score = nil
            displayedScore = nil
            status = "Load failed: \(error)"
        }
    }
}

// MARK: - Tappable score

/// Continuous-scroll score that reports taps on notes and rests. Lays the score out itself (off the main
/// thread) so the same `LayoutDocument` feeds both the drawing and the hit test.
private struct TappableScoreView: View {
    let score: Score
    let revision: Int
    let selection: ScoreSelection
    let onTap: (ScoreHitTarget) -> Void

    /// A layout and the exact score it was computed from, kept together so they can never disagree.
    private struct Snapshot {
        let document: LayoutDocument
        let score: Score
    }

    private struct Request: Hashable {
        var width: Int
        var revision: Int
    }

    @State private var snapshot: Snapshot?
    private let options = ScoreViewOptions()

    var body: some View {
        GeometryReader { proxy in
            ScrollView {
                if let snapshot {
                    ScoreView(document: snapshot.document, score: snapshot.score, options: options, selection: selection)
                        .frame(width: snapshot.document.size.width, height: snapshot.document.size.height)
                        .contentShape(Rectangle())
                        .onTapGesture { point in
                            if let target = ScoreHitTester(document: snapshot.document).hitTest(at: point) {
                                onTap(target)
                            }
                        }
                } else {
                    ProgressView().frame(maxWidth: .infinity).padding()
                }
            }
            .task(id: Request(width: Int(proxy.size.width), revision: revision)) {
                await relayout(width: proxy.size.width)
            }
        }
    }

    private func relayout(width: CGFloat) async {
        _ = SheetMusicLayoutApple.install
        let score = score
        let options = options
        let document = await Task.detached(priority: .userInitiated) {
            LayoutEngine.layout(score: score, options: options, availableWidth: width)
        }.value
        snapshot = Snapshot(document: document, score: score)
    }
}

// MARK: - Applying annotations

/// Merges draft annotations into a copy of the score as native elements, so the layout engine
/// reserves space and avoids collisions.
///
/// Harmonic annotations belong to the system, not to a staff: chord symbols go on the top visible staff
/// (drawn above everything) and Roman numerals on the bottom visible staff, placed below it. The tapped
/// staff only decides where in time the annotation sits.
private enum DraftAnnotationApplier {
    /// `hiddenStaves` are staves the caller will remove from the display (e.g. tab), so they can't be
    /// chosen as the top or bottom staff of the system.
    static func apply(_ drafts: [DraftAnnotation], to score: Score, hiddenStaves: Set<StaffAddress>) -> Score {
        guard !drafts.isEmpty else { return score }
        let visible = score.allStaves.map(\.address).filter { !hiddenStaves.contains($0) }
        let session = ScoreEditSession(score: score)
        for draft in drafts {
            if draft.tool == .rehearsal {
                session.apply(.setRehearsalMark(measureIndex: draft.measureIndex, text: draft.text))
                continue
            }
            // Chord and Roman use the system's top / bottom staff, voice 0; a note stays where it was tapped.
            let staff: StaffAddress
            let voiceIndex: Int
            switch draft.tool {
            case .chord:
                guard let top = visible.first else { continue }
                (staff, voiceIndex) = (top, 0)
            case .roman:
                guard let bottom = visible.last else { continue }
                (staff, voiceIndex) = (bottom, 0)
            default:
                (staff, voiceIndex) = (draft.staff, draft.voiceIndex)
            }

            // Re-resolve against the session's current score: each insertion shifts element indices.
            guard let target = element(
                staff: staff, measureIndex: draft.measureIndex, voiceIndex: voiceIndex,
                tick: draft.tick, in: session.score
            ) else { continue }

            switch draft.tool {
            case .chord:
                session.apply(.setChordSymbol(at: target, name: draft.text, harmonyType: .standard))
            case .roman:
                session.apply(.setChordSymbol(at: target, name: draft.text, harmonyType: .roman))
                // Roman numerals read under the system. The chord moved when the symbol was inserted before it.
                if let moved = element(
                    staff: staff, measureIndex: draft.measureIndex, voiceIndex: voiceIndex,
                    tick: draft.tick, in: session.score
                ) {
                    session.apply(.setElementPlacement(target: .text(.harmony(anchor: moved)), placement: .below))
                }
            case .text:
                session.apply(.setStaffText(anchor: target, text: draft.text, isSystemText: false))
            case .view, .rehearsal:
                break
            }
        }
        return session.score
    }

    /// The chord or rest sounding at `tick` on the given staff and voice.
    private static func element(
        staff: StaffAddress, measureIndex: Int, voiceIndex: Int, tick: Int, in score: Score
    ) -> VoiceElementID? {
        guard let entry = score.allStaves.first(where: { $0.address == staff }) else { return nil }
        let measures = entry.staff.measures
        guard measures.indices.contains(measureIndex),
              measures[measureIndex].voices.indices.contains(voiceIndex) else { return nil }
        let voice = measures[measureIndex].voices[voiceIndex]

        var best: VoiceElementID?
        for index in 0..<voice.elements.endIndex {
            guard case .chord = voice.elements[index] else { continue }
            let id = VoiceElementID(
                staff: staff, measureIndex: measureIndex, voiceIndex: voiceIndex, elementIndex: index
            )
            guard let item = itemID(for: id, in: score),
                  let elementTick = score.resolveTickInMeasure(for: item) else { continue }
            if elementTick > tick { break }
            best = id
        }
        return best
    }

    /// The note or rest item behind a chord element, used to resolve its tick.
    static func itemID(for id: VoiceElementID, in score: Score) -> ScoreItemID? {
        guard let entry = score.allStaves.first(where: { $0.address == id.staff }),
              entry.staff.measures.indices.contains(id.measureIndex),
              entry.staff.measures[id.measureIndex].voices.indices.contains(id.voiceIndex) else { return nil }
        let voice = entry.staff.measures[id.measureIndex].voices[id.voiceIndex]
        guard id.elementIndex < voice.elements.endIndex,
              case .chord(let chord) = voice.elements[id.elementIndex] else { return nil }
        if chord.notes.isEmpty {
            return .rest(RestID(
                staff: id.staff, measureIndex: id.measureIndex,
                voiceIndex: id.voiceIndex, elementIndex: id.elementIndex
            ))
        }
        return .note(NoteID(
            staff: id.staff, measureIndex: id.measureIndex, voiceIndex: id.voiceIndex,
            elementIndex: id.elementIndex, noteIndexInChord: 0
        ))
    }
}

#Preview {
    ScoreSpikeView()
}
