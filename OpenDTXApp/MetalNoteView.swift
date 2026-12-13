import MetalKit
import SwiftUI

struct NoteJudgementVisualEvent: Equatable {
    let id: Int
    let noteIndex: Int
    let channel: String
    let judgement: DTXJudgement
    let occurredAt: TimeInterval
}

private struct DrumLane {
    let channel: String
    let icon: String
    let chipX: Int
    let chipWidth: Int

    // Horizontal frames in chips_drums.png, ordered by physical drum position.
    static let layout = [
        DrumLane(channel: "1A", icon: "left_cymbal", chipX: 537, chipWidth: 74),
        DrumLane(channel: "11", icon: "hihat", chipX: 70, chipWidth: 56),
        DrumLane(channel: "18", icon: "hihat", chipX: 432, chipWidth: 48),
        DrumLane(channel: "1B", icon: "left_paddle", chipX: 480, chipWidth: 57),
        DrumLane(channel: "1C", icon: "bass", chipX: 659, chipWidth: 59),
        DrumLane(channel: "12", icon: "snare", chipX: 126, chipWidth: 64),
        DrumLane(channel: "14", icon: "high_tom", chipX: 190, chipWidth: 56),
        DrumLane(channel: "13", icon: "bass", chipX: 0, chipWidth: 70),
        DrumLane(channel: "15", icon: "low_tom", chipX: 246, chipWidth: 56),
        DrumLane(channel: "17", icon: "floor_tom", chipX: 302, chipWidth: 56),
        DrumLane(channel: "16", icon: "right_cymbal", chipX: 358, chipWidth: 74),
        DrumLane(channel: "19", icon: "ride_cymbal", chipX: 611, chipWidth: 48)
    ]

    // The supplied 96 × 96 sprites have different origins and generous transparent edges.
    private var iconCrop: CGRect {
        let origin: (Int, Int) = switch icon {
        case "left_cymbal": (32, 0)
        case "hihat": (23, 1)
        case "left_paddle": (12, 0)
        case "bass": (13, 0)
        case "snare": (18, 0)
        case "high_tom": (7, 0)
        case "low_tom": (15, 3)
        case "floor_tom": (14, 0)
        case "right_cymbal": (17, 0)
        case "ride_cymbal": (25, 0)
        default: (16, 0)
        }
        return CGRect(x: origin.0, y: origin.1, width: 64, height: 64)
    }

    static func atlas(device: MTLDevice) -> MTLTexture? {
        func image(_ name: String) -> UIImage? {
            guard let url = Bundle.main.url(forResource: name, withExtension: "png", subdirectory: "graphics") else { return nil }
            return UIImage(contentsOfFile: url.path)
        }
        guard let sheet = image("chips_drums")?.cgImage else { return nil }
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        let size = CGSize(width: layout.count * 96, height: 128)
        let atlas = UIGraphicsImageRenderer(size: size, format: format).image { _ in
            for (index, lane) in layout.enumerated() {
                let x = CGFloat(index * 96)
                if let icon = image(lane.icon)?.cgImage?.cropping(to: lane.iconCrop) {
                    UIImage(cgImage: icon).draw(in: CGRect(x: x, y: 0, width: 96, height: 96))
                }
                let frame = CGRect(x: lane.chipX, y: 85, width: lane.chipWidth, height: 22)
                if let chip = sheet.cropping(to: frame) {
                    UIImage(cgImage: chip).draw(in: CGRect(x: x, y: 100, width: 96, height: 24))
                }
            }
        }
        guard let cgImage = atlas.cgImage else { return nil }
        return try? MTKTextureLoader(device: device).newTexture(cgImage: cgImage, options: [.SRGB: false])
    }
}

enum JudgementLineLayout {
    static func metalY(for settingPosition: Double) -> Double {
        min(max(-0.70 + settingPosition * 0.56, -0.88), 0.78)
    }

    static func previewUnitY(for settingPosition: Double) -> Double {
        (1 - metalY(for: settingPosition)) / 2
    }
}

