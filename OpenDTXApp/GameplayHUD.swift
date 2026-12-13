import SwiftUI
import UIKit

struct GameplayStage<Track: View>: View {
    let song: DTXSong
    let difficulty: DTXDifficulty
    let state: DTXJudgeState
    let fast: Int
    let slow: Int
    let lastJudgement: DTXJudgementResult?
    @ObservedObject var settings: GameplaySettings
    @ObservedObject var audioPlayer: AudioPlayer
    let loadingSamples: Bool
    let errorMessage: String?
    let onBack: () -> Void
    let onSettings: () -> Void
    let onPlay: () -> Void
    @ViewBuilder let track: () -> Track

    @State private var cover: UIImage?
    @State private var backdrop: UIImage?
    private var chart: DTXChart? { song.charts[difficulty] }

    var body: some View {
        GeometryReader { proxy in
            let size = proxy.size
            let side = min(max(size.width * 0.252, 226), size.width * 0.29)
            let rail: CGFloat = side >= 245 ? 18 : 0
            let inset = max(8, side * 0.055)
            let compact = size.height < 690 || side < 245
            let vertical = min(86, max(12, (size.height - 565) * 0.23))

            HStack(spacing: 0) {
                ScoreColumn(
                    state: state, totalNotes: chart?.notes.count ?? 0,
                    fast: fast, slow: slow, lastJudgement: lastJudgement, compact: compact
                )
                .padding(.leading, rail)
                .padding(.horizontal, inset)
                .frame(width: side)

                track()
                    .frame(width: size.width - side * 2, height: size.height)
                    .overlay { Rectangle().strokeBorder(.white.opacity(0.28), lineWidth: 1) }

                VStack(spacing: compact ? 10 : 16) {
                    songInfo(compact: compact)
                    Spacer(minLength: 0)
                    if let errorMessage {
                        Label(errorMessage, systemImage: "exclamationmark.triangle.fill")
                            .font(.subheadline.bold())
                            .padding(10)
                            .background(.black.opacity(0.86), in: RoundedRectangle(cornerRadius: 6))
                    } else if let chart, size.height >= 580 {
                        DensityPanel(chart: chart, audioPlayer: audioPlayer, compact: compact)
                    }
                    Spacer(minLength: 0)
                    options
                    controls
                }
                .padding(.trailing, rail)
                .padding(.horizontal, inset)
                .frame(width: side)
            }
            .padding(.vertical, vertical)
            .frame(width: size.width, height: size.height)
            .background {
                Color.black
                if let backdrop {
                    Image(uiImage: backdrop).resizable()
                }
            }
            .foregroundStyle(.white)
            .monospacedDigit()
            .task(id: size) {
                guard size.width > 0, size.height > 0 else { return }
                // Render the blurred scenery once at point resolution, outside the frame loop.
                let artwork = chart?.previewImageURL.flatMap { UIImage(contentsOfFile: $0.path) }
                cover = artwork
                let renderer = ImageRenderer(content: StageBackdrop(cover: artwork, rail: rail)
                    .frame(width: size.width, height: size.height))
                renderer.isOpaque = true
                backdrop = renderer.uiImage
            }
        }
        .ignoresSafeArea()
        .statusBarHidden()
    }

    private func songInfo(compact: Bool) -> some View {
        InstrumentPanel("NOW PLAYING") {
            HStack(spacing: 12) {
                Group {
                    if let cover {
                        Image(uiImage: cover).resizable().scaledToFill()
                    } else {
                        Image(systemName: "music.note").font(.largeTitle)
                    }
                }
                .frame(width: compact ? 64 : 80, height: compact ? 64 : 80)
                .clipped()
                .overlay { Rectangle().strokeBorder(Chrome.gold, lineWidth: 1.5) }

                VStack(alignment: .leading, spacing: 3) {
                    Text(difficulty.displayName)
                        .font(Chrome.caption)
                        .foregroundStyle(.black)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .background(levelColor)
                    Text(difficultyLevelText(chart?.level))
                        .font(.system(size: compact ? 28 : 34, weight: .bold).width(.condensed))
                    Text("BPM  \(chart?.initialBPM ?? 0, specifier: "%.0f")")
                        .font(.system(size: 14, weight: .bold))
                        .foregroundStyle(Chrome.silver)
                }
                .lineLimit(1)
                .minimumScaleFactor(0.75)
            }
            Text(song.title)
                .font(.system(size: compact ? 18 : 21, weight: .semibold))
                .lineLimit(2)
                .minimumScaleFactor(0.8)
            if !song.artist.isEmpty {
                Text(song.artist)
                    .font(.system(size: 15, weight: .medium))
                    .foregroundStyle(Chrome.silver)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
            }
        }
    }

