import SwiftUI
import UIKit

struct GameplaySelection: Hashable {
    let songID: URL
    let difficulty: DTXDifficulty
}

struct ContentView: View {
    @StateObject private var model = LibraryViewModel()
    @State private var navigationPath = NavigationPath()

    var body: some View {
        NavigationStack(path: $navigationPath) {
            SongLibraryView(
                songs: model.songs,
                audioPlayer: model.audioPlayer,
                settings: model.settings
            ) { song, difficulty in
                navigationPath.append(GameplaySelection(songID: song.id, difficulty: difficulty))
            }
            .navigationDestination(for: GameplaySelection.self) { selection in
                if let song = model.songs.first(where: { $0.id == selection.songID }) {
                    SongView(
                        song: song,
                        difficulty: selection.difficulty,
                        audioPlayer: model.audioPlayer,
                        settings: model.settings
                    )
                } else {
                    ContentUnavailableView("歌曲不存在", systemImage: "music.note.slash")
                }
            }
        }
        .task { model.loadBundledLibrary() }
    }
}

@MainActor
final class LibraryViewModel: ObservableObject {
    @Published private(set) var songs: [DTXSong] = []

    let audioPlayer = AudioPlayer()
    let settings = GameplaySettings()

    func loadBundledLibrary() {
        guard let root = Bundle.main.resourceURL?.appendingPathComponent("DTX_charts") else { return }
        songs = (try? DTXLibraryScanner().scan(rootURL: root)) ?? []
    }
}

@MainActor
final class GameplaySettings: ObservableObject {
    @Published var scrollSpeed = 1.0
    @Published var judgementLinePosition = 0.0
    @Published var volume = 1.0
    @Published var autoPlayEnabled = true

    let midi = MIDIInputManager()
}

private enum OpenDTXPalette {
    static let navy = Color(red: 0.025, green: 0.055, blue: 0.20)
    static let deepBlue = Color(red: 0.035, green: 0.12, blue: 0.38)
    static let blue = Color(red: 0.08, green: 0.38, blue: 0.78)
    static let cyan = Color(red: 0.26, green: 0.86, blue: 0.98)
    static let yellow = Color(red: 1.0, green: 0.82, blue: 0.24)
    static let purple = Color(red: 0.42, green: 0.20, blue: 0.82)
    static let pink = Color(red: 0.94, green: 0.22, blue: 0.55)
    static let whiteBlue = Color(red: 0.80, green: 0.92, blue: 1.0)
}

private enum LibraryPhase {
    case songs
    case difficulties
}

struct SongLibraryView: View {
    let songs: [DTXSong]
    let audioPlayer: AudioPlayer
    let settings: GameplaySettings
    let onPlay: (DTXSong, DTXDifficulty) -> Void

    @State private var selectedSongID: URL?
    @State private var selectedDifficulty: DTXDifficulty?
    @State private var phase: LibraryPhase = .songs
    @State private var showSettings = false

    private var selectedSong: DTXSong? {
        guard !songs.isEmpty else { return nil }
        guard let selectedSongID else { return songs[0] }
        return songs.first(where: { $0.id == selectedSongID }) ?? songs[0]
    }