struct MetalNoteView: UIViewRepresentable {
    let chart: DTXChart?
    let scrollSpeed: ScrollSpeed
    let judgementLinePosition: Double
    let judgementGeneration: Int
    let judgementEvents: [NoteJudgementVisualEvent]
    let audioTime: () -> TimeInterval
    let onLaneHit: (Int) -> Void

    init(
        chart: DTXChart?,
        scrollSpeed: ScrollSpeed,
        judgementLinePosition: Double = 0,
        judgementGeneration: Int = 0,
        judgementEvents: [NoteJudgementVisualEvent] = [],
        audioTime: @escaping () -> TimeInterval,
        onLaneHit: @escaping (Int) -> Void = { _ in }
    ) {
        self.chart = chart
        self.scrollSpeed = scrollSpeed
        self.judgementLinePosition = judgementLinePosition
        self.judgementGeneration = judgementGeneration
        self.judgementEvents = judgementEvents
        self.audioTime = audioTime
        self.onLaneHit = onLaneHit
    }

    func makeCoordinator() -> Renderer {
        Renderer()
    }

    func makeUIView(context: Context) -> InteractiveNoteView {
        let view = InteractiveNoteView(frame: .zero, device: MTLCreateSystemDefaultDevice())
        view.delegate = context.coordinator
        // Keep the debug default conservative. This can later be driven by the
        // frame-rate setting (60 / 120 Hz) without changing the renderer.
        view.preferredFramesPerSecond = 60
        view.enableSetNeedsDisplay = false
        view.isPaused = false
        view.isMultipleTouchEnabled = true
        view.onLaneHit = onLaneHit
        view.clearColor = MTLClearColor(red: 0.052, green: 0.052, blue: 0.052, alpha: 1)
        context.coordinator.chart = chart
        context.coordinator.scrollSpeed = Float(scrollSpeed.multiplier)
        context.coordinator.judgementLinePosition = Float(judgementLinePosition)
        context.coordinator.audioTime = audioTime
        context.coordinator.updateJudgements(
            generation: judgementGeneration,
            events: judgementEvents
        )
        return view
    }

    func updateUIView(_ view: InteractiveNoteView, context: Context) {
        view.onLaneHit = onLaneHit
        context.coordinator.chart = chart
        context.coordinator.scrollSpeed = Float(scrollSpeed.multiplier)
        context.coordinator.judgementLinePosition = Float(judgementLinePosition)
        context.coordinator.audioTime = audioTime
        context.coordinator.updateJudgements(
            generation: judgementGeneration,
            events: judgementEvents
        )
    }

    final class Renderer: NSObject, MTKViewDelegate {
        var chart: DTXChart? {
            didSet {
                guard chart?.sourceURL != oldValue?.sourceURL else { return }
                prepareNotes()
            }
        }
        var audioTime: () -> TimeInterval = { 0 }
        var scrollSpeed: Float = 1.0
        var judgementLinePosition: Float = 0

        private var commandQueue: MTLCommandQueue?
        private var pipeline: MTLRenderPipelineState?
        private var quadBuffer: MTLBuffer?
        private var instanceBuffers: [MTLBuffer] = []
        private var nextInstanceBuffer = 0
        private var instanceCapacity = 0
        private var preparedNotes: [PreparedNote] = []
        private var preparedMeasureLines: [PreparedMeasureLine] = []
        private var instances: [NoteInstance] = []
        private var resolvedNoteIndices: Set<Int> = []
        private var hitHighlights: [HitHighlight] = []
        private var judgementGeneration = -1
        private var lastJudgementEventID = -1

        private static let laneChannels = DrumLane.layout.map(\.channel)
        private var atlas: MTLTexture?
        private static let baseScrollVelocity: Float = 0.34
        private static let hitHighlightDuration: Float = 0.16

        private var judgementLineY: Float {
            Float(JudgementLineLayout.metalY(for: Double(judgementLinePosition)))
        }

        private struct NoteInstance {
            var center: SIMD2<Float>
            var size: SIMD2<Float>
            var color: SIMD4<Float>
            var uv: SIMD4<Float> = .zero
        }

        private struct PreparedNote {
            let time: Float
            let lane: Int
            let noteIndex: Int
        }