    private var levelColor: Color {
        switch difficulty {
        case .bsc: .cyan
        case .adv: Chrome.gold
        case .ext: Color(red: 1, green: 0.36, blue: 0.38)
        case .mstr: Color(red: 0.95, green: 0.37, blue: 1)
        }
    }

    private var options: some View {
        InstrumentPanel("OPTIONS") {
            HStack(spacing: 4) {
                speedButton(-1)
                VStack(spacing: 0) {
                    Text("SPEED").font(Chrome.caption).foregroundStyle(Chrome.silver)
                    Text(settings.scrollSpeed.label)
                        .font(.system(size: 26, weight: .bold).width(.condensed))
                        .lineLimit(1)
                        .minimumScaleFactor(0.7)
                }
                .frame(maxWidth: .infinity)
                speedButton(1)
            }
            HStack(spacing: 4) {
                InputMode(midi: settings.midi, autoPlay: settings.autoPlayEnabled)
                Spacer(minLength: 0)
                Button(action: onSettings) {
                    Label("设置", systemImage: "slider.horizontal.3")
                        .font(.system(size: 16, weight: .bold))
                        .frame(minWidth: 70, minHeight: 44)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("游玩设置")
            }
        }
    }

    private func speedButton(_ step: Double) -> some View {
        Button {
            settings.scrollSpeed.sliderPosition += step
        } label: {
            Image(systemName: step < 0 ? "minus" : "plus")
                .font(.headline.bold())
                .frame(width: 44, height: 44)
                .background(.white.opacity(0.13), in: RoundedRectangle(cornerRadius: 5))
        }
        .buttonStyle(.plain)
        .disabled(!ScrollSpeed.sliderRange.contains(settings.scrollSpeed.sliderPosition + step))
        .accessibilityLabel(step < 0 ? "降低下落速度" : "提高下落速度")
        .accessibilityValue(settings.scrollSpeed.label)
    }

    private var controls: some View {
        let loading = loadingSamples || audioPlayer.isLoading
        return HStack(spacing: 10) {
            Button(action: onBack) {
                Image(systemName: "chevron.backward")
                    .frame(width: 52, height: 52)
                    .background(Chrome.metal, in: RoundedRectangle(cornerRadius: 6))
            }
            .accessibilityLabel("返回选曲")
            Button(action: onPlay) {
                Label(loading ? "加载中" : audioPlayer.isPlaying ? "暂停" : "播放",
                      systemImage: audioPlayer.isPlaying ? "pause.fill" : "play.fill")
                    .frame(maxWidth: .infinity, minHeight: 52)
                    .background(Chrome.gold.gradient, in: RoundedRectangle(cornerRadius: 6))
            }
            .disabled(loading)
        }
        .buttonStyle(.plain)
        .foregroundStyle(.black)
        .font(.system(size: 19, weight: .bold))
        .compositingGroup()
        .shadow(color: .black.opacity(0.45), radius: 3, y: 2)
    }
}

private struct InputMode: View {
    @ObservedObject var midi: MIDIInputManager
    let autoPlay: Bool

    var body: some View {
        HStack(spacing: 6) {
            Circle().fill(autoPlay ? Chrome.gold : .mint).frame(width: 8, height: 8)
            Text(autoPlay ? "AUTO" : midi.isConnected ? "MIDI" : "手动")
                .font(Chrome.caption)
        }
        .accessibilityLabel(autoPlay ? "自动演奏" : midi.isConnected ? "MIDI 已连接" : "手动演奏")
    }
}

struct GameplayScore {
    let state: DTXJudgeState
    let totalNotes: Int

    private var completion: Double {
        guard totalNotes > 0 else { return 0 }
        let weighted = Double(state.perfectCount)
            + Double(state.greatCount) * 0.8
            + Double(state.goodCount) * 0.5
            + Double(state.poorCount) * 0.2
        return min(weighted / Double(totalNotes), 1)
    }

