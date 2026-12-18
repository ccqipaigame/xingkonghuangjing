import CoreGraphics
import CoreML
import Foundation

extension YOLODecoder {
    func box(
        _ array: MLMultiArray,
        strides: [Int],
        base: Int,
        x: Int,
        y: Int,
        gridWidth: Int,
        gridHeight: Int,
        anchor: CGSize,
        scaleXY: Double
    ) -> CGRect {
        let offset = (scaleXY - 1) / 2
        let centerX = CGFloat((
            sigmoid(value(array, strides: strides, base, y, x))
                * scaleXY - offset + Double(x)
        ) / Double(gridWidth))
        let centerY = CGFloat((
            sigmoid(value(array, strides: strides, base + 1, y, x))
                * scaleXY - offset + Double(y)
        ) / Double(gridHeight))
        let width = CGFloat(exp(clamp(value(
            array, strides: strides, base + 2, y, x
        ), -10, 10))
            * Double(anchor.width) / 416.0)
        let height = CGFloat(exp(clamp(value(
            array, strides: strides, base + 3, y, x
        ), -10, 10))
            * Double(anchor.height) / 416.0)
        return CGRect(
            x: centerX - width / 2,
            y: centerY - height / 2,
            width: width,
            height: height
        ).intersection(CGRect(x: 0, y: 0, width: 1, height: 1))
    }

    func value(
        _ array: MLMultiArray,
        strides: [Int],
        _ channel: Int,
        _ y: Int,
        _ x: Int
    ) -> Double {
        let index = channel * strides[1] + y * strides[2] + x * strides[3]
        return array[index].doubleValue
    }

    func sigmoid(_ value: Double) -> Double {
        1 / (1 + exp(-clamp(value, -30, 30)))
    }

    func clamp(_ value: Double, _ lower: Double, _ upper: Double) -> Double {
        min(max(value, lower), upper)
    }
}