    var body: some View {
        GeometryReader { geometry in
            ZStack {
                background

                VStack(spacing: 0) {
                    topBar

                    HStack(spacing: 0) {
                        SongDetailsPanel(
                            song: selectedSong,
                            selectedDifficulty: selectedDifficulty
                        )
                        .frame(width: min(max(geometry.size.width * 0.41, 340), 500))

                        Rectangle()
                            .fill(.white.opacity(0.16))
                            .frame(width: 1)

                        menuPanel
                    }
                    .frame(maxHeight: .infinity)

                    bottomBar
                }
                .frame(maxWidth: 1280, maxHeight: .infinity)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .toolbar(.hidden, for: .navigationBar)
        .fullScreenCover(isPresented: $showSettings) {
            GameplaySettingsView(settings: settings)
        }
        .onAppear { selectFirstSongIfNeeded() }
        .onChange(of: songs.map(\.id)) { _, _ in selectFirstSongIfNeeded() }
    }

    private var background: some View {
        LinearGradient(
            colors: [OpenDTXPalette.navy, OpenDTXPalette.deepBlue, OpenDTXPalette.blue.opacity(0.78)],
            startPoint: .topLeading,
            endPoint: .bottomTrailing
        )
        .ignoresSafeArea()
        .overlay {
            GeometryReader { proxy in
                Circle()
                    .fill(OpenDTXPalette.cyan.opacity(0.10))
                    .frame(width: proxy.size.width * 0.68)
                    .blur(radius: 30)
                    .offset(x: proxy.size.width * 0.62, y: -proxy.size.height * 0.16)
            }
            .ignoresSafeArea()
        }
    }

    private var topBar: some View {
        HStack(spacing: 14) {
            HStack(spacing: 8) {
                Image(systemName: "music.note.house.fill")
                    .foregroundStyle(OpenDTXPalette.yellow)
                Text("OPEN DTX")
                    .font(.system(.headline, design: .rounded, weight: .black))
                    .tracking(1.2)
            }
            .foregroundStyle(.white)

            Rectangle()
                .fill(.white.opacity(0.28))
                .frame(width: 1, height: 20)

            Text(phase == .songs ? "曲目选择" : "难度选择")
                .font(.subheadline.weight(.bold))
                .foregroundStyle(OpenDTXPalette.whiteBlue)

            Spacer()

            Text(phase == .songs ? "SELECT SONG" : "SELECT DIFFICULTY")
                .font(.caption.weight(.bold).monospaced())
                .foregroundStyle(.white.opacity(0.58))
        }
        .padding(.horizontal, 24)
        .padding(.vertical, 15)
        .background(.black.opacity(0.22))
    }

    @ViewBuilder
    private var menuPanel: some View {
        VStack(spacing: 0) {
            HStack(alignment: .lastTextBaseline) {
                Text(phase == .songs ? "曲目菜单" : "选择难度系数")
                    .font(.system(.title2, design: .rounded, weight: .black))
                    .foregroundStyle(.white)
                Spacer()
                if phase == .songs {
                    Text("\(songs.count) 首")
                } else if let selectedSong {
                    Text("\(selectedSong.availableDifficulties.count) 个难度")
                }
            }
            .foregroundStyle(OpenDTXPalette.whiteBlue)
            .padding(.horizontal, 22)
            .padding(.vertical, 17)

            Rectangle()
                .fill(.white.opacity(0.16))
                .frame(height: 1)

            if songs.isEmpty {
                ContentUnavailableView(
                    "曲库为空",
                    systemImage: "music.note.list",
                    description: Text("请将歌曲目录放入 DTX_charts 后重试。")
                )
                .foregroundStyle(.white)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if phase == .songs {
                songMenu
            } else {
                difficultyMenu
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(.black.opacity(0.16))
    }

    private var songMenu: some View {
        ScrollViewReader { proxy in
            ScrollView(.vertical) {
                LazyVStack(spacing: 8) {
                    ForEach(songs) { song in
                        Button {
                            withAnimation(.easeOut(duration: 0.18)) {
                                selectSong(song)
                                proxy.scrollTo(song.id, anchor: .center)
                            }
                        } label: {
                            SongMenuRow(song: song, isSelected: song.id == selectedSong?.id)
                        }
                        .buttonStyle(.plain)
                        .id(song.id)
                    }
                }
                .padding(14)
            }
            .scrollIndicators(.hidden)
        }
    }

    @ViewBuilder
    private var difficultyMenu: some View {
        if let selectedSong {
            ScrollView(.vertical) {
                LazyVStack(spacing: 10) {
                    ForEach(selectedSong.availableDifficulties, id: \.self) { difficulty in
                        if let chart = selectedSong.charts[difficulty] {
                            Button {
                                withAnimation(.easeOut(duration: 0.18)) {
                                    selectedDifficulty = difficulty
                                }
                            } label: {
                                DifficultyMenuRow(
                                    difficulty: difficulty,
                                    chart: chart,
                                    isSelected: difficulty == selectedDifficulty
                                )
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
                .padding(18)
            }
            .scrollIndicators(.hidden)
        } else {
            ContentUnavailableView("先选择一首歌曲", systemImage: "music.note")
                .foregroundStyle(.white)
        }
    }

    private var bottomBar: some View {
        HStack(spacing: 12) {
            ArcadeButton(title: phase == .songs ? "返回" : "返回曲目", systemImage: "arrow.left") {
                if phase == .difficulties {
                    withAnimation(.easeInOut(duration: 0.2)) {
                        phase = .songs
                    }
                }
            }
            .disabled(phase == .songs)

            ArcadeButton(title: "设置", systemImage: "slider.horizontal.3") {
                showSettings = true
            }

            Spacer()

            ArcadeButton(
                title: phase == .songs ? "确认曲目" : "开始游玩",
                systemImage: "arrow.right"
            ) {
                if phase == .songs {
                    guard let selectedSong else { return }
                    selectedDifficulty = selectedSong.availableDifficulties.first
                    withAnimation(.easeInOut(duration: 0.2)) {
                        phase = .difficulties
                    }
                } else if let selectedSong, let selectedDifficulty {
                    onPlay(selectedSong, selectedDifficulty)
                }
            }
            .disabled(phase == .songs ? selectedSong == nil : selectedDifficulty == nil)
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 13)
        .background(.black.opacity(0.28))
    }

    private func selectFirstSongIfNeeded() {
        guard let firstSong = songs.first else {
            selectedSongID = nil
            selectedDifficulty = nil
            return
        }
        if selectedSongID == nil || !songs.contains(where: { $0.id == selectedSongID }) {
            selectSong(firstSong)
        }
    }

    private func selectSong(_ song: DTXSong) {
        selectedSongID = song.id
        selectedDifficulty = song.availableDifficulties.first
    }
}

private struct SongDetailsPanel: View {
    let song: DTXSong?
    let selectedDifficulty: DTXDifficulty?

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                if let song {
                    SongArtworkView(url: artworkURL(for: song))
                        .aspectRatio(1, contentMode: .fit)
                        .overlay(alignment: .bottomLeading) {
                            Text("NOW SELECTED")
                                .font(.caption2.weight(.black).monospaced())
                                .padding(.horizontal, 10)
                                .padding(.vertical, 6)
                                .background(OpenDTXPalette.yellow, in: Capsule())
                                .foregroundStyle(OpenDTXPalette.navy)
                                .padding(12)
                        }
                        .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
                        .overlay {
                            RoundedRectangle(cornerRadius: 18, style: .continuous)
                                .stroke(.white.opacity(0.44), lineWidth: 2)
                        }

                    VStack(alignment: .leading, spacing: 5) {
                        Text(song.title)
                            .font(.system(.title, design: .rounded, weight: .black))
                            .foregroundStyle(.white)
                            .lineLimit(2)
                        Text(song.artist.isEmpty ? "未知艺术家" : song.artist)
                            .font(.subheadline.weight(.medium))
                            .foregroundStyle(OpenDTXPalette.whiteBlue.opacity(0.78))
                            .lineLimit(1)
                    }

                    HStack(spacing: 10) {
                        if let chart = firstChart(in: song) {
                            StatChip(title: "BPM", value: String(format: "%.0f", chart.initialBPM))
                            StatChip(title: "NOTES", value: "\(chart.notes.count)")
                        }
                    }

                    VStack(alignment: .leading, spacing: 8) {
                        Text("难度系数")
                            .font(.caption.weight(.black).monospaced())
                            .foregroundStyle(OpenDTXPalette.whiteBlue.opacity(0.68))

                        ForEach(song.availableDifficulties, id: \.self) { difficulty in
                            if let chart = song.charts[difficulty] {
                                DifficultyStatRow(
                                    difficulty: difficulty,
                                    level: chart.level,
                                    isSelected: difficulty == selectedDifficulty
                                )
                            }
                        }
                    }
                } else {
                    ContentUnavailableView("选择一首歌曲", systemImage: "music.note.list")
                        .foregroundStyle(.white)
                        .frame(maxWidth: .infinity, minHeight: 360)
                }
            }
            .padding(24)
        }
        .scrollIndicators(.hidden)
        .background(.black.opacity(0.18))
    }

    private func artworkURL(for song: DTXSong) -> URL? {
        song.availableDifficulties.compactMap { song.charts[$0]?.previewImageURL }.first
    }

    private func firstChart(in song: DTXSong) -> DTXChart? {
        song.availableDifficulties.compactMap { song.charts[$0] }.first
    }
}

private struct SongMenuRow: View {
    let song: DTXSong
    let isSelected: Bool

    var body: some View {
        HStack(spacing: 12) {
            SongArtworkView(url: artworkURL)
                .frame(width: 54, height: 54)
                .clipShape(RoundedRectangle(cornerRadius: 9, style: .continuous))

            VStack(alignment: .leading, spacing: 4) {
                Text(song.title)
                    .font(.headline.weight(.bold))
                    .foregroundStyle(.white)
                    .lineLimit(1)
                Text(song.artist.isEmpty ? "未知艺术家" : song.artist)
                    .font(.caption)
                    .foregroundStyle(OpenDTXPalette.whiteBlue.opacity(0.65))
                    .lineLimit(1)
                Text(song.availableDifficulties.map(\.displayName).joined(separator: "  ·  "))
                    .font(.caption2.weight(.bold).monospaced())
                    .foregroundStyle(isSelected ? OpenDTXPalette.navy : OpenDTXPalette.cyan)
                    .lineLimit(1)
            }

            Spacer(minLength: 8)

            Image(systemName: isSelected ? "chevron.right.2" : "chevron.right")
                .font(.caption.weight(.black))
                .foregroundStyle(isSelected ? OpenDTXPalette.navy : .white.opacity(0.38))
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 9)
        .background(
            isSelected
                ? AnyShapeStyle(LinearGradient(
                    colors: [OpenDTXPalette.yellow, OpenDTXPalette.cyan],
                    startPoint: .leading,
                    endPoint: .trailing
                ))
                : AnyShapeStyle(.white.opacity(0.07)),
            in: RoundedRectangle(cornerRadius: 12, style: .continuous)
        )
        .overlay {
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .stroke(isSelected ? .white.opacity(0.72) : .white.opacity(0.08), lineWidth: 1)
        }
    }

    private var artworkURL: URL? {
        song.availableDifficulties.compactMap { song.charts[$0]?.previewImageURL }.first
    }
}

private struct DifficultyMenuRow: View {
    let difficulty: DTXDifficulty
    let chart: DTXChart
    let isSelected: Bool

    var body: some View {
        HStack(spacing: 16) {
            VStack(alignment: .leading, spacing: 3) {
                Text(difficulty.displayName)
                    .font(.caption.weight(.black).monospaced())
                    .foregroundStyle(difficultyColor(difficulty))
                Text("LEVEL \(difficultyLevelText(chart.level))")
                    .font(.system(.title, design: .rounded, weight: .black))
                    .foregroundStyle(.white)
            }

            Spacer()

            VStack(alignment: .trailing, spacing: 4) {
                Text("\(chart.notes.count) NOTES")
                Text("BPM \(chart.initialBPM, specifier: "%.0f")")
            }
            .font(.caption.weight(.bold).monospaced())
            .foregroundStyle(OpenDTXPalette.whiteBlue.opacity(0.72))

            Image(systemName: isSelected ? "checkmark.circle.fill" : "circle")
                .font(.title2)
                .foregroundStyle(isSelected ? OpenDTXPalette.yellow : .white.opacity(0.32))
        }
        .padding(.horizontal, 18)
        .padding(.vertical, 15)
        .background(
            isSelected
                ? AnyShapeStyle(difficultyColor(difficulty).opacity(0.30))
                : AnyShapeStyle(.white.opacity(0.07)),
            in: RoundedRectangle(cornerRadius: 14, style: .continuous)
        )
        .overlay {
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .stroke(isSelected ? difficultyColor(difficulty) : .white.opacity(0.10), lineWidth: isSelected ? 2 : 1)
        }
    }
}

private struct DifficultyStatRow: View {
    let difficulty: DTXDifficulty
    let level: Int?
    let isSelected: Bool

    var body: some View {
        HStack(spacing: 10) {
            RoundedRectangle(cornerRadius: 3, style: .continuous)
                .fill(difficultyColor(difficulty))
                .frame(width: 7)

            Text(difficulty.displayName)
                .font(.caption.weight(.black).monospaced())
                .foregroundStyle(.white.opacity(0.84))

            Spacer()

            Text(difficultyLevelText(level))
                .font(.system(.title3, design: .rounded, weight: .black))
                .foregroundStyle(isSelected ? OpenDTXPalette.yellow : .white)
                .monospacedDigit()
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .background(.white.opacity(isSelected ? 0.15 : 0.07), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
    }
}

private struct StatChip: View {
    let title: String
    let value: String

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title)
                .font(.caption2.weight(.black).monospaced())
                .foregroundStyle(OpenDTXPalette.whiteBlue.opacity(0.62))
            Text(value)
                .font(.headline.weight(.black).monospacedDigit())
                .foregroundStyle(.white)
        }
        .padding(.horizontal, 11)
        .padding(.vertical, 8)
        .background(.black.opacity(0.22), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
    }
}

private struct SongArtworkView: View {
    let url: URL?

    var body: some View {
        ZStack {
            LinearGradient(
                colors: [OpenDTXPalette.purple, OpenDTXPalette.blue, OpenDTXPalette.cyan],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )

            Circle()
                .stroke(.white.opacity(0.35), lineWidth: 2)
                .frame(width: 100, height: 100)
                .rotationEffect(.degrees(22))
            Image(systemName: "music.note")
                .font(.system(size: 42, weight: .black))
                .foregroundStyle(.white.opacity(0.85))

            if let url, let image = UIImage(contentsOfFile: url.path) {
                Image(uiImage: image)
                    .resizable()
                    .scaledToFill()
            }
        }
        .clipped()
        .accessibilityLabel("歌曲封面")
    }
}

private struct ArcadeButton: View {
    let title: String
    let systemImage: String
    let action: () -> Void

    @Environment(\.isEnabled) private var isEnabled

    var body: some View {
        Button(action: action) {
            Label(title, systemImage: systemImage)
                .font(.caption.weight(.black))
                .padding(.horizontal, 13)
                .padding(.vertical, 10)
        }
        .buttonStyle(.borderedProminent)
        .tint(OpenDTXPalette.yellow)
        .foregroundStyle(OpenDTXPalette.navy)
        .opacity(isEnabled ? 1 : 0.35)
    }
}

private func difficultyColor(_ difficulty: DTXDifficulty) -> Color {
    switch difficulty {
    case .bsc: OpenDTXPalette.cyan
    case .adv: OpenDTXPalette.yellow
    case .ext: OpenDTXPalette.pink
    case .mstr: OpenDTXPalette.purple
    }
}

private func difficultyLevelText(_ rawLevel: Int?) -> String {
    guard let rawLevel else { return "—" }
    return String(format: "%.1f", Double(rawLevel) / 10.0)
}

struct GameplaySettingsView: View {
    private enum Section: String, CaseIterable, Identifiable {
        case gameplay
        case midi

        var id: String { rawValue }
        var title: String { self == .gameplay ? "游玩" : "MIDI 鼓" }
    }

    @ObservedObject var settings: GameplaySettings
    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var isAdjustingJudgementLine = false
    @State private var section = Section.gameplay

    var body: some View {
        GeometryReader { geometry in
            ZStack {
                settingsBackground

                VStack(spacing: 0) {
                    settingsHeader

                    HStack(alignment: .top, spacing: 24) {
                        settingsIntroduction
                            .frame(width: min(max(geometry.size.width * 0.27, 230), 320))

                        ScrollView {
                            Group {
                                if section == .gameplay {
                                    gameplayOptions
                                } else {
                                    MIDISettingsPanel(
                                        midi: settings.midi,
                                        autoPlayEnabled: $settings.autoPlayEnabled
                                    )
                                }
                            }
                            .frame(maxWidth: 720)
                            .padding(.bottom, 28)
                        }
                        .scrollIndicators(.hidden)
                        .frame(maxWidth: .infinity)
                    }
                    .padding(24)
                    .frame(maxHeight: .infinity)
                }

                FullScreenJudgementLinePreview(
                    position: settings.judgementLinePosition,
                    positionText: judgementLinePositionText,
                    isVisible: isAdjustingJudgementLine
                )
            }
        }
    }

    private var settingsBackground: some View {
        LinearGradient(
            colors: [Color.black, OpenDTXPalette.navy, OpenDTXPalette.deepBlue],
            startPoint: .topLeading,
            endPoint: .bottomTrailing
        )
        .ignoresSafeArea()
    }

    private var settingsHeader: some View {
        HStack(spacing: 12) {
            Image(systemName: "slider.horizontal.3")
                .foregroundStyle(OpenDTXPalette.yellow)
            Text("游玩设置")
                .font(.system(.title2, design: .rounded, weight: .black))
                .foregroundStyle(.white)
            Text("GAME OPTIONS")
                .font(.caption.weight(.black).monospaced())
                .foregroundStyle(OpenDTXPalette.whiteBlue.opacity(0.58))

            Spacer()

            Picker("设置分类", selection: $section) {
                ForEach(Section.allCases) { item in
                    Text(item.title).tag(item)
                }
            }
            .pickerStyle(.segmented)
            .frame(width: 250)

            Button("完成") { dismiss() }
                .font(.subheadline.weight(.black))
                .buttonStyle(.borderedProminent)
                .tint(OpenDTXPalette.yellow)
                .foregroundStyle(OpenDTXPalette.navy)
        }
        .padding(.horizontal, 24)
        .padding(.vertical, 16)
        .background(.black.opacity(0.56))
        .overlay(alignment: .bottom) {
            Rectangle()
                .fill(OpenDTXPalette.cyan.opacity(0.36))
                .frame(height: 1)
        }
    }

    private var settingsIntroduction: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text(section == .gameplay ? "PLAY STYLE" : "MIDI DRUM INPUT")
                .font(.caption.weight(.black).monospaced())
                .tracking(1.5)
                .foregroundStyle(OpenDTXPalette.cyan)
            Text(section == .gameplay ? "进入游玩前，先调整到舒服的位置。" : "击打鼓垫，让每一下落在正确的轨道。")
                .font(.system(.title, design: .rounded, weight: .black))
                .foregroundStyle(.white)
                .fixedSize(horizontal: false, vertical: true)
            Text(section == .gameplay
                 ? "所有设置会立即保存，并在下一次进入谱面时继续使用。"
                 : "用 USB-C 接入鼓机，选择设备，然后点选一个鼓件并击打对应鼓垫。配对会自动保存。")
                .font(.subheadline)
                .foregroundStyle(OpenDTXPalette.whiteBlue.opacity(0.68))
                .fixedSize(horizontal: false, vertical: true)

            Spacer()

            if section == .gameplay {
                VStack(alignment: .leading, spacing: 6) {
                    Text("当前")
                        .font(.caption2.weight(.black).monospaced())
                        .foregroundStyle(OpenDTXPalette.whiteBlue.opacity(0.52))
                    Text("SPEED  x\(settings.scrollSpeed, specifier: "%.1f")")
                    Text("LINE   \(judgementLinePositionText)")
                    Text("VOLUME \(Int(settings.volume * 100))%")
                }
                .font(.caption.weight(.black).monospaced())
                .foregroundStyle(.white)
                .padding(14)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(.black.opacity(0.28), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            } else {
                MIDISettingsStatus(midi: settings.midi)
            }
        }
        .padding(20)
        .frame(maxHeight: .infinity)
        .background(.black.opacity(0.24), in: RoundedRectangle(cornerRadius: 18, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: 18, style: .continuous)
                .stroke(.white.opacity(0.10), lineWidth: 1)
        }
    }

    private func setJudgementLineEditing(_ isEditing: Bool) {
        if reduceMotion {
            isAdjustingJudgementLine = isEditing
        } else {
            withAnimation(.easeOut(duration: isEditing ? 0.12 : 0.18)) {
                isAdjustingJudgementLine = isEditing
            }
        }
    }

    private var judgementLinePositionText: String {
        let percent = Int(abs(settings.judgementLinePosition) * 100)
        if percent == 0 { return "默认" }
        return settings.judgementLinePosition > 0 ? "上移 \(percent)%" : "下移 \(percent)%"
    }

    private var gameplayOptions: some View {
        VStack(spacing: 16) {
            SettingsCard(
                title: "谱面流速",
                description: "只改变音符移动速度，不改变歌曲音高。",
                systemImage: "gauge.with.dots.needle.67percent"
            ) {
                HStack {
                    Text("慢")
                    Spacer()
                    Text("x\(settings.scrollSpeed, specifier: "%.1f")")
                        .font(.title3.weight(.black).monospacedDigit())
                        .foregroundStyle(OpenDTXPalette.yellow)
                    Spacer()
                    Text("快")
                }
                .font(.caption.weight(.bold))
                .foregroundStyle(OpenDTXPalette.whiteBlue.opacity(0.66))

                Slider(value: $settings.scrollSpeed, in: 0.1...3.0, step: 0.1)
                    .tint(OpenDTXPalette.yellow)
            }

            SettingsCard(
                title: "判定线位置",
                description: "拖动时会在整个屏幕上显示实际判定线位置。",
                systemImage: "arrow.up.and.down"
            ) {
                HStack {
                    Text("下")
                    Spacer()
                    Text(judgementLinePositionText)
                        .font(.title3.weight(.black).monospacedDigit())
                        .foregroundStyle(OpenDTXPalette.cyan)
                    Spacer()
                    Text("上")
                }
                .font(.caption.weight(.bold))
                .foregroundStyle(OpenDTXPalette.whiteBlue.opacity(0.66))

                Slider(
                    value: $settings.judgementLinePosition,
                    in: -1...1,
                    step: 0.05,
                    onEditingChanged: setJudgementLineEditing
                )
                .tint(OpenDTXPalette.cyan)
            }

            SettingsCard(
                title: "声音与判定",
                description: "音量同时作用于主音频和谱面鼓音色。",
                systemImage: settings.volume == 0 ? "speaker.slash.fill" : "speaker.wave.2.fill"
            ) {
                HStack {
                    Text("播放音量")
                        .font(.subheadline.weight(.bold))
                        .foregroundStyle(.white)
                    Spacer()
                    Text("\(Int(settings.volume * 100))%")
                        .font(.headline.weight(.black).monospacedDigit())
                        .foregroundStyle(OpenDTXPalette.yellow)
                }

                Slider(value: $settings.volume, in: 0...1, step: 0.01)
                    .tint(OpenDTXPalette.yellow)

                Toggle("自动演奏", isOn: $settings.autoPlayEnabled)
                    .font(.subheadline.weight(.bold))
                    .foregroundStyle(.white)
                    .tint(OpenDTXPalette.cyan)
            }
        }
    }
}

private struct SettingsCard<Content: View>: View {
    let title: String
    let description: String
    let systemImage: String
    let content: Content

    init(
        title: String,
        description: String,
        systemImage: String,
        @ViewBuilder content: () -> Content
    ) {
        self.title = title
        self.description = description
        self.systemImage = systemImage
        self.content = content()
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack(spacing: 12) {
                Image(systemName: systemImage)
                    .font(.headline.weight(.black))
                    .foregroundStyle(OpenDTXPalette.navy)
                    .frame(width: 38, height: 38)
                    .background(OpenDTXPalette.cyan, in: RoundedRectangle(cornerRadius: 10, style: .continuous))

                VStack(alignment: .leading, spacing: 3) {
                    Text(title)
                        .font(.headline.weight(.black))
                        .foregroundStyle(.white)
                    Text(description)
                        .font(.caption)
                        .foregroundStyle(OpenDTXPalette.whiteBlue.opacity(0.62))
                }
            }

            content
        }
        .padding(18)
        .background(.black.opacity(0.34), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .stroke(.white.opacity(0.12), lineWidth: 1)
        }
    }
}

private struct MIDISettingsStatus: View {
    @ObservedObject var midi: MIDIInputManager

    var body: some View {
        Label(
            midi.isConnected ? "MIDI 输入已就绪" : "等待 MIDI 设备",
            systemImage: midi.isConnected ? "cable.connector" : "cable.connector.slash"
        )
        .font(.caption.weight(.black))
        .foregroundStyle(midi.isConnected ? Color.green : OpenDTXPalette.yellow)
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(.black.opacity(0.28), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
    }
}

private struct MIDISettingsPanel: View {
    @ObservedObject var midi: MIDIInputManager
    @Binding var autoPlayEnabled: Bool
    @State private var showClearConfirmation = false

    private let columns = [GridItem(.adaptive(minimum: 280), spacing: 12)]

    var body: some View {
        VStack(spacing: 16) {
            connectionCard
            inputMonitor

            SettingsCard(
                title: "鼓件配对",
                description: "一个鼓件可接收多个音符；同一音符只会触发一个鼓件。",
                systemImage: "dot.radiowaves.left.and.right"
            ) {
                HStack(spacing: 10) {
                    Text(midi.learningChannel == nil ? "选择鼓件后，击打一次对应鼓垫。" : "正在监听下一次击打…")
                        .font(.caption.weight(.bold))
                        .foregroundStyle(midi.learningChannel == nil
                                         ? OpenDTXPalette.whiteBlue.opacity(0.66)
                                         : OpenDTXPalette.yellow)

                    Spacer()

                    Button("恢复 GM 默认") {
                        midi.restoreGeneralMIDIDefaults()
                    }
                    .buttonStyle(.bordered)
                    .tint(OpenDTXPalette.cyan)

                    Button("全部清除", role: .destructive) {
                        showClearConfirmation = true
                    }
                    .buttonStyle(.bordered)
                }

                LazyVGrid(columns: columns, spacing: 12) {
                    ForEach(MIDIDrumLane.all) { lane in
                        MIDILaneMappingCard(
                            lane: lane,
                            notes: midi.notes(for: lane.channel),
                            isLearning: midi.learningChannel == lane.channel,
                            onLearn: { midi.beginLearning(channel: lane.channel) },
                            onRemove: midi.remove(note:)
                        )
                    }
                }
            }
        }
        .confirmationDialog(
            "清除全部 MIDI 配对？",
            isPresented: $showClearConfirmation,
            titleVisibility: .visible
        ) {
            Button("清除全部配对", role: .destructive) {
                midi.clearMappings()
            }
            Button("取消", role: .cancel) {}
        } message: {
            Text("设备仍会保持连接，但击打鼓垫不会触发轨道，直到重新配对。")
        }
    }

    private var connectionCard: some View {
        SettingsCard(
            title: "MIDI 输入设备",
            description: "USB-C 设备插入后会自动出现，也可以手动刷新。",
            systemImage: "cable.connector"
        ) {
            if midi.sources.isEmpty {
                HStack(spacing: 12) {
                    Image(systemName: "externaldrive.badge.questionmark")
                        .font(.title2)
                        .foregroundStyle(OpenDTXPalette.yellow)
                    VStack(alignment: .leading, spacing: 3) {
                        Text("未检测到 MIDI 输入")
                            .font(.subheadline.weight(.black))
                            .foregroundStyle(.white)
                        Text("确认鼓机已开机，并使用支持数据传输的 USB-C 线。")
                            .font(.caption)
                            .foregroundStyle(OpenDTXPalette.whiteBlue.opacity(0.62))
                    }
                    Spacer()
                    refreshButton
                }
                .padding(12)
                .background(.white.opacity(0.06), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            } else {
                HStack(spacing: 12) {
                    Circle()
                        .fill(midi.isConnected ? Color.green : Color.orange)
                        .frame(width: 10, height: 10)
                        .shadow(color: midi.isConnected ? .green : .orange, radius: 6)

                    Picker(
                        "输入设备",
                        selection: Binding(
                            get: { midi.selectedSourceID ?? 0 },
                            set: { midi.selectSource(id: $0) }
                        )
                    ) {
                        ForEach(midi.sources) { source in
                            Text(source.name).tag(source.id)
                        }
                    }
                    .pickerStyle(.menu)
                    .tint(.white)

                    if let detail = midi.selectedSource?.detail, !detail.isEmpty {
                        Text(detail)
                            .font(.caption)
                            .foregroundStyle(OpenDTXPalette.whiteBlue.opacity(0.58))
                            .lineLimit(1)
                    }

                    Spacer()
                    refreshButton
                }
            }

            if let connectionError = midi.connectionError {
                Label(connectionError, systemImage: "exclamationmark.triangle.fill")
                    .font(.caption.weight(.bold))
                    .foregroundStyle(Color.orange)
            }

            Toggle("使用电鼓游玩（关闭自动演奏）", isOn: Binding(
                get: { !autoPlayEnabled },
                set: { autoPlayEnabled = !$0 }
            ))
            .font(.subheadline.weight(.bold))
            .foregroundStyle(.white)
            .tint(OpenDTXPalette.cyan)
        }
    }

    private var refreshButton: some View {
        Button {
            midi.refreshSources()
        } label: {
            Label("刷新", systemImage: "arrow.clockwise")
        }
        .font(.caption.weight(.black))
        .buttonStyle(.bordered)
        .tint(OpenDTXPalette.cyan)
    }

    private var inputMonitor: some View {
        SettingsCard(
            title: "实时输入",
            description: "击打任意鼓垫，确认鼓机正在发送 Note On。",
            systemImage: "waveform.path.ecg"
        ) {
            if let event = midi.lastEvent {
                HStack(spacing: 16) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("NOTE")
                            .font(.caption2.weight(.black).monospaced())
                            .foregroundStyle(OpenDTXPalette.whiteBlue.opacity(0.52))
                        Text("\(event.note)")
                            .font(.system(.largeTitle, design: .rounded, weight: .black).monospacedDigit())
                            .foregroundStyle(OpenDTXPalette.yellow)
                        Text(midiNoteName(event.note))
                            .font(.caption.weight(.black).monospaced())
                            .foregroundStyle(OpenDTXPalette.cyan)
                    }
                    .frame(width: 74, alignment: .leading)

                    VStack(alignment: .leading, spacing: 7) {
                        HStack {
                            Text("力度")
                            Spacer()
                            Text("\(event.velocity) / 127")
                                .monospacedDigit()
                        }
                        .font(.caption.weight(.bold))
                        .foregroundStyle(.white)

                        GeometryReader { proxy in
                            ZStack(alignment: .leading) {
                                Capsule().fill(.white.opacity(0.10))
                                Capsule()
                                    .fill(LinearGradient(
                                        colors: [OpenDTXPalette.cyan, OpenDTXPalette.yellow, OpenDTXPalette.pink],
                                        startPoint: .leading,
                                        endPoint: .trailing
                                    ))
                                    .frame(width: proxy.size.width * CGFloat(event.velocity) / 127)
                            }
                        }
                        .frame(height: 12)

                        Text("MIDI CH \(event.midiChannel + 1)")
                            .font(.caption2.weight(.black).monospaced())
                            .foregroundStyle(OpenDTXPalette.whiteBlue.opacity(0.58))
                    }

                    if let channel = midi.channel(for: event.note),
                       let lane = MIDIDrumLane.all.first(where: { $0.channel == channel }) {
                        Label(lane.name, systemImage: "arrow.right.circle.fill")
                            .font(.caption.weight(.black))
                            .foregroundStyle(OpenDTXPalette.cyan)
                            .padding(.horizontal, 11)
                            .padding(.vertical, 8)
                            .background(OpenDTXPalette.cyan.opacity(0.12), in: Capsule())
                    } else {
                        Text("未配对")
                            .font(.caption.weight(.black))
                            .foregroundStyle(Color.orange)
                    }
                }
                .id(event.id)
                .transition(.opacity.combined(with: .scale(scale: 0.98)))
            } else {
                HStack(spacing: 10) {
                    ForEach(0..<8, id: \.self) { index in
                        Capsule()
                            .fill(index == 0 ? OpenDTXPalette.cyan.opacity(0.7) : .white.opacity(0.10))
                            .frame(maxWidth: .infinity)
                    }
                }
                .frame(height: 12)
                .overlay(alignment: .bottomLeading) {
                    Text("等待第一次击打")
                        .font(.caption.weight(.bold))
                        .foregroundStyle(OpenDTXPalette.whiteBlue.opacity(0.62))
                        .offset(y: 24)
                }
                .padding(.bottom, 22)
            }
        }
    }
}

private struct MIDILaneMappingCard: View {
    let lane: MIDIDrumLane
    let notes: [UInt8]
    let isLearning: Bool
    let onLearn: () -> Void
    let onRemove: (UInt8) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 11) {
            HStack(spacing: 10) {
                Image(systemName: lane.systemImage)
                    .font(.headline.weight(.bold))
                    .foregroundStyle(isLearning ? OpenDTXPalette.navy : OpenDTXPalette.cyan)
                    .frame(width: 34, height: 34)
                    .background(isLearning ? OpenDTXPalette.yellow : OpenDTXPalette.cyan.opacity(0.12),
                                in: RoundedRectangle(cornerRadius: 9, style: .continuous))

                VStack(alignment: .leading, spacing: 2) {
                    Text(lane.name)
                        .font(.subheadline.weight(.black))
                        .foregroundStyle(.white)
                    Text("\(lane.shortName) · DTX \(lane.channel)")
                        .font(.caption2.weight(.black).monospaced())
                        .foregroundStyle(OpenDTXPalette.whiteBlue.opacity(0.52))
                }

                Spacer()

                Button(action: onLearn) {
                    Label(isLearning ? "等待击打" : "配对", systemImage: isLearning ? "wave.3.right" : "plus")
                }
                .font(.caption.weight(.black))
                .buttonStyle(.borderedProminent)
                .tint(isLearning ? OpenDTXPalette.yellow : OpenDTXPalette.blue)
                .foregroundStyle(isLearning ? OpenDTXPalette.navy : .white)
            }

            if notes.isEmpty {
                Text(isLearning ? "现在击打要绑定的鼓垫" : "尚未分配 MIDI 音符")
                    .font(.caption.weight(.bold))
                    .foregroundStyle(isLearning ? OpenDTXPalette.yellow : OpenDTXPalette.whiteBlue.opacity(0.48))
                    .frame(height: 26)
            } else {
                ScrollView(.horizontal) {
                    HStack(spacing: 7) {
                        ForEach(notes, id: \.self) { note in
                            Button {
                                onRemove(note)
                            } label: {
                                HStack(spacing: 5) {
                                    Text("\(note) · \(midiNoteName(note))")
                                    Image(systemName: "xmark")
                                        .font(.caption2.weight(.black))
                                }
                                .font(.caption.weight(.black).monospacedDigit())
                                .padding(.horizontal, 9)
                                .padding(.vertical, 6)
                                .background(.white.opacity(0.09), in: Capsule())
                            }
                            .buttonStyle(.plain)
                            .foregroundStyle(.white)
                            .accessibilityLabel("移除 MIDI 音符 \(note)")
                        }
                    }
                }
                .scrollIndicators(.hidden)
                .frame(height: 26)
            }
        }
        .padding(13)
        .background(isLearning ? OpenDTXPalette.yellow.opacity(0.10) : .white.opacity(0.045),
                    in: RoundedRectangle(cornerRadius: 13, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: 13, style: .continuous)
                .stroke(isLearning ? OpenDTXPalette.yellow : .white.opacity(0.08), lineWidth: isLearning ? 2 : 1)
        }
    }
}

private func midiNoteName(_ note: UInt8) -> String {
    let names = ["C", "C♯", "D", "D♯", "E", "F", "F♯", "G", "G♯", "A", "A♯", "B"]
    let value = Int(note)
    return "\(names[value % 12])\(value / 12 - 1)"
}

private struct FullScreenJudgementLinePreview: View {
    let position: Double
    let positionText: String
    let isVisible: Bool

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        GeometryReader { proxy in
            let lineY = CGFloat(JudgementLineLayout.previewUnitY(for: position)) * proxy.size.height

            ZStack {
                Color.black.opacity(isVisible ? 0.18 : 0)

                Rectangle()
                    .fill(OpenDTXPalette.cyan.opacity(0.20))
                    .frame(height: 14)
                    .blur(radius: 5)
                    .position(x: proxy.size.width / 2, y: lineY)

                Rectangle()
                    .fill(.white)
                    .frame(height: 2)
                    .shadow(color: OpenDTXPalette.cyan, radius: 7)
                    .position(x: proxy.size.width / 2, y: lineY)

                HStack(spacing: 7) {
                    Image(systemName: "arrow.up.and.down")
                    Text("实际判定线")
                    Text(positionText)
                        .foregroundStyle(OpenDTXPalette.yellow)
                }
                .font(.caption.weight(.black).monospaced())
                .foregroundStyle(.white)
                .padding(.horizontal, 12)
                .padding(.vertical, 8)
                .background(.black.opacity(0.84), in: Capsule())
                .overlay {
                    Capsule().stroke(OpenDTXPalette.cyan.opacity(0.72), lineWidth: 1)
                }
                .position(
                    x: proxy.size.width - 118,
                    y: max(24, lineY - 25)
                )
            }
            .animation(reduceMotion ? nil : .linear(duration: 0.05), value: position)
        }
        .opacity(isVisible ? 1 : 0)
        .animation(reduceMotion ? nil : .easeOut(duration: 0.16), value: isVisible)
        .allowsHitTesting(false)
        .accessibilityHidden(!isVisible)
    }
}

private struct MIDIConnectionBadge: View {
    @ObservedObject var midi: MIDIInputManager

