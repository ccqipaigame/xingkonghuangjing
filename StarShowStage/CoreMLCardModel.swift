import CoreImage
import CoreML
import CoreVideo
import Foundation
import ImageIO

struct TensorSummary: Identifiable {
    let name: String
    let shape: [Int]
    let minimum: Double
    let maximum: Double
    var id: String { name }
}

struct ModelPrediction {
    let summaries: [TensorSummary]
    let detections: [CardDetection]
}

final class CoreMLCardModel {
    private let model: MLModel
    private let decoder: YOLODecoder
    private let context = CIContext(options: [.cacheIntermediates: false])
    private let inputSize = 192

    init(resourceName: String = "ALLM") throws {
        let bundle = Bundle.main
        let url = bundle.url(forResource: resourceName, withExtension: "mlmodelc")
            ?? bundle.url(
                forResource: resourceName,
                withExtension: "mlmodelc",
                subdirectory: "Models"
            )
        guard let url else { throw ModelError.resourceMissing(resourceName) }

        let configuration = MLModelConfiguration()
        configuration.computeUnits = .all
        model = try MLModel(contentsOf: url, configuration: configuration)
        decoder = YOLODecoder(labels: try CardLabelStore.load())
    }

    func predict(
        pixelBuffer: CVPixelBuffer,
        settings: DecoderSettings
    ) throws -> ModelPrediction {
        let input = try resizedCenterCrop(
            from: pixelBuffer, rotation: settings.inputRotation
        )
        let provider = try MLDictionaryFeatureProvider(dictionary: [
            "x_3": MLFeatureValue(pixelBuffer: input)
        ])
        let result = try model.prediction(from: provider)
        let arrays = Dictionary(uniqueKeysWithValues: result.featureNames.compactMap { name in
            guard let array = result.featureValue(for: name)?.multiArrayValue else {
                return nil
            }
            return (name, array)
        })

        let summaries = arrays.keys.sorted().compactMap { name -> TensorSummary? in
            guard let array = arrays[name] else { return nil }
            var low = Double.infinity
            var high = -Double.infinity
            for index in 0..<array.count {
                let value = array[index].doubleValue
                low = min(low, value)
                high = max(high, value)
            }
            return TensorSummary(
                name: name,
                shape: array.shape.map(\.intValue),
                minimum: low,
                maximum: high
            )
        }
        return ModelPrediction(
            summaries: summaries,
            detections: decoder.decode(outputs: arrays, settings: settings)
        )
    }

    private func resizedCenterCrop(
        from source: CVPixelBuffer,
        rotation: InputRotation
    ) throws -> CVPixelBuffer {
        var output: CVPixelBuffer?
        let attributes = [
            kCVPixelBufferCGImageCompatibilityKey: true,
            kCVPixelBufferCGBitmapContextCompatibilityKey: true
        ] as CFDictionary
        let status = CVPixelBufferCreate(
            nil, inputSize, inputSize,
            kCVPixelFormatType_32BGRA,
            attributes, &output
        )
        guard status == kCVReturnSuccess, let output else {
            throw ModelError.pixelBufferCreation(status)
        }

        let image = CIImage(cvPixelBuffer: source)
            .oriented(orientation(for: rotation))
        let side = min(image.extent.width, image.extent.height)
        let crop = CGRect(
            x: image.extent.midX - side / 2,
            y: image.extent.midY - side / 2,
            width: side,
            height: side
        )
        let translated = image.cropped(to: crop).transformed(by: .init(
            translationX: -crop.minX, y: -crop.minY
        ))
        let scale = CGFloat(inputSize) / side
        let resized = translated.transformed(by: .init(scaleX: scale, y: scale))
        context.render(resized, to: output, bounds: .init(
            x: 0, y: 0, width: inputSize, height: inputSize
        ), colorSpace: CGColorSpaceCreateDeviceRGB())
        return output
    }

    private func orientation(
        for rotation: InputRotation
    ) -> CGImagePropertyOrientation {
        switch rotation {
        case .none: return .up
        case .cw90: return .right
        case .rot180: return .down
        case .cw270: return .left
        }
    }
}

private enum ModelError: Error {
    case resourceMissing(String)
    case pixelBufferCreation(CVReturn)
}