        private struct PreparedMeasureLine {
            let time: Float
            let number: Int
        }

        private struct HitHighlight {
            let lane: Int
            let startTime: Float
            let color: SIMD4<Float>
        }

        func updateJudgements(
            generation: Int,
            events: [NoteJudgementVisualEvent]
        ) {
            if generation != judgementGeneration {
                judgementGeneration = generation
                lastJudgementEventID = -1
                resolvedNoteIndices.removeAll(keepingCapacity: true)
                hitHighlights.removeAll(keepingCapacity: true)
            }

            guard let latest = events.last, latest.id > lastJudgementEventID else { return }
            for event in events where event.id > lastJudgementEventID {
                resolvedNoteIndices.insert(event.noteIndex)
                if let lane = Self.laneChannels.firstIndex(of: event.channel),
                   let color = highlightColor(for: event.judgement) {
                    hitHighlights.append(HitHighlight(
                        lane: lane,
                        startTime: Float(event.occurredAt),
                        color: color
                    ))
                }
                lastJudgementEventID = max(lastJudgementEventID, event.id)
            }
        }

        func mtkView(_ view: MTKView, drawableSizeWillChange size: CGSize) {}

        func draw(in view: MTKView) {
            autoreleasepool {
                drawFrame(in: view)
            }
        }

