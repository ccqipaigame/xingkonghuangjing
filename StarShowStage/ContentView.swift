import SwiftUI

struct ContentView: View {
    @StateObject private var viewModel = RecognitionViewModel()
    @State private var showCalibration = false

    var body: some View {
        ZStack {
            CameraPreview(session: viewModel.camera.session)
                .ignoresSafeArea()

            GeometryReader { proxy in detectionOverlay(in: proxy.size) }
            .allowsHitTesting(false)

            VStack(spacing: 12) {
                HStack {
                    Spacer()
                    Button {
                        showCalibration.toggle()
                    } label: {
                        Image(systemName: "slider.horizontal.3")
                            .font(.title2)
                            .padding(10)
                            .background(.black.opacity(0.6), in: Circle())
                            .foregroundStyle(.white)
                    }
                }
                if showCalibration { calibrationPanel }
                Spacer()
                diagnostics
            }
            .padding()
        }
        .onAppear { viewModel.start() }
        .onDisappear { viewModel.stop() }
    }

    private var calibrationPanel: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("实时校准").font(.headline)

            slider("置信度", value: $viewModel.settings.scoreThreshold,
                   range: 0.05...0.90, format: "%.2f")
            slider("NMS IoU", value: $viewModel.settings.iouThreshold,
                   range: 0.20...0.80, format: "%.2f")
            slider("scaleXY", value: $viewModel.settings.scaleXY,
                   range: 1.00...1.30, format: "%.2f")

            VStack(alignment: .leading, spacing: 2) {
                Text("弹洗方向")
                Picker("弹洗方向", selection: $viewModel.settings.inputRotation) {
                    ForEach(InputRotation.allCases) { rotation in
                        Text(rotation.label).tag(rotation)
                    }
                }
                .pickerStyle(.segmented)
            }

            Toggle("细格 anchor 用 [0,1,2]",
                   isOn: $viewModel.settings.useZeroBasedFineMask)

            Stepper(
                "推理间隔：每 \(viewModel.settings.frameStride) 帧",
                value: $viewModel.settings.frameStride,
                in: 1...10
            )

            Stepper(
                "确认帧数：\(viewModel.settings.requiredHits)",
                value: $viewModel.settings.requiredHits,
                in: 1...3
            )

            slider("直接记录置信度", value: $viewModel.settings.instantScore,
                   range: 0.30...0.99, format: "%.2f")

            Toggle("高速快门（减少拖影）",
                   isOn: $viewModel.settings.fastShutter)

            Button("恢复默认值") { viewModel.settings = DecoderSettings() }
                .buttonStyle(.bordered)
        }
        .font(.subheadline)
        .foregroundStyle(.white)
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(.black.opacity(0.72), in: RoundedRectangle(cornerRadius: 14))
    }

    private func slider(
        _ title: String,
        value: Binding<Double>,
        range: ClosedRange<Double>,
        format: String
    ) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text("\(title)：\(String(format: format, value.wrappedValue))")
            Slider(value: value, in: range)
        }
    }

    private var diagnostics: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text(viewModel.status).font(.headline)
                Spacer()
                Text("\(viewModel.sequence.count)/54")
                    .font(.system(.headline, design: .monospaced))
            }

            sequenceStrip
            controlButtons

            Text("原始输出（调试）")
                .font(.caption).foregroundStyle(.secondary)
            Text(viewModel.rawText)
                .font(.system(.caption2, design: .monospaced))
                .foregroundStyle(.yellow)

            Text(tensorStatus)
                .font(.caption)
                .foregroundStyle(.secondary)
        }
        .foregroundStyle(.white)
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(.black.opacity(0.72), in: RoundedRectangle(cornerRadius: 14))
    }

    private var sequenceStrip: some View {
        ScrollView(.horizontal, showsIndicators: true) {
            HStack(spacing: 8) {
                if viewModel.sequence.isEmpty {
                    Text("识别到的牌会依次出现在这里")
                        .foregroundStyle(.secondary)
                }
                ForEach(Array(viewModel.sequence.enumerated()), id: \.element.id) { item in
                    VStack(spacing: 2) {
                        Text("\(item.offset + 1)").font(.caption2)
                        Text(item.element.displayName).font(.headline)
                        Text(String(format: "%.2f", item.element.confidence))
                            .font(.caption2)
                    }
                    .padding(.horizontal, 10)
                    .padding(.vertical, 5)
                    .background(.white.opacity(0.16), in: RoundedRectangle(cornerRadius: 8))
                }
            }
        }
        .frame(height: 62)
    }

    private var controlButtons: some View {
        HStack {
            Button(viewModel.isPaused ? "继续" : "暂停") { viewModel.togglePause() }
            Button("撤销") { viewModel.undoLastCard() }
                .disabled(viewModel.sequence.isEmpty)
            Button("反转") { viewModel.reverseSequence() }
                .disabled(viewModel.sequence.count < 2)
            Button("清空", role: .destructive) { viewModel.clearSequence() }
                .disabled(viewModel.sequence.isEmpty)
        }
        .buttonStyle(.bordered)
    }

    private var tensorStatus: String {
        viewModel.summaries.map {
            "\($0.name):\(shapeText($0.shape))"
        }.joined(separator: "  ")
    }

    private func shapeText(_ shape: [Int]) -> String {
        shape.map(String.init).joined(separator: "×")
    }

    /// Map a detection rect from rotated model space back to the upright ROI
    /// for overlay, using the inverse of the applied input rotation.
    private func displayRect(_ rect: CGRect, rotation: InputRotation) -> CGRect {
        switch rotation {
        case .none:
            return rect
        case .cw90:
            return mapRect(rect) { CGPoint(x: $0.y, y: 1 - $0.x) }
        case .rot180:
            return mapRect(rect) { CGPoint(x: 1 - $0.x, y: 1 - $0.y) }
        case .cw270:
            return mapRect(rect) { CGPoint(x: 1 - $0.y, y: $0.x) }
        }
    }

    private func mapRect(_ rect: CGRect, _ transform: (CGPoint) -> CGPoint) -> CGRect {
        let a = transform(CGPoint(x: rect.minX, y: rect.minY))
        let b = transform(CGPoint(x: rect.maxX, y: rect.maxY))
        return CGRect(
            x: min(a.x, b.x),
            y: min(a.y, b.y),
            width: abs(b.x - a.x),
            height: abs(b.y - a.y)
        )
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
                let rect = displayRect(
                    detection.normalizedRect,
                    rotation: viewModel.settings.inputRotation
                )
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
