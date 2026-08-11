import Foundation

public enum DTXDifficulty: String, CaseIterable, Codable, Sendable {
    case bsc
    case adv
    case ext
    case mstr

    public var displayName: String {
        switch self {
        case .bsc: "BASIC"
        case .adv: "ADVANCED"
        case .ext: "EXTREME"
        case .mstr: "MASTER"
        }
    }

    public init?(fileName: String) {
        let name = URL(fileURLWithPath: fileName).deletingPathExtension().lastPathComponent.lowercased()
        self.init(rawValue: name)
    }
}

public struct DTXDiagnostic: Sendable, Equatable {
    public enum Severity: String, Sendable {
        case warning
        case error
    }

    public let severity: Severity
    public let message: String

    public init(_ severity: Severity, _ message: String) {
        self.severity = severity
        self.message = message
    }
}

public struct DTXWave: Sendable, Equatable {
    public let key: String
    public let fileName: String
    public let volume: Int?
    public let pan: Int?

    public init(key: String, fileName: String, volume: Int?, pan: Int?) {
        self.key = key
        self.fileName = fileName
        self.volume = volume
        self.pan = pan
    }
}

public struct DTXTempoChange: Sendable, Equatable {
    public let beat: Double
    public let bpm: Double

    public init(beat: Double, bpm: Double) {
        self.beat = beat
        self.bpm = bpm
    }
}

public struct DTXNote: Sendable, Equatable {
    public let beat: Double
    public let channel: String
    public let waveKey: String
    public let sourceMeasure: Int
    public let sourceIndex: Int

    public init(beat: Double, channel: String, waveKey: String, sourceMeasure: Int, sourceIndex: Int) {
        self.beat = beat
        self.channel = channel
        self.waveKey = waveKey
        self.sourceMeasure = sourceMeasure
        self.sourceIndex = sourceIndex
    }
}

public enum DTXJudgement: Int, Sendable, Equatable {
    case perfect
    case great
    case good
    case poor
    case miss
    case bad
}

public struct DTXHitWindows: Sendable, Equatable {
    public let perfectMilliseconds: Double
    public let greatMilliseconds: Double
    public let goodMilliseconds: Double
    public let poorMilliseconds: Double

    public init(
        perfectMilliseconds: Double = 34,
        greatMilliseconds: Double = 67,
        goodMilliseconds: Double = 84,
        poorMilliseconds: Double = 117
    ) {
        self.perfectMilliseconds = perfectMilliseconds
        self.greatMilliseconds = greatMilliseconds
        self.goodMilliseconds = goodMilliseconds
        self.poorMilliseconds = poorMilliseconds
    }

    public static let dtxmaniaDefault = DTXHitWindows()

    fileprivate func judgement(forAbsoluteMilliseconds milliseconds: Double) -> DTXJudgement {
        switch milliseconds {
        case ...perfectMilliseconds: .perfect
        case ...greatMilliseconds: .great
        case ...goodMilliseconds: .good
        case ...poorMilliseconds: .poor
        default: .miss
        }
    }
}

public struct DTXJudgeConfiguration: Sendable, Equatable {
    public let hitWindows: DTXHitWindows
    public let inputAdjustMilliseconds: Double
    public let pedalLagMilliseconds: Double

    public init(
        hitWindows: DTXHitWindows = .dtxmaniaDefault,
        inputAdjustMilliseconds: Double = 0,
        pedalLagMilliseconds: Double = 0
    ) {
        self.hitWindows = hitWindows
        self.inputAdjustMilliseconds = inputAdjustMilliseconds
        self.pedalLagMilliseconds = pedalLagMilliseconds
    }

    public static let dtxmaniaDefault = DTXJudgeConfiguration()
}

