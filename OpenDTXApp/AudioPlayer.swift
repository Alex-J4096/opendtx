import AVFoundation
import Combine
import Foundation

@MainActor
final class AudioPlayer: NSObject, ObservableObject, AVAudioPlayerDelegate {
    @Published private(set) var isPlaying = false
    @Published private(set) var isLoading = false
    @Published private(set) var errorMessage: String?
    @Published private(set) var volume: Float = 1.0
    @Published private(set) var playbackCompletionGeneration = 0

    private var player: AVAudioPlayer?
    private var pausedTime = 0.0

    var currentTime: TimeInterval {
        guard let player else { return pausedTime }
        return player.isPlaying ? player.currentTime : pausedTime
    }

    func load(url: URL) async {
        player?.stop()
        player = nil
        pausedTime = 0
        isPlaying = false
        errorMessage = nil
        isLoading = true

        do {
            try configureAudioSession()
            let sourceURL = try await Task.detached(priority: .userInitiated) {
                try AudioAssetResolver.playableURL(for: url)
            }.value
            try Task.checkCancellation()
            let newPlayer = try AVAudioPlayer(contentsOf: sourceURL)
            newPlayer.delegate = self
            newPlayer.prepareToPlay()
            newPlayer.volume = volume
            player = newPlayer
        } catch is CancellationError {
            // A newer load request may have superseded this one.
        } catch {
            errorMessage = "音频加载失败：\(error.localizedDescription)"
        }
        isLoading = false
    }

    private func configureAudioSession() throws {
        let session = AVAudioSession.sharedInstance()
        try session.setCategory(.playback, mode: .default)
        try session.setActive(true)
    }

    func toggle() {
        guard !isLoading else { return }
        guard let player else { return }
        if player.isPlaying {
            pausedTime = player.currentTime
            player.pause()
            isPlaying = false
        } else {
            player.play()
            isPlaying = true
        }
    }

    func stop() {
        player?.stop()
        pausedTime = 0
        isPlaying = false
    }

    func setVolume(_ volume: Float) {
        let clampedVolume = min(max(volume, 0), 1)
        self.volume = clampedVolume
        player?.volume = clampedVolume
    }

    nonisolated func audioPlayerDidFinishPlaying(_ player: AVAudioPlayer, successfully flag: Bool) {
        let finishedAt = player.duration
        Task { @MainActor [weak self] in
            guard let self else { return }
            pausedTime = finishedAt
            isPlaying = false
            if flag {
                playbackCompletionGeneration += 1
            }
        }
    }
}

@MainActor
final class ChartSamplePlayer: ObservableObject {
    @Published private(set) var isLoading = false
    @Published private(set) var errorMessage: String?
    @Published private(set) var volume: Float = 1.0

    private static let polyphony = 4

    private let engine = AVAudioEngine()
    private var groups: [String: VoiceGroup] = [:]
    private var loadGeneration = 0

    private struct SampleDefinition: Sendable {
        let key: String
        let sourceURL: URL
        let volume: Float
        let pan: Float
    }

    private struct PreparedSample: @unchecked Sendable {
        let definition: SampleDefinition
        let buffer: AVAudioPCMBuffer
    }

    private struct SampleLoadResult: @unchecked Sendable {
        let samples: [PreparedSample]
        let failures: [String]
    }

    private final class VoiceGroup {
        let buffer: AVAudioPCMBuffer
        let volume: Float
        let pan: Float
        let voices: [AVAudioPlayerNode]
        var nextVoice = 0

        init(
            buffer: AVAudioPCMBuffer,
            volume: Float,
            pan: Float,
            voices: [AVAudioPlayerNode]
        ) {
            self.buffer = buffer
            self.volume = volume
            self.pan = pan
            self.voices = voices
        }
    }

