import Combine
import CoreVideo
import Foundation

final class RecognitionViewModel: ObservableObject {
    let camera = CameraService()

    @Published private(set) var status = "正在加载模型…"
    @Published private(set) var summaries: [TensorSummary] = []
    @Published private(set) var detections: [CardDetection] = []
    @Published private(set) var rawText = "—"
    @Published private(set) var sequence: [SequenceCard] = []
    @Published private(set) var isPaused = false
    @Published var settings = DecoderSettings() {
        didSet {
            stateLock.lock()
            lockedSettings = settings
            stateLock.unlock()
            if settings.fastShutter != oldValue.fastShutter {
                camera.setFastShutter(settings.fastShutter)
            }
        }
    }

    private let inferenceQueue = DispatchQueue(label: "stage.model.inference")
    private let stateLock = NSLock()
    private var lockedSettings = DecoderSettings()
    private var detector: CoreMLCardModel?
    private var sequenceTracker = SequenceTracker()
    private var frameNumber = 0
    private var inferenceInFlight = false

    init() {
        do {
            detector = try CoreMLCardModel()
            status = "ALLM 已加载，等待摄像头画面"
        } catch {
            status = "模型加载失败：\(error)"
        }

        camera.onFrame = { [weak self] buffer in
            self?.consume(buffer)
        }
    }

    func start() {
        guard detector != nil else { return }
        camera.start()
    }

    func stop() {
        camera.stop()
    }

    private func consume(_ buffer: CVPixelBuffer) {
        stateLock.lock()
        frameNumber += 1
        let snapshot = lockedSettings
        let stride = max(1, snapshot.frameStride)
        let shouldRun = frameNumber % stride == 0 && !inferenceInFlight
        if shouldRun { inferenceInFlight = true }
        stateLock.unlock()
        guard shouldRun, let detector else { return }

        inferenceQueue.async { [weak self] in
            defer { self?.finishInference() }
            do {
                let prediction = try detector.predict(
                    pixelBuffer: buffer, settings: snapshot
                )
                DispatchQueue.main.async { [weak self] in
                    guard let self else { return }
                    self.summaries = prediction.summaries
                    self.detections = prediction.detections
                    self.rawText = prediction.rawHits.map {
                        "\($0.grid) #\($0.classIndex) "
                            + "obj\(String(format: "%.2f", $0.objectness)) "
                            + "cls\(String(format: "%.2f", $0.classProb))"
                    }.joined(separator: "\n")
                    if !self.isPaused {
                        self.sequence = self.sequenceTracker.ingest(
                            prediction.detections,
                            requiredHits: snapshot.requiredHits,
                            instantScore: snapshot.instantScore
                        )
                    }
                    self.status = self.isPaused
                        ? "已暂停记录，仍显示实时检测"
                        : "已记录 \(self.sequence.count) 张，"
                            + "当前候选 \(self.detections.count) 个"
                }
            } catch {
                DispatchQueue.main.async {
                    self?.status = "推理失败：\(error)"
                }
            }
        }
    }

    private func finishInference() {
        stateLock.lock()
        inferenceInFlight = false
        stateLock.unlock()
    }

    func togglePause() {
        isPaused.toggle()
    }

    func clearSequence() {
        sequenceTracker.clear()
        sequence = []
    }

    func undoLastCard() {
        sequenceTracker.removeLast()
        sequence = sequenceTracker.cards
    }

    func reverseSequence() {
        sequenceTracker.reverse()
        sequence = sequenceTracker.cards
    }
}