        private func drawFrame(in view: MTKView) {
            guard let pass = view.currentRenderPassDescriptor,
                  let drawable = view.currentDrawable else { return }

            if commandQueue == nil, let device = view.device {
                commandQueue = device.makeCommandQueue()
                atlas = DrumLane.atlas(device: device)
                let library = device.makeDefaultLibrary()
                let descriptor = MTLRenderPipelineDescriptor()
                descriptor.vertexFunction = library?.makeFunction(name: "noteVertex")
                descriptor.fragmentFunction = library?.makeFunction(name: "noteFragment")
                descriptor.colorAttachments[0].pixelFormat = view.colorPixelFormat
                descriptor.colorAttachments[0].isBlendingEnabled = true
                descriptor.colorAttachments[0].sourceRGBBlendFactor = .one
                descriptor.colorAttachments[0].destinationRGBBlendFactor = .oneMinusSourceAlpha
                pipeline = try? device.makeRenderPipelineState(descriptor: descriptor)

                let quad: [SIMD2<Float>] = [
                    SIMD2(-1, -1), SIMD2(1, -1), SIMD2(-1, 1), SIMD2(1, 1)
                ]
                quadBuffer = device.makeBuffer(
                    bytes: quad,
                    length: MemoryLayout<SIMD2<Float>>.stride * quad.count,
                    options: .storageModeShared
                )
            }

            let commandBuffer = commandQueue?.makeCommandBuffer()
            let encoder = commandBuffer?.makeRenderCommandEncoder(descriptor: pass)

            if let encoder, let pipeline, let quadBuffer {
                encoder.setRenderPipelineState(pipeline)
                encoder.setFragmentTexture(atlas, index: 0)
                encoder.setVertexBuffer(quadBuffer, offset: 0, index: 0)

                instances.removeAll(keepingCapacity: true)
                let currentTime = Float(audioTime())
                let laneWidth = 2.0 / Float(Self.laneChannels.count)

                let aspect = Float(view.drawableSize.width / view.drawableSize.height)
                let chipSize = SIMD2(laneWidth * 0.47, min(0.031, laneWidth * aspect * 0.145))
                let iconHeight = min(laneWidth * aspect * 0.49, (1 + judgementLineY - 0.024) / 2)
                let iconY = judgementLineY - iconHeight - 0.02

                func chip(lane: Int, y: Float, opacity: Float) -> NoteInstance {
                    NoteInstance(
                        center: SIMD2(-1 + laneWidth * (Float(lane) + 0.5), y),
                        size: chipSize,
                        color: SIMD4(1, 1, 1, opacity),
                        uv: SIMD4(Float(lane * 96) + 0.5, 100.5, 95, 23)
                    )
                }

                for index in 1..<Self.laneChannels.count {
                    let x = -1 + laneWidth * Float(index)
                    instances.append(NoteInstance(
                        center: SIMD2(x, (1 + judgementLineY) / 2),
                        size: SIMD2(0.001, (1 - judgementLineY) / 2),
                        color: SIMD4(1, 1, 1, 0.055)
                    ))
                }

                let velocity = Self.baseScrollVelocity * scrollSpeed
                let visibleFuture = (1 + chipSize.y - judgementLineY) / velocity
                let firstVisibleMeasure = firstVisibleMeasureIndex(at: currentTime)
                for measureLine in preparedMeasureLines[firstVisibleMeasure...] {
                    let delta = measureLine.time - currentTime
                    guard delta < visibleFuture else { break }
                    let y = judgementLineY + delta * velocity
                    guard y > judgementLineY, y < 1.0 else { continue }
                    let isMajor = measureLine.number.isMultiple(of: 4)
                    instances.append(NoteInstance(
                        center: SIMD2(0, y),
                        size: SIMD2(1, isMajor ? 0.0035 : 0.002),
                        color: isMajor
                            ? SIMD4(1, 1, 1, 0.42)
                            : SIMD4(1, 1, 1, 0.26)
                    ))
                }

                instances.append(NoteInstance(
                    center: SIMD2(0, judgementLineY),
                    size: SIMD2(1, 0.008),
                    color: SIMD4(1, 0.88, 0.05, 0.36)
                ))
                instances.append(NoteInstance(
                    center: SIMD2(0, judgementLineY),
                    size: SIMD2(1, 0.004),
                    color: SIMD4(1, 0.92, 0.12, 1)
                ))

                for lane in Self.laneChannels.indices {
                    let center = SIMD2(-1 + laneWidth * (Float(lane) + 0.5), iconY)
                    if atlas != nil {
                        instances.append(NoteInstance(
                            center: center, size: SIMD2(iconHeight / aspect, iconHeight),
                            color: SIMD4(1, 1, 1, 0.85),
                            uv: SIMD4(Float(lane * 96) + 0.5, 0.5, 95, 95)
                        ))
                    }
                    instances.append(chip(lane: lane, y: judgementLineY, opacity: 0.22))
                }

                let firstVisible = firstVisibleNoteIndex(at: currentTime)
                for note in preparedNotes[firstVisible...] {
                    let delta = note.time - currentTime
                    guard delta < visibleFuture else { break }
                    guard delta >= 0, !resolvedNoteIndices.contains(note.noteIndex) else { continue }
                    let y = judgementLineY + delta * velocity
                    instances.append(chip(lane: note.lane, y: y, opacity: 1))
                }

                hitHighlights.removeAll { currentTime - $0.startTime > Self.hitHighlightDuration }
                for highlight in hitHighlights {
                    let elapsed = max(0, currentTime - highlight.startTime)
                    guard elapsed <= Self.hitHighlightDuration else { continue }
                    let progress = elapsed / Self.hitHighlightDuration
                    let x = -1 + laneWidth * (Float(highlight.lane) + 0.5)
                    var color = highlight.color
                    color.w *= 1 - progress
                    let halfWidth = laneWidth * (0.46 + progress * 0.04)
                    instances.append(NoteInstance(
                        center: SIMD2(x, judgementLineY),
                        size: SIMD2(halfWidth, chipSize.y * (1.2 - progress)),
                        color: color
                    ))
                    // Fade the hit upward, leaving the drum icon visible.
                    for band in 0..<4 {
                        color.w *= 0.55
                        let height = chipSize.y * (0.5 + progress)
                        instances.append(NoteInstance(
                            center: SIMD2(x, judgementLineY + height * Float(2 * band + 1)),
                            size: SIMD2(halfWidth, height),
                            color: color
                        ))
                    }
                }

                if let buffer = instanceBuffer(for: instances.count, device: view.device) {
                    instances.withUnsafeBytes { source in
                        guard let sourceAddress = source.baseAddress else { return }
                        buffer.contents().copyMemory(from: sourceAddress, byteCount: source.count)
                    }
                    encoder.setVertexBuffer(buffer, offset: 0, index: 1)
                    encoder.drawPrimitives(type: .triangleStrip, vertexStart: 0, vertexCount: 4, instanceCount: instances.count)
                }
                encoder.endEncoding()
            } else {
                encoder?.endEncoding()
            }
            commandBuffer?.present(drawable)
            commandBuffer?.commit()
        }

