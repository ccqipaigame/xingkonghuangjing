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
        guard let url = Bundle.main.url(
            forResource: "candidate_class_map", withExtension: "json"
        ) else { throw LabelError.resourceMissing }
        let document = try JSONDecoder().decode(
            CardLabelDocument.self, from: Data(contentsOf: url)
        )
        return document.classes.sorted { $0.candidateIndex < $1.candidateIndex }
    }
}

private enum LabelError: Error {
    case resourceMissing
}