public struct DTXJudgeState: Sendable, Equatable {
    public fileprivate(set) var combo = 0
    public fileprivate(set) var maxCombo = 0
    public fileprivate(set) var perfectCount = 0
    public fileprivate(set) var greatCount = 0
    public fileprivate(set) var goodCount = 0
    public fileprivate(set) var poorCount = 0
    public fileprivate(set) var missCount = 0

    public init() {}
}

public struct DTXJudgementResult: Sendable, Equatable {
    public let judgement: DTXJudgement
    public let noteIndex: Int
    public let note: DTXNote
    /// Positive values mean the input was late; negative values mean it was early.
    public let offsetMilliseconds: Double
    public let state: DTXJudgeState

    public init(
        judgement: DTXJudgement,
        noteIndex: Int,
        note: DTXNote,
        offsetMilliseconds: Double,
        state: DTXJudgeState
    ) {
        self.judgement = judgement
        self.noteIndex = noteIndex
        self.note = note
        self.offsetMilliseconds = offsetMilliseconds
        self.state = state
    }
}

public struct DTXChart: Sendable, Equatable {
    /// DTX drum channels. This includes the left bass drum channel (1C).
    public static let drumChannels = [
        "11", "12", "13", "14", "15", "16", "17", "18", "19", "1A", "1B", "1C"
    ]

    public let difficulty: DTXDifficulty
    public let sourceURL: URL
    public let title: String
    public let artist: String
    public let level: Int?
    public let initialBPM: Double
    public let tempoChanges: [DTXTempoChange]
    public let measureCount: Int
    public let waves: [String: DTXWave]
    public let notes: [DTXNote]
    public let mainAudioURL: URL?
    public let previewAudioURL: URL?
    public let previewImageURL: URL?
    public let diagnostics: [DTXDiagnostic]

    public init(
        difficulty: DTXDifficulty,
        sourceURL: URL,
        title: String,
        artist: String,
        level: Int?,
        initialBPM: Double,
        tempoChanges: [DTXTempoChange],
        measureCount: Int = 0,
        waves: [String: DTXWave],
        notes: [DTXNote],
        mainAudioURL: URL?,
        previewAudioURL: URL?,
        previewImageURL: URL?,
        diagnostics: [DTXDiagnostic]
    ) {
        self.difficulty = difficulty
        self.sourceURL = sourceURL
        self.title = title
        self.artist = artist
        self.level = level
        self.initialBPM = initialBPM
        self.tempoChanges = tempoChanges
        self.measureCount = measureCount
        self.waves = waves
        self.notes = notes
        self.mainAudioURL = mainAudioURL
        self.previewAudioURL = previewAudioURL
        self.previewImageURL = previewImageURL
        self.diagnostics = diagnostics
    }

    public var durationInBeats: Double {
        notes.map(\.beat).max() ?? 0
    }

    public func waveURL(for key: String) -> URL? {
        guard let wave = waves[key.uppercased()] else { return nil }
        return DTXResourceResolver.url(
            for: wave.fileName,
            relativeTo: sourceURL.deletingLastPathComponent()
        )
    }

    public func seconds(at beat: Double) -> Double {
        let changes = ([DTXTempoChange(beat: 0, bpm: initialBPM)] + tempoChanges)
            .sorted { $0.beat < $1.beat }

        guard let first = changes.first else { return 0 }
        var seconds = 0.0
        var previousBeat = first.beat
        var previousBPM = first.bpm

        for change in changes.dropFirst() {
            guard change.beat < beat else { break }
            seconds += max(0, change.beat - previousBeat) * 60.0 / previousBPM
            previousBeat = change.beat
            previousBPM = change.bpm
        }

        seconds += max(0, beat - previousBeat) * 60.0 / previousBPM
        return seconds
    }
}