        private func prepareNotes() {
            guard let chart else {
                preparedNotes = []
                preparedMeasureLines = []
                instances.removeAll(keepingCapacity: true)
                return
            }

            let laneMap = Dictionary(uniqueKeysWithValues: Self.laneChannels.enumerated().map { ($1, $0) })
            preparedNotes = chart.notes.enumerated().compactMap { noteIndex, note in
                guard let lane = laneMap[note.channel] else { return nil }
                return PreparedNote(
                    time: Float(chart.seconds(at: note.beat)),
                    lane: lane,
                    noteIndex: noteIndex
                )
            }
            preparedNotes.sort { $0.time < $1.time }
            preparedMeasureLines = (0...chart.measureCount).map { measure in
                PreparedMeasureLine(
                    time: Float(chart.seconds(at: Double(measure * 4))),
                    number: measure
                )
            }
            instances.reserveCapacity(min(
                preparedNotes.count + preparedMeasureLines.count + Self.laneChannels.count + 1,
                128
            ))
        }

        private func highlightColor(for judgement: DTXJudgement) -> SIMD4<Float>? {
            switch judgement {
            case .perfect:
                SIMD4(1.0, 0.90, 0.14, 0.95)
            case .great:
                SIMD4(0.32, 0.97, 0.32, 0.95)
            case .good:
                SIMD4(0.27, 0.77, 1.0, 0.95)
            case .poor:
                SIMD4(0.79, 0.54, 1.0, 0.95)
            case .miss, .bad:
                nil
            }
        }

        private func instanceBuffer(for count: Int, device: MTLDevice?) -> MTLBuffer? {
            guard count > 0, let device else { return nil }
            if count > instanceCapacity {
                instanceCapacity = max(count, max(64, instanceCapacity * 2))
                let length = MemoryLayout<NoteInstance>.stride * instanceCapacity
                instanceBuffers = (0..<3).compactMap { _ in
                    device.makeBuffer(length: length, options: .storageModeShared)
                }
                nextInstanceBuffer = 0
            }
            guard !instanceBuffers.isEmpty else { return nil }
            let buffer = instanceBuffers[nextInstanceBuffer]
            nextInstanceBuffer = (nextInstanceBuffer + 1) % instanceBuffers.count
            return buffer
        }

        private func firstVisibleNoteIndex(at time: Float) -> Int {
            var lowerBound = preparedNotes.startIndex
            var upperBound = preparedNotes.endIndex
            while lowerBound < upperBound {
                let middle = lowerBound + (upperBound - lowerBound) / 2
                if preparedNotes[middle].time >= time {
                    upperBound = middle
                } else {
                    lowerBound = middle + 1
                }
            }
            return lowerBound
        }

        private func firstVisibleMeasureIndex(at time: Float) -> Int {
            var lowerBound = preparedMeasureLines.startIndex
            var upperBound = preparedMeasureLines.endIndex
            while lowerBound < upperBound {
                let middle = lowerBound + (upperBound - lowerBound) / 2
                if preparedMeasureLines[middle].time >= time {
                    upperBound = middle
                } else {
                    lowerBound = middle + 1
                }
            }
            return lowerBound
        }
    }
}

final class InteractiveNoteView: MTKView {
    var onLaneHit: (Int) -> Void = { _ in }

    override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent?) {
        guard bounds.width > 0 else {
            super.touchesEnded(touches, with: event)
            return
        }

        for touch in touches {
            let x = touch.location(in: self).x
            let normalizedX = min(max(x / bounds.width, 0), 0.999999)
            let lane = DrumLane.layout[Int(normalizedX * CGFloat(DrumLane.layout.count))]
            if let index = DTXChart.drumChannels.firstIndex(of: lane.channel) {
                onLaneHit(index)
            }
        }
        super.touchesEnded(touches, with: event)
    }
}