    var text: String { String(format: "%07d", Int(completion * 1_000_000)) }
    var completionText: String { String(format: "%.2f%%", completion * 100) }
}

private struct ScoreColumn: View {
    let state: DTXJudgeState
    let totalNotes: Int
    let fast: Int
    let slow: Int
    let lastJudgement: DTXJudgementResult?
    let compact: Bool

    var body: some View {
        let score = GameplayScore(state: state, totalNotes: totalNotes)
        VStack(spacing: compact ? 10 : 16) {
            readout("SCORE", value: score.text)
                .padding(.top, 20)
            Spacer(minLength: 0)
            VStack(spacing: 4) {
                Text(String(state.combo))
                    .font(.system(size: compact ? 66 : 88, weight: .black).italic().width(.condensed))
                    .lineLimit(1)
                    .minimumScaleFactor(0.62)
                    .foregroundStyle(Chrome.metal)
                    .shadow(color: .black, radius: 1, y: 3)
                HStack {
                    Rectangle().frame(height: 2)
                    Text("COMBO")
                        .fixedSize()
                        .font(.system(size: 19, weight: .black).italic().width(.expanded))
                        .tracking(1.5)
                    Rectangle().frame(height: 2)
                }
                .padding(.horizontal, 12)
                Group {
                    if let result = lastJudgement {
                        HStack {
                            Text(result.judgement.title)
                                .font(.system(size: 21, weight: .black).italic())
                            if result.judgement != .miss && result.judgement != .bad {
                                Text(String(format: "%+.0f ms", result.offsetMilliseconds))
                                    .font(.system(size: 15, weight: .bold))
                            }
                        }
                        .foregroundStyle(result.judgement.tint)
                    } else {
                        Color.clear
                    }
                }
                .frame(height: 34)
            }
            .shadow(color: .black.opacity(0.85), radius: 2, y: 2)
            Spacer(minLength: 0)
            InstrumentPanel("SCORE DETAIL") {
                JudgementRows(state: state, compact: compact)
                HStack {
                    Text("MAX COMBO").font(Chrome.caption).lineLimit(1).minimumScaleFactor(0.8)
                    Spacer()
                    Text(String(state.maxCombo)).font(.headline)
                }
                Rectangle().fill(.white.opacity(0.3)).frame(height: 1)
                HStack(spacing: 4) {
                    Text("FAST").foregroundStyle(DTXJudgement.good.tint)
                    Text(String(fast))
                    Spacer(minLength: 2)
                    Text("SLOW").foregroundStyle(DTXJudgement.miss.tint)
                    Text(String(slow))
                }
                .font(.system(size: 16, weight: .bold))
                .lineLimit(1)
                .minimumScaleFactor(0.8)
            }
            readout("完成率", value: score.completionText)
        }
    }

    private func readout(_ label: String, value: String) -> some View {
        HStack(spacing: 3) {
            Text(label)
                .fixedSize()
                .font(.system(size: compact ? 15 : 18, weight: .black).italic())
                .foregroundStyle(.black)
                .padding(.leading, 9)
                .padding(.trailing, 18)
                .frame(maxHeight: .infinity)
                .background(Chrome.metal, in: SlantedEdge())
            Text(value)
                .font(.system(size: 37, weight: .medium).width(.condensed))
                .lineLimit(1)
                .minimumScaleFactor(0.58)
                .frame(maxWidth: .infinity, alignment: .trailing)
                .padding(.trailing, 10)
        }
        .frame(height: 52)
        .modifier(PanelFinish())
    }
}

private extension DTXJudgement {
    var title: String {
        switch self {
        case .perfect: "PERFECT"
        case .great: "GREAT"
        case .good: "GOOD"
        case .poor: "POOR"
        case .miss: "MISS"
        case .bad: "BAD"
        }
    }

    var tint: Color {
        switch self {
        case .perfect: Chrome.gold
        case .great: Color(red: 0.32, green: 0.97, blue: 0.32)
        case .good: Color(red: 0.27, green: 0.77, blue: 1)
        case .poor: Color(red: 0.79, green: 0.54, blue: 1)
        case .miss, .bad: Color(red: 1, green: 0.38, blue: 0.4)
        }
    }
}

struct JudgementRows: View {
    let state: DTXJudgeState
    let compact: Bool

    private var judged: Int {
        state.perfectCount + state.greatCount + state.goodCount + state.poorCount + state.missCount
    }

