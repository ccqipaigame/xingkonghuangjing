import Foundation

struct SequenceCard: Identifiable, Equatable {
    let id = UUID()
    let internalCode: String
    let displayName: String
    let confidence: Double
}

/// Turns per-frame detections into an ordered, de-duplicated card sequence.
/// Every card seen in a frame is tracked, not only the most confident one, so
/// two corners visible in the same frame during a fast riffle are both kept.
struct SequenceTracker {
    private(set) var cards: [SequenceCard] = []

    private var hits: [String: Int] = [:]
    private var misses: [String: Int] = [:]
    private var recorded: Set<String> = []

    private let resetAfterMissingFrames = 2

    mutating func ingest(
        _ detections: [CardDetection],
        requiredHits: Int,
        instantScore: Double
    ) -> [SequenceCard] {
        var best: [String: CardDetection] = [:]
        for detection in detections {
            if let existing = best[detection.internalCode],
               existing.confidence >= detection.confidence {
                continue
            }
            best[detection.internalCode] = detection
        }

        for code in Array(hits.keys) where best[code] == nil {
            let missed = (misses[code] ?? 0) + 1
            if missed >= resetAfterMissingFrames {
                hits[code] = nil
                misses[code] = nil
            } else {
                misses[code] = missed
            }
        }

        let needed = max(1, requiredHits)
        for detection in best.values.sorted(by: { $0.confidence > $1.confidence }) {
            let code = detection.internalCode
            misses[code] = nil
            let count = (hits[code] ?? 0) + 1
            hits[code] = count
            let confirmed = count >= needed
                || detection.confidence >= instantScore
            guard confirmed, !recorded.contains(code) else { continue }
            recorded.insert(code)
            cards.append(.init(
                internalCode: code,
                displayName: detection.displayName,
                confidence: detection.confidence
            ))
        }
        return cards
    }

    mutating func clear() {
        cards.removeAll()
        recorded.removeAll()
        resetCandidates()
    }

    mutating func removeLast() {
        if let last = cards.popLast() {
            recorded.remove(last.internalCode)
        }
        resetCandidates()
    }

    mutating func reverse() {
        cards.reverse()
        resetCandidates()
    }

    private mutating func resetCandidates() {
        hits.removeAll()
        misses.removeAll()
    }
}
