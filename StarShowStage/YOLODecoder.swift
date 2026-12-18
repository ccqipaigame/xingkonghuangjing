import CoreGraphics
import CoreML
import Foundation

struct YOLODecoder {
    private let labels: [CardLabel]

    // Provisional YOLOv4-tiny anchors, scaled from the 416 reference size.
    let anchors: [CGSize] = [
        .init(width: 10, height: 14), .init(width: 23, height: 27),
        .init(width: 37, height: 58), .init(width: 81, height: 82),
        .init(width: 135, height: 169), .init(width: 344, height: 319)
    ]

    init(labels: [CardLabel]) {
        self.labels = labels
    }

    /// Top raw detections without card mapping, to inspect model behaviour.
    func rawTop(
        outputs: [String: MLMultiArray],
        count: Int = 3
    ) -> [RawHit] {
        var hits: [RawHit] = []
        for (_, array) in outputs where array.shape.count == 4 {
            let channels = array.shape[1].intValue
            let gridHeight = array.shape[2].intValue
            let gridWidth = array.shape[3].intValue
            let strides = array.strides.map(\.intValue)
            let valuesPerAnchor = 85
            let anchorCount = max(1, channels / valuesPerAnchor)
            for anchorSlot in 0..<anchorCount {
                let base = anchorSlot * valuesPerAnchor
                for y in 0..<gridHeight {
                    for x in 0..<gridWidth {
                        let obj = sigmoid(value(array, strides: strides, base + 4, y, x))
                        var bestClass = 0
                        var bestProb = 0.0
                        for c in 0..<80 {
                            let p = sigmoid(value(
                                array, strides: strides, base + 5 + c, y, x
                            ))
                            if p > bestProb { bestProb = p; bestClass = c }
                        }
                        hits.append(RawHit(
                            grid: "\(gridWidth)x\(gridHeight)",
                            classIndex: bestClass,
                            objectness: obj,
                            classProb: bestProb
                        ))
                    }
                }
            }
        }
        return Array(
            hits.sorted { $0.objectness * $0.classProb > $1.objectness * $1.classProb }
                .prefix(count)
        )
    }

    func decode(
        outputs: [String: MLMultiArray],
        settings: DecoderSettings
    ) -> [CardDetection] {
        var detections: [CardDetection] = []
        for (_, array) in outputs {
            guard array.shape.count == 4 else { continue }
            let gridHeight = array.shape[2].intValue
            let gridWidth = array.shape[3].intValue
            let mask: [Int]
            if gridWidth <= 6 {
                mask = [3, 4, 5]
            } else {
                mask = settings.useZeroBasedFineMask ? [0, 1, 2] : [1, 2, 3]
            }
            detections += decode(
                array: array,
                gridWidth: gridWidth,
                gridHeight: gridHeight,
                anchorMask: mask,
                settings: settings
            )
        }
        return DetectionNMS.apply(
            detections, iouThreshold: settings.iouThreshold, limit: 54
        )
    }

    private func decode(
        array: MLMultiArray,
        gridWidth: Int,
        gridHeight: Int,
        anchorMask: [Int],
        settings: DecoderSettings
    ) -> [CardDetection] {
        var result: [CardDetection] = []
        let valuesPerAnchor = 85
        let strides = array.strides.map(\.intValue)
        for anchorSlot in 0..<3 {
            let base = anchorSlot * valuesPerAnchor
            let anchor = anchors[anchorMask[anchorSlot]]
            for y in 0..<gridHeight {
                for x in 0..<gridWidth {
                    let objectness = sigmoid(value(
                        array, strides: strides, base + 4, y, x
                    ))
                    guard objectness >= settings.scoreThreshold else { continue }
                    var bestClass = 0
                    var bestProbability = 0.0
                    for classIndex in 0..<min(labels.count, 80) {
                        let probability = sigmoid(value(
                            array, strides: strides,
                            base + 5 + classIndex, y, x
                        ))
                        if probability > bestProbability {
                            bestClass = classIndex
                            bestProbability = probability
                        }
                    }
                    let score = objectness * bestProbability
                    guard score >= settings.scoreThreshold else { continue }
                    let rect = box(
                        array, strides: strides, base: base, x: x, y: y,
                        gridWidth: gridWidth, gridHeight: gridHeight,
                        anchor: anchor, scaleXY: settings.scaleXY
                    )
                    guard !rect.isNull, rect.width > 0, rect.height > 0 else {
                        continue
                    }
                    let label = labels[bestClass]
                    result.append(.init(
                        classIndex: bestClass,
                        internalCode: label.internalCode,
                        displayName: label.displayName,
                        confidence: score,
                        normalizedRect: rect
                    ))
                }
            }
        }
        return result
    }
}