    var body: some View {
        VStack(spacing: compact ? 5 : 8) {
            row(.perfect, state.perfectCount)
            row(.great, state.greatCount)
            row(.good, state.goodCount)
            row(.poor, state.poorCount)
            row(.miss, state.missCount)
        }
        .monospacedDigit()
    }

    private func row(_ judgement: DTXJudgement, _ count: Int) -> some View {
        HStack(spacing: 5) {
            Text(judgement.title)
                .font(.system(size: compact ? 13 : 15, weight: .heavy).width(.condensed))
                .foregroundStyle(.black)
                .frame(width: compact ? 68 : 78, height: compact ? 21 : 25)
                .background(judgement.tint.gradient, in: RoundedRectangle(cornerRadius: 2))
            Text(String(count))
                .font(.system(size: compact ? 17 : 20, weight: .semibold))
                .frame(maxWidth: .infinity, alignment: .trailing)
            Text(String(format: "%.0f%%", Double(count) * 100 / Double(max(1, judged))))
                .font(.system(size: compact ? 14 : 16, weight: .medium))
                .foregroundStyle(Chrome.silver)
                .frame(width: compact ? 43 : 51, alignment: .trailing)
        }
        .lineLimit(1)
        .minimumScaleFactor(0.8)
    }
}

private struct DensityPanel: View {
    let chart: DTXChart
    @ObservedObject var audioPlayer: AudioPlayer
    let compact: Bool
    @State private var density: [CGFloat] = []
    @State private var duration: TimeInterval = 0

    var body: some View {
        InstrumentPanel("NOTE DENSITY") {
            TimelineView(.animation(minimumInterval: 0.25, paused: !audioPlayer.isPlaying)) { _ in
                let progress = duration > 0 ? min(audioPlayer.currentTime / duration, 1) : 0
                Canvas { context, size in
                    guard !density.isEmpty else { return }
                    let width = size.width / CGFloat(density.count)
                    let cursor = size.width * progress
                    for index in 1...4 {
                        let y = size.height * CGFloat(index) / 4
                        context.fill(Path(CGRect(x: 0, y: y - 1, width: size.width, height: 1)),
                                     with: .color(.white.opacity(0.18)))
                    }
                    for (index, fraction) in density.enumerated() {
                        let x = width * CGFloat(index)
                        let height = fraction * size.height
                        let bar = CGRect(x: x, y: size.height - height, width: width - 1, height: height)
                        context.fill(Path(bar), with: .color(x < cursor ? .mint : Chrome.silver.opacity(0.62)))
                    }
                    context.fill(Path(CGRect(x: cursor, y: 0, width: 2, height: size.height)),
                                 with: .color(Chrome.gold))
                }
            }
            .frame(height: compact ? 46 : 76)
            .accessibilityHidden(true)
            HStack {
                Text("NOTES").font(Chrome.caption)
                Spacer()
                Text(String(chart.notes.count)).font(.headline)
            }
        }
        .task(id: chart.sourceURL) {
            // Bin once per chart. Only the cursor needs to follow the audio clock.
            let bins = await Task.detached(priority: .utility) { [chart] in
                let times = chart.notes.map { chart.seconds(at: $0.beat) }
                let end = times.max() ?? 0
                var counts = [CGFloat](repeating: 0, count: 48)
                if end > 0 {
                    for time in times {
                        let index = Int(max(0, time / end) * Double(counts.count))
                        counts[min(index, counts.count - 1)] += 1
                    }
                }
                let peak = max(counts.max() ?? 0, 1)
                return (counts.map { $0 / peak }, end)
            }.value
            guard !Task.isCancelled else { return }
            (density, duration) = bins
        }
    }
}

private enum Chrome {
    static let gold = Color(red: 1, green: 0.9, blue: 0.14)
    static let silver = Color(red: 0.81, green: 0.84, blue: 0.88)
    static let metal = LinearGradient(
        colors: [.white, silver, .white.opacity(0.94)],
        startPoint: .top, endPoint: .bottom
    )
    static let caption = Font.system(size: 13, weight: .black).italic().width(.expanded)
}

private struct SlantedEdge: Shape {
    func path(in rect: CGRect) -> Path {
        var path = Path()
        path.move(to: .zero)
        path.addLine(to: CGPoint(x: rect.maxX, y: 0))
        path.addLine(to: CGPoint(x: rect.maxX - 16, y: rect.maxY))
        path.addLine(to: CGPoint(x: 0, y: rect.maxY))
        path.closeSubpath()
        return path
    }
}

private struct PanelFinish: ViewModifier {
    func body(content: Content) -> some View {
        let outline = RoundedRectangle(cornerRadius: 6)
        content
            .clipShape(outline)
            .background {
                outline.fill(Color(white: 0.045).opacity(0.96))
                    .shadow(color: .black.opacity(0.32), radius: 3, y: 2)
            }
            .overlay { outline.strokeBorder(Chrome.metal, lineWidth: 1.6) }
    }
}

private struct InstrumentPanel<Content: View>: View {
    let title: String
    @ViewBuilder let content: () -> Content

