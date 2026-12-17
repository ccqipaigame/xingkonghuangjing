import CoreGraphics
import Foundation

enum DetectionNMS {
    static func apply(
        _ detections: [CardDetection],
        iouThreshold: Double,
        limit: Int
    ) -> [CardDetection] {
        var candidates = detections.sorted { $0.confidence > $1.confidence }
        var selected: [CardDetection] = []

        while let best = candidates.first, selected.count < limit {
            selected.append(best)
            candidates.removeFirst()
            candidates.removeAll { candidate in
                candidate.classIndex == best.classIndex &&
                    iou(candidate.normalizedRect, best.normalizedRect) > iouThreshold
            }
        }
        return selected
    }

    private static func iou(_ lhs: CGRect, _ rhs: CGRect) -> Double {
        let intersection = lhs.intersection(rhs)
        guard !intersection.isNull else { return 0 }
        let intersectionArea = intersection.width * intersection.height
        let union = lhs.width * lhs.height + rhs.width * rhs.height - intersectionArea
        return union > 0 ? Double(intersectionArea / union) : 0
    }
}
