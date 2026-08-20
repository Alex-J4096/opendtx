import MetalKit
import SwiftUI

struct NoteJudgementVisualEvent: Equatable {
    let id: Int
    let noteIndex: Int
    let channel: String
    let judgement: DTXJudgement
    let occurredAt: TimeInterval
}

/// Visual contract for a note. The texture identifier is intentionally unused
/// for now, but keeps the renderer ready for atlas or asset-backed note skins.
struct NoteVisualStyle {
    var textureIdentifier: String?
    var fillColor: SIMD4<Float>
    var widthScale: Float
    var height: Float

    static let placeholder = NoteVisualStyle(
        textureIdentifier: nil,
        fillColor: SIMD4(0.32, 0.82, 1.0, 1.0),
        widthScale: 0.72,
        height: 0.035
    )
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
    let scrollSpeed: Double
    let judgementLinePosition: Double
    let noteStyle: NoteVisualStyle
    let judgementGeneration: Int
    let judgementEvents: [NoteJudgementVisualEvent]
    let audioTime: () -> TimeInterval
    let onLaneHit: (Int) -> Void

    init(
        chart: DTXChart?,
        scrollSpeed: Double,
        judgementLinePosition: Double = 0,
        noteStyle: NoteVisualStyle = .placeholder,
        judgementGeneration: Int = 0,
        judgementEvents: [NoteJudgementVisualEvent] = [],
        audioTime: @escaping () -> TimeInterval,
        onLaneHit: @escaping (Int) -> Void = { _ in }
    ) {
        self.chart = chart
        self.scrollSpeed = scrollSpeed
        self.judgementLinePosition = judgementLinePosition
        self.noteStyle = noteStyle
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
        view.clearColor = MTLClearColor(red: 0.035, green: 0.045, blue: 0.07, alpha: 1)
        context.coordinator.chart = chart
        context.coordinator.scrollSpeed = Float(scrollSpeed)
        context.coordinator.judgementLinePosition = Float(judgementLinePosition)
        context.coordinator.noteStyle = noteStyle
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
        context.coordinator.scrollSpeed = Float(scrollSpeed)
        context.coordinator.judgementLinePosition = Float(judgementLinePosition)
        context.coordinator.noteStyle = noteStyle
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
        var noteStyle = NoteVisualStyle.placeholder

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

        private static let laneChannels = DTXChart.drumChannels
        private static let baseScrollVelocity: Float = 0.34
        private static let visibleFuture: Float = 4.0
        private static let hitHighlightDuration: Float = 0.16

        private var judgementLineY: Float {
            Float(JudgementLineLayout.metalY(for: Double(judgementLinePosition)))
        }

        private struct NoteInstance {
            var center: SIMD2<Float>
            var size: SIMD2<Float>
            var color: SIMD4<Float>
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
                let library = device.makeDefaultLibrary()
                let descriptor = MTLRenderPipelineDescriptor()
                descriptor.vertexFunction = library?.makeFunction(name: "noteVertex")
                descriptor.fragmentFunction = library?.makeFunction(name: "noteFragment")
                descriptor.colorAttachments[0].pixelFormat = view.colorPixelFormat
                descriptor.colorAttachments[0].isBlendingEnabled = true
                descriptor.colorAttachments[0].sourceRGBBlendFactor = .sourceAlpha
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
                encoder.setVertexBuffer(quadBuffer, offset: 0, index: 0)

                instances.removeAll(keepingCapacity: true)
                let currentTime = Float(audioTime())
                let laneWidth = 1.72 / Float(Self.laneChannels.count)

                for index in Self.laneChannels.indices {
                    let x = -0.86 + laneWidth * (Float(index) + 0.5)
                    instances.append(NoteInstance(
                        center: SIMD2(x, 0),
                        size: SIMD2(0.004, 1),
                        color: SIMD4(0.25, 0.35, 0.48, 0.35)
                    ))
                }

                let speedMultiplier = max(scrollSpeed, 0.1)
                let velocity = Self.baseScrollVelocity * speedMultiplier
                let visibleFuture = Self.visibleFuture / speedMultiplier
                let firstVisibleMeasure = firstVisibleMeasureIndex(at: currentTime - 1.0)
                for measureLine in preparedMeasureLines[firstVisibleMeasure...] {
                    let delta = measureLine.time - currentTime
                    guard delta < visibleFuture else { break }
                    let y = judgementLineY + delta * velocity
                    guard y > -1.0, y < 1.0 else { continue }
                    let isMajor = measureLine.number.isMultiple(of: 4)
                    instances.append(NoteInstance(
                        center: SIMD2(0, y),
                        size: SIMD2(0.875, isMajor ? 0.006 : 0.003),
                        color: isMajor
                            ? SIMD4(0.75, 0.82, 0.95, 0.62)
                            : SIMD4(0.48, 0.56, 0.70, 0.32)
                    ))
                }

                instances.append(NoteInstance(
                    center: SIMD2(0, judgementLineY),
                    size: SIMD2(1.75, 0.008),
                    color: SIMD4(0.95, 0.95, 1.0, 0.9)
                ))

                let firstVisible = firstVisibleNoteIndex(at: currentTime)
                for note in preparedNotes[firstVisible...] {
                    let delta = note.time - currentTime
                    guard delta < visibleFuture else { break }
                    guard delta >= 0, !resolvedNoteIndices.contains(note.noteIndex) else { continue }
                    let x = -0.86 + laneWidth * (Float(note.lane) + 0.5)
                    let y = judgementLineY + Float(delta) * velocity
                    instances.append(NoteInstance(
                        center: SIMD2(x, y),
                        size: SIMD2(laneWidth * noteStyle.widthScale, noteStyle.height),
                        color: noteStyle.fillColor
                    ))
                }

                hitHighlights.removeAll { currentTime - $0.startTime > Self.hitHighlightDuration }
                for highlight in hitHighlights {
                    let elapsed = max(0, currentTime - highlight.startTime)
                    guard elapsed <= Self.hitHighlightDuration else { continue }
                    let progress = elapsed / Self.hitHighlightDuration
                    let x = -0.86 + laneWidth * (Float(highlight.lane) + 0.5)
                    var color = highlight.color
                    color.w *= 1 - progress
                    instances.append(NoteInstance(
                        center: SIMD2(x, judgementLineY),
                        size: SIMD2(
                            laneWidth * (0.78 + progress * 0.18),
                            0.045 + progress * 0.035
                        ),
                        color: color
                    ))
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
                SIMD4(0.35, 0.95, 1.0, 1.0)
            case .great:
                SIMD4(0.45, 1.0, 0.55, 1.0)
            case .good:
                SIMD4(1.0, 0.88, 0.25, 1.0)
            case .poor:
                SIMD4(1.0, 0.48, 0.18, 1.0)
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
            let lane = Int(normalizedX * CGFloat(DTXChart.drumChannels.count))
            onLaneHit(lane)
        }
        super.touchesEnded(touches, with: event)
    }
}
