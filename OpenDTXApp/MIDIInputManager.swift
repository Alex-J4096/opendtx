import Combine
import CoreMIDI
import Foundation

struct MIDISourceDescriptor: Identifiable, Hashable, Sendable {
    let id: MIDIUniqueID
    let endpoint: MIDIEndpointRef
    let name: String
    let manufacturer: String
    let model: String

    var detail: String {
        [manufacturer, model]
            .filter { !$0.isEmpty && $0 != name }
            .joined(separator: " · ")
    }
}

struct MIDIInputEvent: Equatable, Sendable {
    let id: Int
    let note: UInt8
    let velocity: UInt8
    let midiChannel: UInt8
}

struct MIDIDrumLane: Identifiable, Hashable, Sendable {
    let channel: String
    let name: String
    let shortName: String
    let systemImage: String

    var id: String { channel }

    static let all: [MIDIDrumLane] = [
        MIDIDrumLane(channel: "11", name: "闭合踩镲", shortName: "HH", systemImage: "circle.dotted"),
        MIDIDrumLane(channel: "12", name: "军鼓", shortName: "SN", systemImage: "circle.grid.cross"),
        MIDIDrumLane(channel: "13", name: "底鼓", shortName: "BD", systemImage: "circle.inset.filled"),
        MIDIDrumLane(channel: "14", name: "高音嗵鼓", shortName: "HT", systemImage: "circle.hexagongrid"),
        MIDIDrumLane(channel: "15", name: "低音嗵鼓", shortName: "LT", systemImage: "circle.hexagongrid.fill"),
        MIDIDrumLane(channel: "16", name: "右吊镲", shortName: "CY", systemImage: "circle.circle"),
        MIDIDrumLane(channel: "17", name: "落地嗵鼓", shortName: "FT", systemImage: "circle.grid.2x2"),
        MIDIDrumLane(channel: "18", name: "开放踩镲", shortName: "HO", systemImage: "circle.dashed"),
        MIDIDrumLane(channel: "19", name: "叮叮镲", shortName: "RD", systemImage: "smallcircle.filled.circle"),
        MIDIDrumLane(channel: "1A", name: "左吊镲", shortName: "LC", systemImage: "circle.circle.fill"),
        MIDIDrumLane(channel: "1B", name: "踩镲踏板", shortName: "LP", systemImage: "pedal.brake"),
        MIDIDrumLane(channel: "1C", name: "左底鼓", shortName: "LB", systemImage: "circle.lefthalf.filled"),
    ]
}

/// CoreMIDI invokes its blocks on private real-time threads. Keeping the block's
/// capture nonisolated prevents Swift 6 from attaching the main-actor executor
/// check to the block itself; UI state is handed back to MainActor explicitly.
private final class MIDIInputCallbackBridge: @unchecked Sendable {
    weak var manager: MIDIInputManager?
}

@MainActor
final class MIDIInputManager: ObservableObject {
    @Published private(set) var sources: [MIDISourceDescriptor] = []
    @Published private(set) var selectedSourceID: MIDIUniqueID?
    @Published private(set) var lastEvent: MIDIInputEvent?
    @Published private(set) var mappings: [UInt8: String]
    @Published private(set) var connectionError: String?
    @Published var learningChannel: String?

    let noteOnPublisher = PassthroughSubject<MIDIInputEvent, Never>()

    private var client = MIDIClientRef()
    private var inputPort = MIDIPortRef()
    private var connectedEndpoint = MIDIEndpointRef()
    private var nextEventID = 0
    private var didStart = false
    private let callbackBridge = MIDIInputCallbackBridge()