    var body: some View {
        if midi.isConnected {
            HStack(spacing: 6) {
                Circle()
                    .fill(Color.green)
                    .frame(width: 7, height: 7)
                Text("MIDI")
                    .font(.caption2.weight(.black).monospaced())
                if let event = midi.lastEvent {
                    Text("N\(event.note)")
                        .font(.caption2.weight(.black).monospacedDigit())
                        .foregroundStyle(OpenDTXPalette.yellow)
                }
            }
            .foregroundStyle(OpenDTXPalette.whiteBlue)
            .padding(.horizontal, 9)
            .padding(.vertical, 5)
            .background(.white.opacity(0.08), in: Capsule())
        }
    }
}

struct SongView: View {
    let song: DTXSong
    let difficulty: DTXDifficulty
    @ObservedObject var audioPlayer: AudioPlayer
    @ObservedObject var settings: GameplaySettings
    @Environment(\.dismiss) private var dismiss
    @StateObject private var samplePlayer = ChartSamplePlayer()
    @State private var showSettings = false
    @State private var judgeSession: DTXJudgeSession?
    @State private var chartAutoPlayer: ChartAutoPlayer?
    @State private var judgeState = DTXJudgeState()
    @State private var lastJudgement: DTXJudgementResult?
    @State private var judgementGeneration = 0
    @State private var nextJudgementEventID = 0
    @State private var judgementVisualEvents: [NoteJudgementVisualEvent] = []
    @State private var fastCount = 0
    @State private var slowCount = 0
    @State private var showResults = false