enum DTXResourceResolver {
    static func url(for fileName: String, relativeTo directoryURL: URL) -> URL {
        let normalizedName = fileName.replacingOccurrences(of: "\\", with: "/")
        let exactURL = directoryURL.appendingPathComponent(normalizedName)
        if FileManager.default.fileExists(atPath: exactURL.path) {
            return exactURL
        }

        var resolvedURL = directoryURL
        for component in normalizedName.split(separator: "/").map(String.init) {
            switch component {
            case ".":
                continue
            case "..":
                resolvedURL.deleteLastPathComponent()
            default:
                let exactComponentURL = resolvedURL.appendingPathComponent(component)
                if FileManager.default.fileExists(atPath: exactComponentURL.path) {
                    resolvedURL = exactComponentURL
                    continue
                }
                let matchingName = (try? FileManager.default.contentsOfDirectory(
                    at: resolvedURL,
                    includingPropertiesForKeys: nil
                ))?.first { candidate in
                    candidate.lastPathComponent.caseInsensitiveCompare(component) == .orderedSame
                }?.lastPathComponent
                resolvedURL.appendPathComponent(matchingName ?? component)
            }
        }
        return resolvedURL
    }
}

public struct DTXJudgeSession: Sendable {
    public let chart: DTXChart
    public let configuration: DTXJudgeConfiguration
    public private(set) var state = DTXJudgeState()

    private let noteTimes: [TimeInterval]
    private let notesByChannel: [String: [Int]]
    private var resolvedNoteIndices: Set<Int> = []
    private var missCursor = 0

    public init(chart: DTXChart, configuration: DTXJudgeConfiguration = .dtxmaniaDefault) {
        self.chart = chart
        self.configuration = configuration

        let times = chart.notes.map { chart.seconds(at: $0.beat) }
        self.noteTimes = times

        var channelIndices: [String: [Int]] = [:]
        for (index, note) in chart.notes.enumerated() {
            channelIndices[note.channel, default: []].append(index)
        }
        self.notesByChannel = channelIndices
    }

    /// Registers one input on a DTX channel. A note is consumed only when it is
    /// inside the Poor window, matching DTXmania's nearest-unhit-chip logic.
    public mutating func hit(channel: String, at time: TimeInterval) -> DTXJudgementResult? {
        let adjustedTime = adjustedInputTime(for: channel, time: time)
        guard let indices = notesByChannel[channel] else { return nil }

        let poorWindow = configuration.hitWindows.poorMilliseconds
        var candidate: Int?
        var candidateOffset = 0.0
        for index in indices where !resolvedNoteIndices.contains(index) {
            let offset = adjustedTime * 1000 - noteTimes[index] * 1000
            guard abs(offset) <= poorWindow else { continue }

            if candidate != nil {
                let currentDistance = abs(offset)
                let candidateDistance = abs(candidateOffset)
                // DTXmania prefers the past chip when two chips are equally close.
                if currentDistance < candidateDistance ||
                    (currentDistance == candidateDistance && offset <= 0 && candidateOffset > 0) {
                    candidate = index
                    candidateOffset = offset
                }
            } else {
                candidate = index
                candidateOffset = offset
            }
        }

        guard let candidate else { return nil }
        resolvedNoteIndices.insert(candidate)
        let judgement = configuration.hitWindows.judgement(forAbsoluteMilliseconds: abs(candidateOffset))
        apply(judgement)
        return DTXJudgementResult(
            judgement: judgement,
            noteIndex: candidate,
            note: chart.notes[candidate],
            offsetMilliseconds: candidateOffset,
            state: state
        )
    }

