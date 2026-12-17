import Foundation

struct SequenceCard: Identifiable, Equatable {
    let id = UUID()
    let internalCode: String
    let displayName: String
    let confidence: Double
}

struct SequenceTracker {
    private(set) var cards: [SequenceCard] = []

    private var candidateCode: String?
    private var candidateName = ""
    private var candidateConfidence = 0.0
    private var consecutiveHits = 0
    private var missingFrames = 0

    private let requiredHits = 2
    private let resetAfterMissingFrames = 2

    mutating func ingest(_ detections: [CardDetection]) -> [SequenceCard] {
        guard let best = detections.max(by: { $0.confidence < $1.confidence }) else {
            missingFrames += 1
            if missingFrames >= resetAfterMissingFrames { resetCandidate() }
            return cards
        }

        missingFrames = 0
        if candidateCode == best.internalCode {
            consecutiveHits += 1
            if best.confidence > candidateConfidence {
                candidateConfidence = best.confidence
            }
        } else {
            candidateCode = best.internalCode
            candidateName = best.displayName
            candidateConfidence = best.confidence
            consecutiveHits = 1
        }

        guard consecutiveHits >= requiredHits, let code = candidateCode else {
            return cards
        }
        if !cards.contains(where: { $0.internalCode == code }) {
            cards.append(.init(
                internalCode: code,
                displayName: candidateName,
                confidence: candidateConfidence
            ))
        }
        return cards
    }

    mutating func clear() {
        cards.removeAll()
        resetCandidate()
    }

    mutating func removeLast() {
        if !cards.isEmpty { cards.removeLast() }
        resetCandidate()
    }

    mutating func reverse() {
        cards.reverse()
        resetCandidate()
    }

    private mutating func resetCandidate() {
        candidateCode = nil
        candidateName = ""
        candidateConfidence = 0
        consecutiveHits = 0
    }
}
