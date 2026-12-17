import SwiftUI

struct ContentView: View {
    @StateObject private var viewModel = RecognitionViewModel()

    var body: some View {
        ZStack {
            CameraPreview(session: viewModel.camera.session)
                .ignoresSafeArea()

            GeometryReader { proxy in detectionOverlay(in: proxy.size) }
            .allowsHitTesting(false)

            VStack(spacing: 12) {
                Spacer()
                diagnostics
            }
            .padding()
        }
        .onAppear { viewModel.start() }
        .onDisappear { viewModel.stop() }
    }

    private var diagnostics: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(viewModel.status)
                .font(.headline)

            ForEach(viewModel.summaries) { tensor in
                Text(
                    "\(tensor.name)  \(shapeText(tensor.shape))  " +
                    "[\(tensor.minimum, specifier: "%.3f"), " +
                    "\(tensor.maximum, specifier: "%.3f")]"
                )
                .font(.system(.caption, design: .monospaced))
            }

            Text("黄色区域为第一版中心裁剪范围")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
        .foregroundStyle(.white)
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(.black.opacity(0.72), in: RoundedRectangle(cornerRadius: 14))
    }

    private func shapeText(_ shape: [Int]) -> String {
        shape.map(String.init).joined(separator: "×")
    }

    private func detectionOverlay(in size: CGSize) -> some View {
        let side = size.width * 0.62
        let origin = CGPoint(
            x: (size.width - side) / 2,
            y: size.height * 0.42 - side / 2
        )
        return ZStack(alignment: .topLeading) {
            RoundedRectangle(cornerRadius: 12)
                .stroke(.yellow, style: .init(lineWidth: 2, dash: [8, 6]))
                .frame(width: side, height: side)
                .position(x: size.width / 2, y: size.height * 0.42)

            ForEach(viewModel.detections) { detection in
                let rect = detection.normalizedRect
                let box = CGRect(
                    x: origin.x + rect.minX * side,
                    y: origin.y + rect.minY * side,
                    width: rect.width * side,
                    height: rect.height * side
                )
                Rectangle()
                    .stroke(.green, lineWidth: 2)
                    .frame(width: box.width, height: box.height)
                    .position(x: box.midX, y: box.midY)
                Text("\(detection.displayName) \(detection.confidence, specifier: "%.2f")")
                    .font(.caption2.bold())
                    .foregroundStyle(.black)
                    .padding(3)
                    .background(.green)
                    .position(x: box.midX, y: max(origin.y + 8, box.minY - 8))
            }
        }
    }
}
