import Foundation

/// Orientation applied to the cropped ROI before it is fed to the model.
/// The model is trained on vertically-riffled corner indices, so a horizontal
/// riffle needs the ROI rotated to match. Value = clockwise 90° turns.
enum InputRotation: Int, CaseIterable, Identifiable, Equatable {
    case none = 0
    case cw90 = 1
    case rot180 = 2
    case cw270 = 3

    var id: Int { rawValue }

    var label: String {
        switch self {
        case .none: return "竖向0°"
        case .cw90: return "横向90°"
        case .rot180: return "180°"
        case .cw270: return "横向270°"
        }
    }
}

/// Runtime-adjustable decoding parameters so the device can be calibrated
/// without rebuilding. All values are provisional defaults that match the
/// first working prototype.
struct DecoderSettings: Equatable {
    var scoreThreshold: Double = 0.30
    var iouThreshold: Double = 0.45
    var scaleXY: Double = 1.05
    /// Fine (12x12) grid anchor mask. `false` => [1,2,3], `true` => [0,1,2].
    var useZeroBasedFineMask: Bool = false
    /// Run inference once every N camera frames.
    var frameStride: Int = 4
    /// ROI rotation for vertical vs horizontal riffle.
    var inputRotation: InputRotation = .none
}