    init(_ title: String, @ViewBuilder content: @escaping () -> Content) {
        self.title = title
        self.content = content
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            content()
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .modifier(PanelFinish())
        .overlay(alignment: .topTrailing) {
            Text(title)
                .font(Chrome.caption)
                .foregroundStyle(.black)
                .padding(.leading, 22)
                .padding(.trailing, 10)
                .frame(height: 22)
                .background { SlantedEdge().fill(Chrome.metal).rotationEffect(.degrees(180)) }
                .offset(y: -20)
        }
        .padding(.top, 20)
    }
}

private struct StageBackdrop: View {
    let cover: UIImage?
    let rail: CGFloat

    var body: some View {
        GeometryReader { proxy in
            let size = proxy.size
            ZStack {
                LinearGradient(colors: [Color(white: 0.09), Color(white: 0.36), Color(white: 0.16)],
                               startPoint: .top, endPoint: .bottom)
                if let cover {
                    Image(uiImage: cover)
                        .resizable().scaledToFill()
                        .frame(width: size.width, height: size.height)
                        .saturation(0.28)
                        .blur(radius: 3)
                        .opacity(0.35)
                }
                LinearGradient(colors: [.black.opacity(0.65), .clear, .blue.opacity(0.09), .black.opacity(0.32)],
                               startPoint: .top, endPoint: .bottom)
                HStack(spacing: 0) {
                    lights
                    lights.scaleEffect(x: -1, y: 1).opacity(0.6)
                }
                if rail > 0 {
                    HStack {
                        edge
                        Spacer()
                        edge
                    }
                    .padding(.vertical, size.height * 0.12)
                }
            }
            .frame(width: size.width, height: size.height)
            .clipped()
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    private var lights: some View {
        GeometryReader { proxy in
            let size = proxy.size
            Canvas { context, _ in
                context.addFilter(.blur(radius: 6))
                for x in [0.24, 0.47] {
                    let lamp = CGPoint(x: size.width * x, y: 16)
                    let base = CGPoint(x: size.width * (x == 0.24 ? -0.19 : 0.19), y: size.height * 0.82)
                    var cone = Path()
                    cone.move(to: CGPoint(x: lamp.x - 10, y: lamp.y))
                    cone.addLine(to: CGPoint(x: lamp.x + 10, y: lamp.y))
                    cone.addLine(to: CGPoint(x: base.x + size.width * 0.26, y: base.y))
                    cone.addLine(to: CGPoint(x: base.x - size.width * 0.26, y: base.y))
                    cone.closeSubpath()
                    context.fill(cone, with: .linearGradient(
                        Gradient(colors: [.white.opacity(x == 0.24 ? 0.9 : 0.42), Chrome.silver.opacity(0.24), .clear]),
                        startPoint: lamp, endPoint: base))
                }
            }
            RadialGradient(colors: [.white.opacity(0.38), .clear], center: .bottomLeading,
                           startRadius: 0, endRadius: size.width * 0.78)
        }
    }

    private var edge: some View {
        VStack(spacing: 0) {
            arrows
            LinearGradient(colors: [.gray, .black, Color(white: 0.35)], startPoint: .leading, endPoint: .trailing)
                .padding(.horizontal, 2)
            arrows
        }
        .frame(width: rail)
        .background(Chrome.metal, in: RoundedRectangle(cornerRadius: 3))
    }

    private var arrows: some View {
        VStack(spacing: -2) {
            ForEach(0..<3) { _ in
                Image(systemName: "chevron.up").font(.system(size: 10, weight: .black))
            }
        }
        .foregroundStyle(.black)
        .padding(.vertical, 6)
    }
}
