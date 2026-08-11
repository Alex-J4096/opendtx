import Foundation

public enum DTXParserError: LocalizedError {
    case unsupportedDifficulty(URL)
    case unreadableFile(URL)

    public var errorDescription: String? {
        switch self {
        case .unsupportedDifficulty(let url): "无法从文件名识别难度：\(url.lastPathComponent)"
        case .unreadableFile(let url): "无法读取 DTX 文件：\(url.path)"
        }
    }
}

public struct DTXParser: Sendable {
    public static let ticksPerBeat: Int64 = 480
    private static let playableChannels = Set(DTXChart.drumChannels)

    public init() {}

    public func parse(url: URL) throws -> DTXChart {
        guard let difficulty = DTXDifficulty(fileName: url.lastPathComponent) else {
            throw DTXParserError.unsupportedDifficulty(url)
        }
        guard let data = try? Data(contentsOf: url) else {
            throw DTXParserError.unreadableFile(url)
        }

        let text = decode(data)
        return parse(text: text, url: url, difficulty: difficulty)
    }

    public func parse(text: String, url: URL = URL(fileURLWithPath: "chart.dtx"), difficulty: DTXDifficulty = .bsc) -> DTXChart {
        var title = "Untitled"
        var artist = ""
        var initialBPM = 120.0
        var level: Int?
        var previewName: String?
        var previewImageName: String?
        var mainWaveKey: String?
        var waves: [String: DTXWave] = [:]
        var waveVolumes: [String: Int] = [:]
        var wavePans: [String: Int] = [:]
        var bpmDefinitions: [String: Double] = [:]
        var noteRows: [(measure: Int, channel: String, values: String)] = []
        var diagnostics: [DTXDiagnostic] = []

        for rawLine in text.components(separatedBy: .newlines) {
            let line = rawLine.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !line.isEmpty, !line.hasPrefix(";") else { continue }
            guard let hashIndex = line.firstIndex(of: "#") else { continue }

            var commandLine = String(line[hashIndex...])
            if let commentIndex = commandLine.firstIndex(of: ";") {
                commandLine = String(commandLine[..<commentIndex]).trimmingCharacters(in: .whitespaces)
            }
            guard commandLine.count > 1 else { continue }

            if let row = parseMeasureRow(commandLine) {
                noteRows.append(row)
                continue
            }

            guard let colon = commandLine.firstIndex(of: ":") else { continue }
            let key = String(commandLine[commandLine.index(after: commandLine.startIndex)..<colon]).uppercased()
            let value = String(commandLine[commandLine.index(after: colon)...]).trimmingCharacters(in: .whitespaces)

            switch key {
            case "TITLE": title = value
            case "ARTIST": artist = value
            case "BPM":
                if let value = Double(value) { initialBPM = value }
            case "DLEVEL": level = Int(value)
            case "PREVIEW": previewName = value
            case "PREIMAGE": previewImageName = value
            case "BGMWAV": mainWaveKey = value.uppercased()
            default:
                if key.hasPrefix("WAV"), key.count == 5 {
                    let waveKey = String(key.suffix(2))
                    waves[waveKey] = DTXWave(key: waveKey, fileName: value, volume: nil, pan: nil)
                } else if (key.hasPrefix("VOLUME") || key.hasPrefix("WAVVOL")), key.count == 8 {
                    let waveKey = String(key.suffix(2))
                    waveVolumes[waveKey] = Int(value)
                } else if ((key.hasPrefix("PAN") && key.count == 5) ||
                           (key.hasPrefix("WAVPAN") && key.count == 8)) {
                    let waveKey = String(key.suffix(2))
                    wavePans[waveKey] = Int(value)
                } else if key.hasPrefix("BPM"), key.count == 5, let bpm = Double(value) {
                    bpmDefinitions[String(key.suffix(2))] = bpm
                }
            }
        }

        waves = waves.mapValues { wave in
            DTXWave(
                key: wave.key,
                fileName: wave.fileName,
                volume: waveVolumes[wave.key],
                pan: wavePans[wave.key]
            )
        }

        let measureRows = Dictionary(grouping: noteRows, by: \.measure)
        let maxMeasure = measureRows.keys.max() ?? 0
        var notes: [DTXNote] = []
        var bpmEvents: [DTXTempoChange] = []

        for measure in 0...maxMeasure {
            guard let rows = measureRows[measure] else { continue }
            for row in rows {
                let pairs = row.values.count / 2
                guard pairs > 0 else { continue }
                let chars = Array(row.values)
                for index in 0..<pairs {
                    let start = index * 2
                    let token = String(chars[start..<(start + 2)]).uppercased()
                    guard token != "00" else { continue }

                    let beat = Double(measure * 4) + (Double(index) / Double(pairs) * 4.0)
                    if row.channel == "08" {
                        if let bpm = bpmDefinitions[token] {
                            bpmEvents.append(DTXTempoChange(beat: beat, bpm: bpm))
                        }
                    } else if Self.playableChannels.contains(row.channel) {
                        notes.append(DTXNote(
                            beat: beat,
                            channel: row.channel,
                            waveKey: token,
                            sourceMeasure: measure,
                            sourceIndex: index
                        ))
                    }
                }
            }
        }

        let resourceDirectory = url.deletingLastPathComponent()
        let mainAudioURL = mainWaveKey.flatMap { waves[$0]?.fileName }.map {
            DTXResourceResolver.url(for: $0, relativeTo: resourceDirectory)
        }
        let previewAudioURL = previewName.map {
            DTXResourceResolver.url(for: $0, relativeTo: resourceDirectory)
        }
        let previewImageURL = previewImageName.map {
            DTXResourceResolver.url(for: $0, relativeTo: resourceDirectory)
        }

        for wave in waves.values {
            let waveURL = DTXResourceResolver.url(for: wave.fileName, relativeTo: resourceDirectory)
            if !FileManager.default.fileExists(atPath: waveURL.path) {
                diagnostics.append(.init(.warning, "DTX 引用的音频不存在：\(wave.fileName)"))
            }
        }
        if let mainAudioURL, !FileManager.default.fileExists(atPath: mainAudioURL.path) {
            diagnostics.append(.init(.warning, "主音频不存在：\(mainAudioURL.lastPathComponent)"))
        }

        notes.sort { $0.beat == $1.beat ? $0.channel < $1.channel : $0.beat < $1.beat }
        return DTXChart(
            difficulty: difficulty,
            sourceURL: url,
            title: title,
            artist: artist,
            level: level,
            initialBPM: initialBPM,
            tempoChanges: bpmEvents.sorted { $0.beat < $1.beat },
            measureCount: measureRows.keys.max().map { $0 + 1 } ?? 0,
            waves: waves,
            notes: notes,
            mainAudioURL: mainAudioURL,
            previewAudioURL: previewAudioURL,
            previewImageURL: previewImageURL,
            diagnostics: diagnostics
        )
    }

