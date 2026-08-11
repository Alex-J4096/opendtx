import Foundation
import Testing
@testable import OpenDTXCore

private func chartsRoot() -> URL {
    URL(fileURLWithPath: #filePath)
        .deletingLastPathComponent()
        .deletingLastPathComponent()
        .deletingLastPathComponent()
        .appendingPathComponent("DTX_charts", isDirectory: true)
}

private func introductionChartRoot() -> URL {
    chartsRoot().appendingPathComponent("Introduction (Full)", isDirectory: true)
}

@Test func parsesTheProvidedIntroductionSong() throws {
    let song = try DTXLibraryScanner().scanSong(directoryURL: introductionChartRoot())

    #expect(song.charts.count == 4)
    #expect(song.charts[.bsc]?.level == 30)
    #expect(song.charts[.adv]?.level == 50)
    #expect(song.charts[.ext]?.level == 64)
    #expect(song.charts[.mstr]?.level == 74)
    #expect(song.charts[.mstr]?.notes.isEmpty == false)
    #expect(song.charts[.mstr]?.mainAudioURL?.lastPathComponent == "bgm_d.ogg")
    if let splashURL = song.charts[.mstr]?.waveURL(for: "0V") {
        #expect(FileManager.default.fileExists(atPath: splashURL.path))
    } else {
        Issue.record("0V 音色路径未解析")
    }
}

@Test func parsesShiftJISMetadata() throws {
    let chartURL = introductionChartRoot().appendingPathComponent("mstr.dtx")
    let chart = try DTXParser().parse(url: chartURL)

    #expect(chart.title.contains("イントロダクション"))
    #expect(chart.artist.contains("Ayase"))
    #expect(chart.initialBPM == 165)
}

@Test func convertsTempoChangesToSeconds() {
    let chart = DTXParser().parse(
        text: "#BPM: 120\n#BPM01: 60\n#00408: 01",
        difficulty: .bsc
    )

    #expect(chart.seconds(at: 2) == 1.0)
}

@Test func preservesMeasureCountForRendering() {
    let chart = DTXParser().parse(
        text: "#00011: 0100\n#00211: 0100\n#BPM: 120",
        difficulty: .bsc
    )

    #expect(chart.measureCount == 3)
}

@Test func parsesWaveVolumeAndPanAliasesRegardlessOfOrder() {
    let chart = DTXParser().parse(
        text: "#WAVVOL01: 65\n#WAVPAN01: -25\n#WAV01: snare.ogg\n#00012: 01",
        difficulty: .bsc
    )

    #expect(chart.waves["01"]?.volume == 65)
    #expect(chart.waves["01"]?.pan == -25)
    #expect(chart.notes.first?.waveKey == "01")
}

@Test func appliesDTXmaniaHitWindowsAndComboRules() {
    let chart = DTXParser().parse(
        text: "#BPM: 120\n#00011: 0100\n#00111: 0100\n#00211: 0100\n#00311: 0100",
        difficulty: .bsc
    )
    var session = DTXJudgeSession(chart: chart)

    let perfect = session.hit(channel: "11", at: 0.034)
    #expect(perfect?.judgement == .perfect)
    #expect(perfect?.offsetMilliseconds == 34)
    #expect(session.state.combo == 1)

    let great = session.hit(channel: "11", at: 2.067)
    #expect(great?.judgement == .great)
    #expect(session.state.combo == 2)

    let poor = session.hit(channel: "11", at: 4.117)
    #expect(poor?.judgement == .poor)
    #expect(session.state.combo == 0)

    let miss = session.advance(to: 6.118)
    #expect(miss.count == 1)
    #expect(miss.first?.judgement == .miss)
    #expect(session.state.missCount == 1)
}

@Test func appliesPedalLagBeforeJudgement() {
    let chart = DTXParser().parse(
        text: "#BPM: 120\n#00013: 0100",
        difficulty: .bsc
    )
    var session = DTXJudgeSession(
        chart: chart,
        configuration: DTXJudgeConfiguration(pedalLagMilliseconds: 20)
    )

    #expect(session.hit(channel: "13", at: -0.020)?.judgement == .perfect)
}

@Test func chartAutoPlayerGeneratesPerfectEvents() {
    let chart = DTXParser().parse(
        text: "#BPM: 120\n#00011: 0100\n#00112: 0100\n#00213: 0100",
        difficulty: .bsc
    )
    var autoPlayer = ChartAutoPlayer(chart: chart)

    let firstEvents = autoPlayer.advance(to: 2.1)
    #expect(firstEvents.count == 2)
    #expect(firstEvents.allSatisfy { $0.judgement == .perfect })
    #expect(firstEvents.allSatisfy { $0.offsetMilliseconds == 0 })
    #expect(firstEvents.map(\.noteIndex) == [0, 1])
    #expect(autoPlayer.state.combo == 2)

    let secondEvents = autoPlayer.advance(to: 4.1)
    #expect(secondEvents.count == 1)
    #expect(secondEvents.first?.judgement == .perfect)
    #expect(secondEvents.first?.noteIndex == 2)
    #expect(autoPlayer.state.combo == 3)

    #expect(autoPlayer.advance(to: 4.1).isEmpty)
}
