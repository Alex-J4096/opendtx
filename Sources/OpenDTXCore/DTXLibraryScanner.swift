import Foundation

public struct DTXLibraryScanner: Sendable {
    private let parser: DTXParser

    public init(parser: DTXParser = DTXParser()) {
        self.parser = parser
    }

    public func scan(rootURL: URL) throws -> [DTXSong] {
        let fileManager = FileManager.default
        let directories = try fileManager.contentsOfDirectory(
            at: rootURL,
            includingPropertiesForKeys: [.isDirectoryKey],
            options: [.skipsHiddenFiles]
        )

        var songs: [DTXSong] = []
        for directory in directories where (try? directory.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) == true {
            if let song = try? scanSong(directoryURL: directory) {
                songs.append(song)
            }
        }

        if let song = try? scanSong(directoryURL: rootURL), !song.charts.isEmpty {
            songs.insert(song, at: 0)
        }

        return songs.sorted { $0.title.localizedStandardCompare($1.title) == .orderedAscending }
    }

    public func scanSong(directoryURL: URL) throws -> DTXSong {
        let fileManager = FileManager.default
        let dtxFiles = try fileManager.contentsOfDirectory(
            at: directoryURL,
            includingPropertiesForKeys: nil,
            options: [.skipsHiddenFiles]
        ).filter { $0.pathExtension.lowercased() == "dtx" }

        var charts: [DTXDifficulty: DTXChart] = [:]
        var diagnostics: [DTXDiagnostic] = []
        for file in dtxFiles {
            do {
                let chart = try parser.parse(url: file)
                charts[chart.difficulty] = chart
                diagnostics.append(contentsOf: chart.diagnostics)
            } catch {
                diagnostics.append(.init(.warning, error.localizedDescription))
            }
        }

        guard !charts.isEmpty else {
            throw DTXParserError.unreadableFile(directoryURL)
        }

        let firstChart = charts.values.sorted { $0.difficulty.rawValue < $1.difficulty.rawValue }.first!
        return DTXSong(
            directoryURL: directoryURL,
            title: firstChart.title,
            artist: firstChart.artist,
            charts: charts,
            diagnostics: diagnostics
        )
    }
}
