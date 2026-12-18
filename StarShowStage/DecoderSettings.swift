import Foundation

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
}