    private func parseMeasureRow(_ line: String) -> (measure: Int, channel: String, values: String)? {
        let bytes = Array(line.utf8)
        guard bytes.count >= 8, bytes[0] == 35, bytes[4] != 58 else { return nil }
        guard bytes[1...3].allSatisfy({ $0 >= 48 && $0 <= 57 }) else { return nil }
        guard bytes[4...5].allSatisfy({
            ($0 >= 48 && $0 <= 57) || ($0 >= 65 && $0 <= 90)
        }) else { return nil }
        guard bytes[6] == 58 else { return nil }
        let measure = Int(String(decoding: bytes[1...3], as: UTF8.self)) ?? 0
        let channel = String(decoding: bytes[4...5], as: UTF8.self).uppercased()
        let values = String(decoding: bytes[7...], as: UTF8.self)
            .trimmingCharacters(in: .whitespaces)
        return (measure, channel, values)
    }

    private func decode(_ data: Data) -> String {
        if data.starts(with: [0xFF, 0xFE]), let text = String(data: data, encoding: .utf16LittleEndian) {
            return text
        }
        if data.starts(with: [0xFE, 0xFF]), let text = String(data: data, encoding: .utf16BigEndian) {
            return text
        }
        if let text = String(data: data, encoding: .utf8) {
            return text
        }
        if let text = String(data: data, encoding: .shiftJIS) {
            return text
        }
        return String(decoding: data, as: UTF8.self)
    }
}
