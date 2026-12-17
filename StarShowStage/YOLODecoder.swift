import CoreGraphics
import CoreML
import Foundation

struct YOLODecoder {
    private let labels: [CardLabel]
    private let scoreThreshold = 0.30
    private let iouThreshold = 0.45
    let scaleXY = 1.05

    // Provisional YOLOv4-tiny anchors, scaled from the 416 reference size.
    private let anchors: [CGSize] = [
        .init(width: 10, height: 14), .init(width: 23, height: 27),
        .init(width: 37, height: 58), .init(width: 81, height: 82),
        .init(width: 135, height: 169), .init(width: 344, height: 319)
    ]

    init(labels: [CardLabel]) {
        self.labels = labels
    }

    func decode(outputs: [String: MLMultiArray]) -> [CardDetection] {
        var detections: [CardDetection] = []
        for (_, array) in outputs {
            guard array.shape.count == 4 else { continue }
            let gridHeight = array.shape[2].intValue
            let gridWidth = array.shape[3].intValue
            let mask = gridWidth <= 6 ? [3, 4, 5] : [1, 2, 3]
            detections += decode(
                array: array,
                gridWidth: gridWidth,
                gridHeight: gridHeight,
                anchorMask: mask
            )
        }
        return DetectionNMS.apply(
            detections, iouThreshold: iouThreshold, limit: 54
        )
    }

    private func decode(
        array: MLMultiArray,
        gridWidth: Int,
        gridHeight: Int,
        anchorMask: [Int]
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
                    guard objectness >= scoreThreshold else { continue }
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
                    guard score >= scoreThreshold else { continue }
                    let rect = box(
                        array, strides: strides, base: base, x: x, y: y,
                        gridWidth: gridWidth, gridHeight: gridHeight,
                        anchor: anchor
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
