import CoreGraphics
import Foundation

struct CardDetection: Identifiable {
    let id = UUID()
    let classIndex: Int
    let internalCode: String
    let displayName: String
    let confidence: Double
    let normalizedRect: CGRect
}

/// Raw, unmapped top detection straight from the model, for diagnosing what
/// the model actually predicts (e.g. generic objects vs card faces).
struct RawHit {
    let grid: String
    let classIndex: Int
    let objectness: Double
    let classProb: Double
}

struct CardLabel: Decodable {
    let candidateIndex: Int
    let internalCode: String
    let displayName: String

    enum CodingKeys: String, CodingKey {
        case candidateIndex = "candidate_index"
        case internalCode = "internal_code"
        case displayName = "display_name"
    }
}

private struct CardLabelDocument: Decodable {
    let classes: [CardLabel]
}

enum CardLabelStore {
    static func load() throws -> [CardLabel] {
        let searchDirs: [String?] = [nil, "Resources"]
        var found: URL?
        for dir in searchDirs {
            if let candidate = Bundle.main.url(
                forResource: "candidate_class_map",
                withExtension: "json",
                subdirectory: dir
            ) {
                found = candidate
                break
            }
        }
        guard let url = found else {
            print("[StarShow] 未找到 candidate_class_map.json")
            throw LabelError.resourceMissing
        }
        let document = try JSONDecoder().decode(
            CardLabelDocument.self, from: Data(contentsOf: url)
        )
        return document.classes.sorted { $0.candidateIndex < $1.candidateIndex }
    }
}

private enum LabelError: Error {
    case resourceMissing
}