    /// Advances the session clock and emits misses once a note is no longer
    /// reachable inside its configured Poor window.
    public mutating func advance(to time: TimeInterval) -> [DTXJudgementResult] {
        let adjustedTime = time * 1000 + configuration.inputAdjustMilliseconds
        var results: [DTXJudgementResult] = []

        while missCursor < noteTimes.count {
            let note = chart.notes[missCursor]
            let pedalAdjustment = isPedalChannel(note.channel) ? configuration.pedalLagMilliseconds : 0
            let deadline = noteTimes[missCursor] * 1000 - pedalAdjustment
                + configuration.hitWindows.poorMilliseconds
            guard adjustedTime > deadline else { break }

            if !resolvedNoteIndices.contains(missCursor) {
                resolvedNoteIndices.insert(missCursor)
                apply(.miss)
                results.append(DTXJudgementResult(
                    judgement: .miss,
                    noteIndex: missCursor,
                    note: note,
                    offsetMilliseconds: adjustedTime - noteTimes[missCursor] * 1000,
                    state: state
                ))
            }
            missCursor += 1
        }

        return results
    }

    public var remainingNoteCount: Int {
        chart.notes.count - resolvedNoteIndices.count
    }

    private mutating func apply(_ judgement: DTXJudgement) {
        switch judgement {
        case .perfect:
            state.perfectCount += 1
            incrementCombo()
        case .great:
            state.greatCount += 1
            incrementCombo()
        case .good:
            state.goodCount += 1
            incrementCombo()
        case .poor:
            state.poorCount += 1
            state.combo = 0
        case .miss, .bad:
            state.missCount += 1
            state.combo = 0
        }
    }

    private mutating func incrementCombo() {
        state.combo += 1
        state.maxCombo = max(state.maxCombo, state.combo)
    }

    private func adjustedInputTime(for channel: String, time: TimeInterval) -> TimeInterval {
        let pedalAdjustment = isPedalChannel(channel) ? configuration.pedalLagMilliseconds : 0
        return time + (configuration.inputAdjustMilliseconds + pedalAdjustment) / 1000
    }

    private func isPedalChannel(_ channel: String) -> Bool {
        channel == "13" || channel == "1B" || channel == "1C"
    }

}

/// Generates one exact-timing hit event for every chart note.
/// The player is driven by the audio clock and intentionally submits the
/// note's scheduled time, so its judgement is always PERFECT.
public struct ChartAutoPlayer: Sendable {
    public let chart: DTXChart
    public private(set) var state = DTXJudgeState()

    private let noteTimes: [TimeInterval]
    private var judgeSession: DTXJudgeSession
    private var nextNoteIndex = 0

    public init(chart: DTXChart) {
        self.chart = chart
        self.noteTimes = chart.notes.map { chart.seconds(at: $0.beat) }
        self.judgeSession = DTXJudgeSession(chart: chart)
    }

    /// Returns all auto-hit events whose scheduled time has been reached.
    /// Calling this repeatedly with the same clock value is idempotent.
    public mutating func advance(to time: TimeInterval) -> [DTXJudgementResult] {
        var results: [DTXJudgementResult] = []
        while nextNoteIndex < chart.notes.count,
              noteTimes[nextNoteIndex] <= time {
            let note = chart.notes[nextNoteIndex]
            if let result = judgeSession.hit(channel: note.channel, at: noteTimes[nextNoteIndex]) {
                results.append(result)
                state = result.state
            }
            nextNoteIndex += 1
        }
        return results
    }

    public mutating func reset() {
        judgeSession = DTXJudgeSession(chart: chart)
        state = DTXJudgeState()
        nextNoteIndex = 0
    }
}

public struct DTXSong: Sendable, Equatable, Identifiable {
    public let id: URL
    public let directoryURL: URL
    public let title: String
    public let artist: String
    public let charts: [DTXDifficulty: DTXChart]
    public let diagnostics: [DTXDiagnostic]

    public init(directoryURL: URL, title: String, artist: String, charts: [DTXDifficulty: DTXChart], diagnostics: [DTXDiagnostic]) {
        self.id = directoryURL.standardizedFileURL
        self.directoryURL = directoryURL
        self.title = title
        self.artist = artist
        self.charts = charts
        self.diagnostics = diagnostics
    }

    public var availableDifficulties: [DTXDifficulty] {
        DTXDifficulty.allCases.filter { charts[$0] != nil }
    }
}
