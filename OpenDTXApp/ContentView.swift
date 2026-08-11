import SwiftUI

struct ContentView: View {
    @StateObject private var model = LibraryViewModel()

    var body: some View {
        NavigationSplitView {
            List(model.songs) { song in
                Button {
                    model.select(song)
                } label: {
                    VStack(alignment: .leading, spacing: 4) {
                        Text(song.title).font(.headline)
                        Text(song.artist).font(.subheadline).foregroundStyle(.secondary)
                        Text(song.availableDifficulties.map(\.displayName).joined(separator: " · "))
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
                .buttonStyle(.plain)
            }
            .navigationTitle("曲库")
        } detail: {
            if let song = model.selectedSong {
                SongView(song: song, audioPlayer: model.audioPlayer)
            } else {
                ContentUnavailableView("选择一首歌曲", systemImage: "music.note.list")
            }
        }
        .task { model.loadBundledLibrary() }
    }
}

@MainActor
final class LibraryViewModel: ObservableObject {
    @Published var songs: [DTXSong] = []
    @Published var selectedSong: DTXSong?
    let audioPlayer = AudioPlayer()

    func loadBundledLibrary() {
        guard let root = Bundle.main.resourceURL?.appendingPathComponent("DTX_charts") else { return }
        songs = (try? DTXLibraryScanner().scan(rootURL: root)) ?? []
    }

    func select(_ song: DTXSong) {
        selectedSong = song
    }
}

struct SongView: View {
    let song: DTXSong
    @ObservedObject var audioPlayer: AudioPlayer
    @StateObject private var samplePlayer = ChartSamplePlayer()
    @State private var difficulty: DTXDifficulty = .bsc
    @State private var scrollSpeed = 1.0
    @State private var autoPlayEnabled = true
    @State private var judgeSession: DTXJudgeSession?
    @State private var chartAutoPlayer: ChartAutoPlayer?
    @State private var judgeState = DTXJudgeState()
    @State private var lastJudgement: DTXJudgementResult?
    @State private var judgementGeneration = 0
    @State private var nextJudgementEventID = 0
    @State private var judgementVisualEvents: [NoteJudgementVisualEvent] = []

    private let judgementTimer = Timer.publish(every: 1.0 / 60.0, on: .main, in: .common).autoconnect()

    private var chart: DTXChart? { song.charts[difficulty] }

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                VStack(alignment: .leading) {
                    Text(song.title).font(.title2.bold())
                 ·   Text(song.artist).foregroundStyle(.secondary)
                }
                Spacer()
                Picker("难度", selection: $difficulty) {
                    ForEach(song.availableDifficulties, id: \.self) { item in
                        Text(item.displayName).tag(item)
                    }
                }
                .pickerStyle(.segmented)
                .frame(maxWidth: 420)
                Stepper(value: $scrollSpeed, in: 0.1...3.0, step: 0.1) {
                    Text("流速 x\(scrollSpeed, specifier: "%.1f")")
                        .monospacedDigit()
                }
                .fixedSize()
                Toggle("自动演奏", isOn: $autoPlayEnabled)
                    .fixedSize()
                Button {
                    if audioPlayer.currentTime == 0, let url = chart?.mainAudioURL {
                        Task {
                            await audioPlayer.load(url: url)
                            audioPlayer.toggle()
                        }
                    } else {
                        audioPlayer.toggle()
                    }
                } label: {
                    Text(
                        audioPlayer.isLoading || samplePlayer.isLoading
                            ? "加载中…"
                            : (audioPlayer.isPlaying ? "暂停" : "播放")
                    )
                }
                .buttonStyle(.borderedProminent)
                .disabled(audioPlayer.isLoading || samplePlayer.isLoading)
            }
            .padding()

            MetalNoteView(
                chart: chart,
                scrollSpeed: scrollSpeed,
                judgementGeneration: judgementGeneration,
                judgementEvents: judgementVisualEvents,
                audioTime: { audioPlayer.currentTime },
                onLaneHit: recordHit
            )
                .overlay(alignment: .topLeading) {
                    if let errorMessage = audioPlayer.errorMessage ?? samplePlayer.errorMessage {
                        Text(errorMessage)
                            .font(.caption)
                            .padding(10)
                            .background(.red.opacity(0.85), in: RoundedRectangle(cornerRadius: 8))
                            .foregroundStyle(.white)
                            .padding()
                    }
                }
                .overlay(alignment: .topTrailing) {
                    VStack(alignment: .trailing, spacing: 4) {
                        Text("COMBO \(judgeState.combo)")
                            .font(.title3.bold().monospacedDigit())
                        if let lastJudgement {
                            Text(judgementName(lastJudgement.judgement))
                                .font(.headline)
                            Text(String(format: "%+.0f ms", lastJudgement.offsetMilliseconds))
                                .font(.caption.monospacedDigit())
                        }
                    }
                    .padding(12)
                    .foregroundStyle(.white)
                    .background(.black.opacity(0.42), in: RoundedRectangle(cornerRadius: 10))
                    .padding()
                }
        }
        .navigationTitle(song.title)
        .onAppear { resetJudgeSession() }
        .onChange(of: chart?.sourceURL) { _, _ in resetJudgeSession() }
        .onChange(of: autoPlayEnabled) { _, _ in resetJudgeSession() }
        .onChange(of: audioPlayer.isPlaying) { _, isPlaying in
            if isPlaying, audioPlayer.currentTime <= 0.001 {
                resetJudgeSession()
            } else if !isPlaying {
                samplePlayer.stopAll()
            }
        }
        .task(id: chart?.sourceURL) {
            await samplePlayer.load(chart: chart)
        }
        .onReceive(judgementTimer) { _ in advanceJudge() }
    }

    private func resetJudgeSession() {
        judgementGeneration += 1
        nextJudgementEventID = 0
        judgementVisualEvents.removeAll(keepingCapacity: true)
        guard let chart else {
            judgeSession = nil
            chartAutoPlayer = nil
            judgeState = DTXJudgeState()
            lastJudgement = nil
            return
        }
        let session = DTXJudgeSession(chart: chart)
        judgeSession = session
        chartAutoPlayer = ChartAutoPlayer(chart: chart)
        judgeState = session.state
        lastJudgement = nil
    }

    private func recordHit(_ lane: Int) {
        guard !autoPlayEnabled,
              DTXChart.drumChannels.indices.contains(lane),
              var session = judgeSession else { return }
        let time = audioPlayer.currentTime
        handleJudgementResults(session.advance(to: time), occurredAt: time)
        if let result = session.hit(channel: DTXChart.drumChannels[lane], at: time) {
            lastJudgement = result
            handleJudgementResults([result], occurredAt: time)
        }
        judgeSession = session
        judgeState = session.state
    }

    private func advanceJudge() {
        if autoPlayEnabled {
            guard audioPlayer.isPlaying, var autoPlayer = chartAutoPlayer else { return }
            let results = autoPlayer.advance(to: audioPlayer.currentTime)
            if let result = results.last {
                lastJudgement = result
            }
            handleJudgementResults(results, occurredAt: audioPlayer.currentTime)
            chartAutoPlayer = autoPlayer
            judgeState = autoPlayer.state
            return
        }

        guard var session = judgeSession else { return }
        let results = session.advance(to: audioPlayer.currentTime)
        if let result = results.last {
            lastJudgement = result
        }
        handleJudgementResults(results, occurredAt: audioPlayer.currentTime)
        judgeSession = session
        judgeState = session.state
    }

    private func appendVisualEvents(
        _ results: [DTXJudgementResult],
        occurredAt: TimeInterval
    ) {
        guard !results.isEmpty else { return }
        for result in results {
            judgementVisualEvents.append(NoteJudgementVisualEvent(
                id: nextJudgementEventID,
                noteIndex: result.noteIndex,
                channel: result.note.channel,
                judgement: result.judgement,
                occurredAt: occurredAt
            ))
            nextJudgementEventID += 1
        }

        // The renderer keeps resolved-note state after consuming events, so the
        // SwiftUI bridge only needs a small rolling delivery buffer.
        if judgementVisualEvents.count > 256 {
            judgementVisualEvents.removeFirst(judgementVisualEvents.count - 256)
        }
    }

    private func handleJudgementResults(
        _ results: [DTXJudgementResult],
        occurredAt: TimeInterval
    ) {
        appendVisualEvents(results, occurredAt: occurredAt)
        for result in results {
            switch result.judgement {
            case .perfect, .great, .good, .poor:
                samplePlayer.play(note: result.note)
            case .miss, .bad:
                break
            }
        }
    }

    private func judgementName(_ judgement: DTXJudgement) -> String {
        switch judgement {
        case .perfect: "PERFECT"
        case .great: "GREAT"
        case .good: "GOOD"
        case .poor: "POOR"
        case .miss: "MISS"
        case .bad: "BAD"
        }
    }
}