    private let judgementTimer = Timer.publish(every: 1.0 / 60.0, on: .main, in: .common).autoconnect()

    private var chart: DTXChart? { song.charts[difficulty] }

    var body: some View {
        Group {
            if showResults {
                GameplayResultView(
                    song: song,
                    difficulty: difficulty,
                    chart: chart,
                    state: judgeState,
                    fastCount: fastCount,
                    slowCount: slowCount,
                    onRetry: retryGameplay,
                    onExit: { dismiss() }
                )
            } else {
                GeometryReader { geometry in
                    let sidePanelWidth = min(max(geometry.size.width * 0.22, 210), 280)

                    ZStack {
                        gameplayBackground

                        VStack(spacing: 0) {
                            gameplayHeader

                            HStack(spacing: 0) {
                                ArcadeScorePanel(
                                    state: judgeState,
                                    totalNotes: chart?.notes.count ?? 0,
                                    difficulty: difficulty,
                                    level: chart?.level,
                                    lastJudgement: lastJudgement
                                )
                                .frame(width: sidePanelWidth)

                                Rectangle()
                                    .fill(OpenDTXPalette.cyan.opacity(0.42))
                                    .frame(width: 1)

                                MetalNoteView(
                                    chart: chart,
                                    scrollSpeed: settings.scrollSpeed,
                                    judgementLinePosition: settings.judgementLinePosition,
                                    noteStyle: .placeholder,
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
                                .overlay(alignment: .top) {
                                    if let lastJudgement {
                                        VStack(spacing: 2) {
                                            Text(judgementName(lastJudgement.judgement))
                                                .font(.system(.title2, design: .rounded, weight: .black))
                                            Text(String(format: "%+.0f ms", lastJudgement.offsetMilliseconds))
                                                .font(.caption.weight(.bold).monospacedDigit())
                                        }
                                        .foregroundStyle(judgementColor(lastJudgement.judgement))
                                        .shadow(color: .black, radius: 3)
                                        .padding(.top, 18)
                                    }
                                }
                                .frame(maxWidth: .infinity, maxHeight: .infinity)

                                Rectangle()
                                    .fill(OpenDTXPalette.cyan.opacity(0.42))
                                    .frame(width: 1)

                                ArcadeComboPanel(
                                    combo: judgeState.combo,
                                    song: song,
                                    difficulty: difficulty,
                                    chart: chart
                                )
                                .frame(width: sidePanelWidth)
                            }
                            .frame(maxHeight: .infinity)

                            gameplayFooter
                        }
                    }
                }
            }
        }
        .toolbar(.hidden, for: .navigationBar)
        .fullScreenCover(isPresented: $showSettings) {
            GameplaySettingsView(settings: settings)
        }
        .onAppear {
            syncPlaybackVolume()
            resetJudgeSession()
        }
        .onDisappear {
            audioPlayer.stop()
            samplePlayer.stopAll()
        }
        .onChange(of: settings.autoPlayEnabled) { _, _ in resetJudgeSession() }
        .onChange(of: settings.volume) { _, _ in syncPlaybackVolume() }
        .onChange(of: audioPlayer.isPlaying) { _, isPlaying in
            if isPlaying, audioPlayer.currentTime <= 0.001 {
                resetJudgeSession()
            } else if !isPlaying {
                samplePlayer.stopAll()
            }
        }
        .onChange(of: audioPlayer.playbackCompletionGeneration) { _, _ in
            finishGameplay()
        }
        .task(id: chart?.sourceURL) {
            await samplePlayer.load(chart: chart)
        }
        .onReceive(settings.midi.noteOnPublisher) { event in
            recordMIDIHit(event)
        }
        .onReceive(judgementTimer) { _ in advanceJudge() }
    }

    private var gameplayBackground: some View {
        LinearGradient(
            colors: [Color.black, OpenDTXPalette.navy, Color.black],
            startPoint: .topLeading,
            endPoint: .bottomTrailing
        )
        .ignoresSafeArea()
    }

    private var gameplayHeader: some View {
        HStack(spacing: 14) {
            Button {
                dismiss()
            } label: {
                Image(systemName: "chevron.left")
                    .font(.headline.weight(.black))
                    .frame(width: 34, height: 34)
            }
            .buttonStyle(.bordered)
            .tint(OpenDTXPalette.cyan)
            .accessibilityLabel("返回选曲")

            VStack(alignment: .leading, spacing: 3) {
                Text(song.title)
                    .font(.headline.weight(.black))
                    .foregroundStyle(.white)
                    .lineLimit(1)
                Text(song.artist.isEmpty ? "未知艺术家" : song.artist)
                    .font(.caption)
                    .foregroundStyle(OpenDTXPalette.whiteBlue.opacity(0.68))
                    .lineLimit(1)
            }

            Spacer(minLength: 10)

            Text(difficulty.displayName)
                .font(.caption.weight(.black).monospaced())
                .foregroundStyle(difficultyColor(difficulty))
                .padding(.horizontal, 12)
                .padding(.vertical, 8)
                .background(.black.opacity(0.28), in: Capsule())

            Button {
                showSettings = true
            } label: {
                Image(systemName: "slider.horizontal.3")
                    .font(.headline)
                    .frame(width: 36, height: 36)
            }
            .buttonStyle(.bordered)
            .tint(OpenDTXPalette.cyan)
            .accessibilityLabel("游玩设置")

            Button {
                if audioPlayer.currentTime == 0, let url = chart?.mainAudioURL {
                    Task {
                        await audioPlayer.load(url: url)
                        audioPlayer.setVolume(Float(settings.volume))
                        audioPlayer.toggle()
                    }
                } else {
                    audioPlayer.toggle()
                }
            } label: {
                Label(
                    audioPlayer.isLoading || samplePlayer.isLoading
                        ? "加载中…"
                        : (audioPlayer.isPlaying ? "暂停" : "播放"),
                    systemImage: audioPlayer.isPlaying ? "pause.fill" : "play.fill"
                )
            }
            .buttonStyle(.borderedProminent)
            .tint(OpenDTXPalette.yellow)
            .foregroundStyle(OpenDTXPalette.navy)
            .disabled(audioPlayer.isLoading || samplePlayer.isLoading)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 9)
        .background(.black.opacity(0.72))
        .overlay(alignment: .bottom) {
            Rectangle()
                .fill(OpenDTXPalette.cyan.opacity(0.42))
                .frame(height: 1)
        }
    }

    private var gameplayFooter: some View {
        HStack(spacing: 14) {
            Label("SPEED", systemImage: "gauge.with.dots.needle.67percent")
                .font(.caption2.weight(.black).monospaced())
                .foregroundStyle(OpenDTXPalette.cyan)
            Text("x\(settings.scrollSpeed, specifier: "%.1f")")
                .font(.headline.weight(.black).monospacedDigit())
                .foregroundStyle(.white)

            Rectangle()
                .fill(.white.opacity(0.20))
                .frame(width: 1, height: 22)

            Label("判定线", systemImage: "arrow.up.and.down")
                .font(.caption.weight(.bold))
                .foregroundStyle(OpenDTXPalette.whiteBlue.opacity(0.74))
            Text(judgementLinePositionText)
                .font(.caption.weight(.black).monospacedDigit())
                .foregroundStyle(.white)

            Spacer()

            MIDIConnectionBadge(midi: settings.midi)

            Circle()
                .fill(audioPlayer.isPlaying ? Color.green : OpenDTXPalette.yellow)
                .frame(width: 7, height: 7)
            Text(audioPlayer.isLoading ? "LOADING" : (audioPlayer.isPlaying ? "PLAYING" : "READY"))
                .font(.caption2.weight(.black).monospaced())
                .foregroundStyle(OpenDTXPalette.whiteBlue)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 9)
        .background(.black.opacity(0.78))
        .overlay(alignment: .top) {
            Rectangle()
                .fill(OpenDTXPalette.cyan.opacity(0.42))
                .frame(height: 1)
        }
    }

    private var judgementLinePositionText: String {
        let percent = Int(abs(settings.judgementLinePosition) * 100)
        guard percent > 0 else { return "默认" }
        return settings.judgementLinePosition > 0 ? "上 \(percent)%" : "下 \(percent)%"
    }

    private func syncPlaybackVolume() {
        audioPlayer.setVolume(Float(settings.volume))
        samplePlayer.setVolume(Float(settings.volume))
    }

    private func resetJudgeSession() {
        judgementGeneration += 1
        nextJudgementEventID = 0
        judgementVisualEvents.removeAll(keepingCapacity: true)
        fastCount = 0
        slowCount = 0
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
        guard !settings.autoPlayEnabled,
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

    private func recordMIDIHit(_ event: MIDIInputEvent) {
        guard !showSettings,
              let channel = settings.midi.channel(for: event.note),
              let lane = DTXChart.drumChannels.firstIndex(of: channel) else { return }
        recordHit(lane)
    }

    private func advanceJudge() {
        guard !showResults else { return }
        if settings.autoPlayEnabled {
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

        if judgementVisualEvents.count > 256 {
            judgementVisualEvents.removeFirst(judgementVisualEvents.count - 256)
        }
    }

    private func handleJudgementResults(
        _ results: [DTXJudgementResult],
        occurredAt: TimeInterval,
        playSamples: Bool = true
    ) {
        appendVisualEvents(results, occurredAt: occurredAt)
        for result in results {
            switch result.judgement {
            case .perfect, .great, .good, .poor:
                if result.offsetMilliseconds < 0 {
                    fastCount += 1
                } else if result.offsetMilliseconds > 0 {
                    slowCount += 1
                }
                if playSamples {
                    samplePlayer.play(note: result.note)
                }
            case .miss, .bad:
                break
            }
        }
    }

    private func finishGameplay() {
        guard !showResults else { return }
        let finalTime = max(
            audioPlayer.currentTime,
            chart.map { $0.seconds(at: $0.durationInBeats) } ?? 0
        ) + 1

        if settings.autoPlayEnabled, var autoPlayer = chartAutoPlayer {
            let results = autoPlayer.advance(to: finalTime)
            handleJudgementResults(results, occurredAt: finalTime, playSamples: false)
            chartAutoPlayer = autoPlayer
            judgeState = autoPlayer.state
            lastJudgement = results.last ?? lastJudgement
        } else if var session = judgeSession {
            let results = session.advance(to: finalTime)
            handleJudgementResults(results, occurredAt: finalTime, playSamples: false)
            judgeSession = session
            judgeState = session.state
            lastJudgement = results.last ?? lastJudgement
        }

        samplePlayer.stopAll()
        showResults = true
    }

    private func retryGameplay() {
        audioPlayer.stop()
        samplePlayer.stopAll()
        showResults = false
        resetJudgeSession()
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

    private func judgementColor(_ judgement: DTXJudgement) -> Color {
        switch judgement {
        case .perfect: OpenDTXPalette.cyan
        case .great: Color.green
        case .good: OpenDTXPalette.yellow
        case .poor: Color.orange
        case .miss, .bad: OpenDTXPalette.pink
        }
    }
}

private struct GameplayResultView: View {
    let song: DTXSong
    let difficulty: DTXDifficulty
    let chart: DTXChart?
    let state: DTXJudgeState
    let fastCount: Int
    let slowCount: Int
    let onRetry: () -> Void
    let onExit: () -> Void

    var body: some View {
        GeometryReader { geometry in
            let sideWidth = min(max(geometry.size.width * 0.24, 230), 300)
            let availableCoverWidth = max(190, geometry.size.width - sideWidth * 2 - 104)
            let coverSize = min(geometry.size.height * 0.50, availableCoverWidth)

            ZStack {
                LinearGradient(
                    colors: [Color.black, OpenDTXPalette.navy, OpenDTXPalette.deepBlue],
                    startPoint: .topLeading,
                    endPoint: .bottomTrailing
                )
                .ignoresSafeArea()

                Circle()
                    .fill(OpenDTXPalette.cyan.opacity(0.10))
                    .frame(width: geometry.size.width * 0.64)
                    .blur(radius: 40)
                    .offset(y: -geometry.size.height * 0.18)

                VStack(spacing: 0) {
                    resultHeader

                    HStack(alignment: .center, spacing: 24) {
                        resultScorePanel
                            .frame(width: sideWidth)

                        VStack(spacing: 14) {
                            SongArtworkView(url: chart?.previewImageURL)
                                .frame(width: coverSize, height: coverSize)
                                .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
                                .overlay {
                                    RoundedRectangle(cornerRadius: 20, style: .continuous)
                                        .stroke(OpenDTXPalette.yellow.opacity(0.72), lineWidth: 2)
                                }
                                .shadow(color: OpenDTXPalette.cyan.opacity(0.22), radius: 18)

                            VStack(spacing: 4) {
                                Text(song.title)
                                    .font(.system(.title2, design: .rounded, weight: .black))
                                    .foregroundStyle(.white)
                                    .lineLimit(2)
                                    .multilineTextAlignment(.center)
                                Text(song.artist.isEmpty ? "未知艺术家" : song.artist)
                                    .font(.subheadline.weight(.medium))
                                    .foregroundStyle(OpenDTXPalette.whiteBlue.opacity(0.70))
                                    .lineLimit(1)
                            }
                        }
                        .frame(maxWidth: .infinity)

                        VStack(spacing: 16) {
                            resultCompletionPanel
                            resultJudgementPanel
                        }
                        .frame(width: sideWidth)
                    }
                    .padding(24)
                    .frame(maxHeight: .infinity)
                }
            }
        }
    }

    private var resultHeader: some View {
        HStack {
            HStack(spacing: 10) {
                Image(systemName: "flag.checkered")
                    .foregroundStyle(OpenDTXPalette.yellow)
                Text("PLAY RESULT")
                    .font(.system(.title3, design: .rounded, weight: .black))
                    .tracking(1.2)
                    .foregroundStyle(.white)
            }

            Spacer()

            Text("演奏结束")
                .font(.caption.weight(.black).monospaced())
                .foregroundStyle(OpenDTXPalette.whiteBlue.opacity(0.62))
        }
        .padding(.horizontal, 24)
        .padding(.vertical, 16)
        .background(.black.opacity(0.58))
        .overlay(alignment: .bottom) {
            Rectangle()
                .fill(OpenDTXPalette.cyan.opacity(0.40))
                .frame(height: 1)
        }
    }

    private var resultScorePanel: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("FINAL SCORE")
                .font(.caption.weight(.black).monospaced())
                .tracking(1.3)
                .foregroundStyle(OpenDTXPalette.cyan)

            Text(String(format: "%07d", score))
                .font(.system(size: 42, weight: .black, design: .rounded))
                .monospacedDigit()
                .minimumScaleFactor(0.62)
                .lineLimit(1)
                .foregroundStyle(.white)

            Rectangle()
                .fill(.white.opacity(0.16))
                .frame(height: 1)

            ResultMetric(title: "MAX COMBO", value: "\(state.maxCombo)")
            ResultMetric(title: "TOTAL NOTES", value: "\(totalNotes)")

            Spacer()

            Button(action: onRetry) {
                Label("再次游玩", systemImage: "arrow.clockwise")
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(.borderedProminent)
            .tint(OpenDTXPalette.yellow)
            .foregroundStyle(OpenDTXPalette.navy)

            Button(action: onExit) {
                Label("返回选曲", systemImage: "music.note.list")
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(.bordered)
            .tint(OpenDTXPalette.cyan)
        }
        .padding(18)
        .frame(maxHeight: .infinity)
        .background(.black.opacity(0.36), in: RoundedRectangle(cornerRadius: 18, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: 18, style: .continuous)
                .stroke(.white.opacity(0.12), lineWidth: 1)
        }
    }

    private var resultCompletionPanel: some View {
        ResultPanel(title: "难度与完成率") {
            HStack(alignment: .firstTextBaseline) {
                VStack(alignment: .leading, spacing: 4) {
                    Text(difficulty.displayName)
                        .font(.caption.weight(.black).monospaced())
                        .foregroundStyle(difficultyColor(difficulty))
                    Text(difficultyLevelText(chart?.level))
                        .font(.system(.title, design: .rounded, weight: .black))
                        .foregroundStyle(.white)
                        .monospacedDigit()
                }

                Spacer()

                VStack(alignment: .trailing, spacing: 2) {
                    Text("完成率")
                        .font(.caption2.weight(.black))
                        .foregroundStyle(OpenDTXPalette.whiteBlue.opacity(0.60))
                    Text(completionText)
                        .font(.system(.title2, design: .rounded, weight: .black))
                        .foregroundStyle(OpenDTXPalette.yellow)
                        .monospacedDigit()
                }
            }
        }
    }

    private var resultJudgementPanel: some View {
        ResultPanel(title: "判定情况") {
            VStack(spacing: 8) {
                ArcadeJudgeRow(title: "PERFECT", value: state.perfectCount, color: OpenDTXPalette.cyan)
                ArcadeJudgeRow(title: "GREAT", value: state.greatCount, color: .green)
                ArcadeJudgeRow(title: "GOOD", value: state.goodCount, color: OpenDTXPalette.yellow)
                ArcadeJudgeRow(title: "POOR", value: state.poorCount, color: .orange)
                ArcadeJudgeRow(title: "MISS", value: state.missCount, color: OpenDTXPalette.pink)

                Rectangle()
                    .fill(.white.opacity(0.16))
                    .frame(height: 1)

                HStack(spacing: 10) {
                    ResultTimingMetric(title: "FAST", value: fastCount, color: OpenDTXPalette.cyan)
                    ResultTimingMetric(title: "SLOW", value: slowCount, color: OpenDTXPalette.pink)
                }
            }
        }
    }

    private var totalNotes: Int { chart?.notes.count ?? 0 }

    private var weightedResult: Double {
        Double(state.perfectCount)
            + Double(state.greatCount) * 0.8
            + Double(state.goodCount) * 0.5
            + Double(state.poorCount) * 0.2
    }

    private var score: Int {
        guard totalNotes > 0 else { return 0 }
        return Int(min(weightedResult / Double(totalNotes), 1) * 1_000_000)
    }

    private var completionText: String {
        guard totalNotes > 0 else { return "0.00%" }
        return String(format: "%.2f%%", min(weightedResult / Double(totalNotes), 1) * 100)
    }
}

private struct ResultPanel<Content: View>: View {
    let title: String
    let content: Content

    init(title: String, @ViewBuilder content: () -> Content) {
        self.title = title
        self.content = content()
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(title)
                .font(.caption.weight(.black).monospaced())
                .foregroundStyle(OpenDTXPalette.whiteBlue.opacity(0.62))
            content
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(.black.opacity(0.40), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .stroke(.white.opacity(0.12), lineWidth: 1)
        }
    }
}

private struct ResultMetric: View {
    let title: String
    let value: String

    var body: some View {
        HStack {
            Text(title)
                .foregroundStyle(OpenDTXPalette.whiteBlue.opacity(0.58))
            Spacer()
            Text(value)
                .foregroundStyle(.white)
                .monospacedDigit()
        }
        .font(.caption.weight(.black).monospaced())
    }
}

private struct ResultTimingMetric: View {
    let title: String
    let value: Int
    let color: Color

    var body: some View {
        VStack(spacing: 3) {
            Text(title)
                .font(.caption2.weight(.black).monospaced())
                .foregroundStyle(color)
            Text("\(value)")
                .font(.title3.weight(.black).monospacedDigit())
                .foregroundStyle(.white)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 8)
        .background(color.opacity(0.12), in: RoundedRectangle(cornerRadius: 9, style: .continuous))
    }
}

private struct ArcadeScorePanel: View {
    let state: DTXJudgeState
    let totalNotes: Int
    let difficulty: DTXDifficulty
    let level: Int?
    let lastJudgement: DTXJudgementResult?

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("SCORE")
                .font(.caption.weight(.black).monospaced())
                .tracking(1.4)
                .foregroundStyle(OpenDTXPalette.whiteBlue.opacity(0.68))

            Text(String(format: "%07d", score))
                .font(.system(size: 42, weight: .black, design: .rounded))
                .monospacedDigit()
                .foregroundStyle(.white)
                .minimumScaleFactor(0.64)
                .lineLimit(1)

            Rectangle()
                .fill(OpenDTXPalette.cyan.opacity(0.44))
                .frame(height: 1)

            Text("JUDGE")
                .font(.caption2.weight(.black).monospaced())
                .foregroundStyle(OpenDTXPalette.cyan)

            ArcadeJudgeRow(title: "PERFECT", value: state.perfectCount, color: OpenDTXPalette.cyan)
            ArcadeJudgeRow(title: "GREAT", value: state.greatCount, color: .green)
            ArcadeJudgeRow(title: "GOOD", value: state.goodCount, color: OpenDTXPalette.yellow)
            ArcadeJudgeRow(title: "POOR", value: state.poorCount, color: .orange)
            ArcadeJudgeRow(title: "MISS", value: state.missCount, color: OpenDTXPalette.pink)

            HStack {
                Text("MAX COMBO")
                Spacer()
                Text("\(state.maxCombo)")
                    .monospacedDigit()
            }
            .font(.caption.weight(.black).monospaced())
            .foregroundStyle(.white)
            .padding(.top, 2)

            Spacer(minLength: 8)

            if let lastJudgement {
                VStack(alignment: .leading, spacing: 3) {
                    Text(lastJudgementName(lastJudgement.judgement))
                        .font(.headline.weight(.black).monospaced())
                    Text(String(format: "%+.0f ms", lastJudgement.offsetMilliseconds))
                        .font(.caption.monospacedDigit())
                }
                .foregroundStyle(lastJudgementColor(lastJudgement.judgement))
            }

            HStack(alignment: .bottom) {
                VStack(alignment: .leading, spacing: 3) {
                    Text(difficulty.displayName)
                        .font(.caption2.weight(.black).monospaced())
                        .foregroundStyle(difficultyColor(difficulty))
                    Text(difficultyLevelText(level))
                        .font(.system(.title2, design: .rounded, weight: .black))
                        .monospacedDigit()
                        .foregroundStyle(.white)
                }

                Spacer()

                Text(accuracyText)
                    .font(.title3.weight(.black).monospacedDigit())
                    .foregroundStyle(OpenDTXPalette.whiteBlue)
            }
            .padding(.top, 8)
            .overlay(alignment: .top) {
                Rectangle()
                    .fill(.white.opacity(0.16))
                    .frame(height: 1)
            }
        }
        .padding(16)
        .background(
            LinearGradient(
                colors: [.black.opacity(0.86), OpenDTXPalette.deepBlue.opacity(0.72)],
                startPoint: .top,
                endPoint: .bottom
            )
        )
    }

    private var weightedResult: Double {
        Double(state.perfectCount)
            + Double(state.greatCount) * 0.8
            + Double(state.goodCount) * 0.5
            + Double(state.poorCount) * 0.2
    }

    private var score: Int {
        guard totalNotes > 0 else { return 0 }
        return Int(min(weightedResult / Double(totalNotes), 1) * 1_000_000)
    }

    private var accuracyText: String {
        guard totalNotes > 0 else { return "0.00%" }
        return String(format: "%.2f%%", min(weightedResult / Double(totalNotes), 1) * 100)
    }

    private func lastJudgementName(_ judgement: DTXJudgement) -> String {
        switch judgement {
        case .perfect: "PERFECT"
        case .great: "GREAT"
        case .good: "GOOD"
        case .poor: "POOR"
        case .miss: "MISS"
        case .bad: "BAD"
        }
    }

    private func lastJudgementColor(_ judgement: DTXJudgement) -> Color {
        switch judgement {
        case .perfect: OpenDTXPalette.cyan
        case .great: .green
        case .good: OpenDTXPalette.yellow
        case .poor: .orange
        case .miss, .bad: OpenDTXPalette.pink
        }
    }
}

private struct ArcadeJudgeRow: View {
    let title: String
    let value: Int
    let color: Color

    var body: some View {
        HStack(spacing: 8) {
            RoundedRectangle(cornerRadius: 2)
                .fill(color)
                .frame(width: 5, height: 15)
            Text(title)
                .foregroundStyle(.white.opacity(0.72))
            Spacer()
            Text("\(value)")
                .foregroundStyle(.white)
                .monospacedDigit()
        }
        .font(.caption.weight(.bold).monospaced())
    }
}

private struct ArcadeComboPanel: View {
    let combo: Int
    let song: DTXSong
    let difficulty: DTXDifficulty
    let chart: DTXChart?

    var body: some View {
        VStack(spacing: 10) {
            Text("\(combo)")
                .font(.system(size: 72, weight: .black, design: .rounded))
                .monospacedDigit()
                .minimumScaleFactor(0.5)
                .lineLimit(1)
                .foregroundStyle(
                    LinearGradient(
                        colors: [OpenDTXPalette.cyan, .white, OpenDTXPalette.purple],
                        startPoint: .top,
                        endPoint: .bottom
                    )
                )
                .shadow(color: OpenDTXPalette.cyan.opacity(0.45), radius: 8)

            Text("COMBO")
                .font(.system(.title3, design: .rounded, weight: .black))
                .tracking(2)
                .foregroundStyle(.white)

            Rectangle()
                .fill(OpenDTXPalette.cyan.opacity(0.44))
                .frame(height: 1)

            SongArtworkView(url: chart?.previewImageURL)
                .aspectRatio(1, contentMode: .fit)
                .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                .overlay {
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .stroke(.white.opacity(0.24), lineWidth: 1)
                }

            VStack(spacing: 4) {
                Text(song.title)
                    .font(.headline.weight(.black))
                    .foregroundStyle(.white)
                    .lineLimit(2)
                    .multilineTextAlignment(.center)
                Text(song.artist.isEmpty ? "未知艺术家" : song.artist)
                    .font(.caption)
                    .foregroundStyle(OpenDTXPalette.whiteBlue.opacity(0.66))
                    .lineLimit(1)
            }

            Spacer(minLength: 6)

            HStack {
                Text(difficulty.displayName)
                    .foregroundStyle(difficultyColor(difficulty))
                Spacer()
                Text("BPM \(chart?.initialBPM ?? 0, specifier: "%.0f")")
                    .foregroundStyle(OpenDTXPalette.whiteBlue)
            }
            .font(.caption2.weight(.black).monospaced())
        }
        .padding(16)
        .background(
            LinearGradient(
                colors: [OpenDTXPalette.deepBlue.opacity(0.72), .black.opacity(0.86)],
                startPoint: .top,
                endPoint: .bottom
            )
        )
    }
}