    private let defaults: UserDefaults
    private static let selectedSourceKey = "midi.selectedSourceUniqueID"
    private static let mappingsKey = "midi.drumMappings.v1"

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        mappings = Self.loadMappings(from: defaults)
        callbackBridge.manager = self
        start()
    }

    deinit {
        if connectedEndpoint != 0, inputPort != 0 {
            MIDIPortDisconnectSource(inputPort, connectedEndpoint)
        }
        if inputPort != 0 {
            MIDIPortDispose(inputPort)
        }
        if client != 0 {
            MIDIClientDispose(client)
        }
    }

    var selectedSource: MIDISourceDescriptor? {
        guard let selectedSourceID else { return nil }
        return sources.first { $0.id == selectedSourceID }
    }

    var isConnected: Bool {
        connectedEndpoint != 0 && connectionError == nil
    }

    func start() {
        guard !didStart else { return }
        didStart = true

        let clientStatus = MIDIClientCreateWithBlock(
            "OpenDTX MIDI Client" as CFString,
            &client,
            Self.notificationBlock(bridge: callbackBridge)
        )
        guard clientStatus == noErr else {
            connectionError = "无法启动 MIDI 服务（错误 \(clientStatus)）。"
            return
        }

        let portStatus = MIDIInputPortCreateWithProtocol(
            client,
            "OpenDTX Drum Input" as CFString,
            ._1_0,
            &inputPort,
            Self.receiveBlock(bridge: callbackBridge)
        )
        guard portStatus == noErr else {
            connectionError = "无法创建 MIDI 输入接口（错误 \(portStatus)）。"
            return
        }

        refreshSources()
    }

    func refreshSources() {
        let availableSources = (0..<MIDIGetNumberOfSources()).compactMap { index -> MIDISourceDescriptor? in
            let endpoint = MIDIGetSource(index)
            guard endpoint != 0 else { return nil }

            var uniqueID = MIDIUniqueID()
            if MIDIObjectGetIntegerProperty(endpoint, kMIDIPropertyUniqueID, &uniqueID) != noErr || uniqueID == 0 {
                uniqueID = MIDIUniqueID(bitPattern: endpoint)
            }

            return MIDISourceDescriptor(
                id: uniqueID,
                endpoint: endpoint,
                name: Self.stringProperty(kMIDIPropertyDisplayName, of: endpoint)
                    ?? Self.stringProperty(kMIDIPropertyName, of: endpoint)
                    ?? "MIDI 输入 \(index + 1)",
                manufacturer: Self.stringProperty(kMIDIPropertyManufacturer, of: endpoint) ?? "",
                model: Self.stringProperty(kMIDIPropertyModel, of: endpoint) ?? ""
            )
        }
        .sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }

        sources = availableSources

        let savedID = MIDIUniqueID(defaults.integer(forKey: Self.selectedSourceKey))
        let preferredID = selectedSourceID ?? (savedID == 0 ? nil : savedID)
        let nextSource = availableSources.first { $0.id == preferredID } ?? availableSources.first
        connect(to: nextSource)
    }

    func selectSource(id: MIDIUniqueID) {
        guard let source = sources.first(where: { $0.id == id }) else { return }
        connect(to: source)
    }

    func beginLearning(channel: String) {
        guard MIDIDrumLane.all.contains(where: { $0.channel == channel }) else { return }
        learningChannel = learningChannel == channel ? nil : channel
    }

    func cancelLearning() {
        learningChannel = nil
    }

    func channel(for note: UInt8) -> String? {
        mappings[note]
    }

    func notes(for channel: String) -> [UInt8] {
        mappings
            .compactMap { $0.value == channel ? $0.key : nil }
            .sorted()
    }

    func assign(note: UInt8, to channel: String) {
        guard MIDIDrumLane.all.contains(where: { $0.channel == channel }) else { return }
        mappings[note] = channel
        persistMappings()
    }

    func remove(note: UInt8) {
        mappings.removeValue(forKey: note)
        persistMappings()
    }

    func clearMappings() {
        mappings = [:]
        learningChannel = nil
        persistMappings()
    }

    func restoreGeneralMIDIDefaults() {
        mappings = Self.generalMIDIDefaultMappings
        learningChannel = nil
        persistMappings()
    }

    private func connect(to source: MIDISourceDescriptor?) {
        let nextEndpoint = source?.endpoint ?? 0
        if connectedEndpoint == nextEndpoint {
            selectedSourceID = source?.id
            return
        }

        if connectedEndpoint != 0, inputPort != 0 {
            MIDIPortDisconnectSource(inputPort, connectedEndpoint)
            connectedEndpoint = 0
        }

        selectedSourceID = source?.id
        learningChannel = nil
        connectionError = nil

        guard let source, inputPort != 0 else { return }
        let status = MIDIPortConnectSource(inputPort, source.endpoint, nil)
        guard status == noErr else {
            connectionError = "无法连接“\(source.name)”（错误 \(status)）。"
            return
        }

        connectedEndpoint = source.endpoint
        defaults.set(Int(source.id), forKey: Self.selectedSourceKey)
    }

    private func receive(_ messages: [RawNoteOnMessage]) {
        for message in messages {
            if let learningChannel {
                assign(note: message.note, to: learningChannel)
                self.learningChannel = nil
            }

            let event = MIDIInputEvent(
                id: nextEventID,
                note: message.note,
                velocity: message.velocity,
                midiChannel: message.channel
            )
            nextEventID += 1
            lastEvent = event
            noteOnPublisher.send(event)
        }
    }

    private func persistMappings() {
        let stored = Dictionary(uniqueKeysWithValues: mappings.map { (String($0.key), $0.value) })
        defaults.set(stored, forKey: Self.mappingsKey)
    }

    private static func loadMappings(from defaults: UserDefaults) -> [UInt8: String] {
        guard let stored = defaults.dictionary(forKey: mappingsKey) as? [String: String] else {
            return generalMIDIDefaultMappings
        }
        return Dictionary(uniqueKeysWithValues: stored.compactMap { key, value in
            guard let note = UInt8(key), MIDIDrumLane.all.contains(where: { $0.channel == value }) else {
                return nil
            }
            return (note, value)
        })
    }

    private static let generalMIDIDefaultMappings: [UInt8: String] = [
        22: "18", 26: "18", 42: "11", 44: "1B", 46: "18",
        36: "13", 35: "1C", 38: "12", 40: "12",
        48: "14", 50: "14", 45: "15", 47: "15", 41: "17", 43: "17",
        49: "16", 52: "16", 55: "1A", 57: "1A", 51: "19", 53: "19", 59: "19",
    ]

    private static func stringProperty(_ property: CFString, of object: MIDIObjectRef) -> String? {
        var value: Unmanaged<CFString>?
        guard MIDIObjectGetStringProperty(object, property, &value) == noErr,
              let retained = value?.takeRetainedValue() else { return nil }
        let result = retained as String
        return result.isEmpty ? nil : result
    }

    private struct RawNoteOnMessage: Sendable {
        let note: UInt8
        let velocity: UInt8
        let channel: UInt8
    }

    nonisolated private static func notificationBlock(
        bridge: MIDIInputCallbackBridge
    ) -> MIDINotifyBlock {
        { _ in
            Task { @MainActor [bridge] in
                bridge.manager?.refreshSources()
            }
        }
    }

    nonisolated private static func receiveBlock(
        bridge: MIDIInputCallbackBridge
    ) -> MIDIReceiveBlock {
        { eventList, _ in
            let messages = noteOnMessages(in: eventList)
            guard !messages.isEmpty else { return }
            Task { @MainActor [bridge, messages] in
                bridge.manager?.receive(messages)
            }
        }
    }

    nonisolated private static func noteOnMessages(
        in eventList: UnsafePointer<MIDIEventList>
    ) -> [RawNoteOnMessage] {
        var messages: [RawNoteOnMessage] = []
        withUnsafeMutablePointer(to: &messages) { messagesPointer in
            MIDIEventListForEachEvent(
                eventList,
                { context, _, message in
                    guard message.type == .channelVoice1,
                          message.channelVoice1.status == .noteOn else { return }

                    let note = message.channelVoice1.note.number
                    let velocity = message.channelVoice1.note.velocity
                    guard velocity > 0, let context else { return }

                    context
                        .assumingMemoryBound(to: [RawNoteOnMessage].self)
                        .pointee
                        .append(RawNoteOnMessage(
                            note: note,
                            velocity: velocity,
                            channel: message.channelVoice1.channel
                        ))
                },
                messagesPointer
            )
        }
        return messages
    }
}