    func load(chart: DTXChart?) async {
        loadGeneration += 1
        let generation = loadGeneration
        clearLoadedSamples()
        errorMessage = nil

        guard let chart else {
            isLoading = false
            return
        }

        let usedWaveKeys = Set(chart.notes.map { $0.waveKey.uppercased() })
        let definitions = usedWaveKeys.sorted().compactMap { key -> SampleDefinition? in
            guard let wave = chart.waves[key], let sourceURL = chart.waveURL(for: key) else {
                return nil
            }
            return SampleDefinition(
                key: key,
                sourceURL: sourceURL,
                volume: Float(min(max(wave.volume ?? 100, 0), 100)) / 100,
                pan: Float(min(max(wave.pan ?? 0, -100), 100)) / 100
            )
        }

        guard !definitions.isEmpty else {
            isLoading = false
            return
        }

        isLoading = true
        do {
            let result = try await Task.detached(priority: .userInitiated) {
                try Self.loadSamples(definitions)
            }.value
            try Task.checkCancellation()
            guard generation == loadGeneration else { return }

            try configureAudioSession()
            install(result.samples)
            if !groups.isEmpty {
                engine.prepare()
                try engine.start()
            }
            if let firstFailure = result.failures.first {
                let remainingCount = result.failures.count - 1
                errorMessage = remainingCount > 0
                    ? "部分鼓音色加载失败：\(firstFailure)（另有 \(remainingCount) 个）"
                    : "鼓音色加载失败：\(firstFailure)"
            }
        } catch is CancellationError {
            // A chart switch superseded this load.
        } catch {
            guard generation == loadGeneration else { return }
            clearLoadedSamples()
            errorMessage = "鼓音色加载失败：\(error.localizedDescription)"
        }

        if generation == loadGeneration {
            isLoading = false
        }
    }

    func play(note: DTXNote) {
        guard let group = groups[note.waveKey.uppercased()], !group.voices.isEmpty else { return }
        if !engine.isRunning {
            try? engine.start()
        }

        let voice = group.voices[group.nextVoice]
        group.nextVoice = (group.nextVoice + 1) % group.voices.count
        voice.stop()
        voice.volume = group.volume
        voice.pan = group.pan
        voice.scheduleBuffer(group.buffer, at: nil, options: .interrupts)
        voice.play()
    }

    func stopAll() {
        for group in groups.values {
            for voice in group.voices {
                voice.stop()
            }
        }
    }

    func setVolume(_ volume: Float) {
        let clampedVolume = min(max(volume, 0), 1)
        self.volume = clampedVolume
        engine.mainMixerNode.outputVolume = clampedVolume
    }

    private func install(_ samples: [PreparedSample]) {
        let mixer = engine.mainMixerNode
        for sample in samples {
            let voices = (0..<Self.polyphony).map { _ in AVAudioPlayerNode() }
            for voice in voices {
                engine.attach(voice)
                engine.connect(voice, to: mixer, format: sample.buffer.format)
            }
            groups[sample.definition.key] = VoiceGroup(
                buffer: sample.buffer,
                volume: sample.definition.volume,
                pan: sample.definition.pan,
                voices: voices
            )
        }
    }

    private func clearLoadedSamples() {
        engine.stop()
        for group in groups.values {
            for voice in group.voices {
                voice.stop()
                engine.detach(voice)
            }
        }
        groups.removeAll(keepingCapacity: true)
        engine.reset()
        engine.mainMixerNode.outputVolume = volume
    }

    private func configureAudioSession() throws {
        let session = AVAudioSession.sharedInstance()
        try session.setCategory(.playback, mode: .default)
        try session.setActive(true)
    }

    nonisolated private static func loadSamples(
        _ definitions: [SampleDefinition]
    ) throws -> SampleLoadResult {
        var buffersByURL: [URL: AVAudioPCMBuffer] = [:]
        var preparedSamples: [PreparedSample] = []
        var failures: [String] = []

        for definition in definitions {
            try Task.checkCancellation()
            do {
                guard FileManager.default.fileExists(atPath: definition.sourceURL.path) else {
                    failures.append(definition.sourceURL.lastPathComponent)
                    continue
                }

                let buffer: AVAudioPCMBuffer
                if let cachedBuffer = buffersByURL[definition.sourceURL] {
                    buffer = cachedBuffer
                } else {
                    let playableURL = try AudioAssetResolver.playableURL(for: definition.sourceURL)
                    let file = try AVAudioFile(forReading: playableURL)
                    guard file.length > 0, file.length <= AVAudioFramePosition(UInt32.max),
                          let loadedBuffer = AVAudioPCMBuffer(
                            pcmFormat: file.processingFormat,
                            frameCapacity: AVAudioFrameCount(file.length)
                          ) else {
                        throw AudioAssetError.invalidPCM
                    }
                    try file.read(into: loadedBuffer)
                    buffer = loadedBuffer
                    buffersByURL[definition.sourceURL] = loadedBuffer
                }
                preparedSamples.append(PreparedSample(definition: definition, buffer: buffer))
            } catch {
                failures.append("\(definition.sourceURL.lastPathComponent)：\(error.localizedDescription)")
            }
        }

        return SampleLoadResult(samples: preparedSamples, failures: failures)
    }
}
