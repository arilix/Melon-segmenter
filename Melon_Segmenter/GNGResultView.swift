import SwiftUI

/// Runs the area-normalized net-density analysis on a segmented melon
/// cutout, then shows the breakdown: segmentation, grayscale and blur once,
/// then binary data mask, pruned GNG graph and metrics twice: once for a net
/// lighter than the skin ("light") and once for a net darker than the skin
/// ("dark"). Both run on every photo, independently; neither is a setting and
/// the results are never merged. Mirrors `SegmentationView`'s self-contained
/// async-stage pattern.
struct GNGResultView: View {
    let originalImage: UIImage
    let segmentedImage: UIImage
    var onUpload: ([PolarityUpload]) -> Void
    var onRetake: () -> Void

    @AppStorage("melon.edgeThicknessScale") private var edgeThickness = 1.0
    @AppStorage("melon.dataThickness") private var dataThickness = 0.0

    @State private var isAnalyzing = true
    @State private var errorMessage: String?
    @State private var states = [PolarityState(invert: true), PolarityState(invert: false)]
    @State private var selectedPanel: Int? = 5

    /// One polarity's analysis output and its rendered panels.
    private struct PolarityState {
        let invert: Bool
        var metrics: NetDensityMetrics?
        var visualization: NetDensityVisualization?
        var error: String?
        var gngOverlay: UIImage?
        var binaryImage: UIImage?

        var ok: Bool { metrics != nil && visualization != nil }
        var title: String { invert ? "Light net (lighter than skin)" : "Dark net (darker than skin)" }
    }

    /// Segmentation, grayscale and blur do not depend on the polarity.
    private var shared: NetDensityVisualization? {
        states.first(where: { $0.ok })?.visualization
    }

    private let columns = [
        GridItem(.flexible(), spacing: 8),
        GridItem(.flexible(), spacing: 8),
        GridItem(.flexible(), spacing: 8),
    ]

    var body: some View {
        VStack(spacing: 12) {
            if isAnalyzing {
                Spacer()
                ProgressView()
                    .tint(MelonTheme.accentTeal)
                    .scaleEffect(1.6)
                Text("Analyzing net density…")
                    .font(.headline)
                    .foregroundStyle(.white.opacity(0.85))
                    .multilineTextAlignment(.center)
                Spacer()
            } else if let errorMessage {
                Spacer()
                Image(systemName: "exclamationmark.triangle.fill")
                    .font(.system(size: 56))
                    .foregroundStyle(.orange)
                Text(errorMessage)
                    .font(.subheadline)
                    .foregroundStyle(.white.opacity(0.7))
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, 12)
                Spacer()
                Button {
                    onRetake()
                } label: {
                    Label("Back", systemImage: "chevron.left")
                }
                .buttonStyle(MelonSecondaryButtonStyle())
            } else if let shared {
                ScrollView {
                    LazyVGrid(columns: columns, spacing: 10) {
                        imagePanel(number: 1, title: "Segmentation", image: shared.segmentation)
                        imagePanel(number: 2, title: "Grayscale", image: shared.grayscale)
                        imagePanel(number: 3, title: "Gaussian blur", image: shared.blur)
                    }
                    .padding(.vertical, 4)

                    ForEach(states.indices, id: \.self) { i in
                        polaritySection(states[i])
                    }

                    thicknessControl
                        .padding(.top, 8)
                }
                .layoutPriority(1)

                HStack(spacing: 12) {
                    Button {
                        onRetake()
                    } label: {
                        Label("Back", systemImage: "chevron.left")
                    }
                    .buttonStyle(MelonSecondaryButtonStyle())

                    Button {
                        onUpload(uploadItems())
                    } label: {
                        Label("Upload All", systemImage: "icloud.and.arrow.up.fill")
                    }
                    .buttonStyle(MelonPrimaryButtonStyle())
                }
            }
        }
        .padding(.bottom, 8)
        .task {
            await runAnalysis()
        }
    }

    @ViewBuilder
    private func polaritySection(_ state: PolarityState) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(state.title)
                .font(.subheadline.bold())
                .foregroundStyle(MelonTheme.accentTeal)
                .padding(.top, 12)
            if let metrics = state.metrics, let visualization = state.visualization {
                LazyVGrid(columns: columns, spacing: 10) {
                    imagePanel(number: 4, title: "Binary = graph data", image: state.binaryImage ?? visualization.binary)
                    imagePanel(number: 5, title: "GNG (pruned)", image: state.gngOverlay ?? visualization.graphBase)
                    metricsPanel(metrics)
                }
            } else {
                Text(state.error ?? "No result.")
                    .font(.caption)
                    .foregroundStyle(.white.opacity(0.6))
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func uploadItems() -> [PolarityUpload] {
        states.compactMap { state in
            guard let metrics = state.metrics, let visualization = state.visualization else { return nil }
            return PolarityUpload(
                invert: state.invert,
                metrics: metrics,
                overlay: state.gngOverlay ?? visualization.graphBase
            )
        }
    }

    private func imagePanel(number: Int, title: String, image: UIImage) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text("\(number) \(title)")
                .font(.system(size: 10, weight: .semibold))
                .foregroundStyle(.white.opacity(0.7))
                .lineLimit(1)
                .minimumScaleFactor(0.8)
            Image(uiImage: image)
                .resizable()
                .scaledToFit()
                .frame(maxWidth: .infinity)
                .aspectRatio(1, contentMode: .fit)
                .background(Color.black.opacity(0.25))
                .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .stroke(MelonTheme.accentTeal, lineWidth: selectedPanel == number ? 2.5 : 0)
                )
                .contentShape(Rectangle())
                .onTapGesture { selectedPanel = number }
        }
    }

    /// Slider for whichever panel is selected. Only panels 4 (net pixels) and
    /// 5 (graph edges) have a thickness; the others just show a hint.
    @ViewBuilder
    private var thicknessControl: some View {
        VStack(alignment: .leading, spacing: 6) {
            if selectedPanel == 5 {
                Text("Panel 5 – edge thickness: \(String(format: "%.1f", edgeThickness))×")
                    .font(.caption)
                    .foregroundStyle(.white.opacity(0.8))
                Slider(value: $edgeThickness, in: 0.3...4.0)
                    .tint(MelonTheme.accentTeal)
                    .onChange(of: edgeThickness) { _, _ in redrawOverlay() }
            } else if selectedPanel == 4 {
                Text("Panel 4 – net pixel thickness: \(Int(dataThickness)) px")
                    .font(.caption)
                    .foregroundStyle(.white.opacity(0.8))
                Slider(value: $dataThickness, in: 0...6, step: 1)
                    .tint(MelonTheme.accentTeal)
                    .onChange(of: dataThickness) { _, _ in redrawBinary() }
                Text("Display only – the metrics are not affected.")
                    .font(.caption2)
                    .foregroundStyle(.white.opacity(0.5))
            } else {
                Text("Tap panel 4 or 5 to adjust its thickness.")
                    .font(.caption)
                    .foregroundStyle(.white.opacity(0.6))
            }
        }
        .padding(10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.white.opacity(0.06), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
    }

    private func metricsPanel(_ metrics: NetDensityMetrics) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            Text("6 Metrics")
                .font(.system(size: 10, weight: .semibold))
                .foregroundStyle(.white.opacity(0.7))

            VStack(alignment: .leading, spacing: 4) {
                densityRow(label: "Branch density", value: metrics.branchDensity)
                densityRow(label: "Length density", value: metrics.lengthDensity)

                Divider().background(Color.white.opacity(0.15))

                Text("Data: \(polarityLabel(metrics)) (\(String(format: "%.1f", metrics.dataFractionOfROI * 100))% of ROI)")
                Text("Stroke width \(String(format: "%.1f", metrics.strokeWidthPx))px, diameter \(Int(metrics.dEq))px")
                Text("Color Lab: \(String(format: "%.1f", metrics.meanL)) / \(String(format: "%.1f", metrics.meanA)) / \(String(format: "%.1f", metrics.meanB))")
                Text("GNG: \(metrics.nodeCount) nodes, \(metrics.prunedEdgeCount) pruned edges")
            }
            .font(.system(size: 10))
            .foregroundStyle(.white.opacity(0.75))
        }
        .frame(maxWidth: .infinity, minHeight: 0, alignment: .topLeading)
        .padding(8)
        .aspectRatio(1, contentMode: .fit)
        .background(Color.white.opacity(0.06), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
    }

    private func densityRow(label: String, value: Double) -> some View {
        HStack {
            Text(label)
                .foregroundStyle(.white.opacity(0.75))
            Spacer()
            Text(String(format: "%.2f", value))
                .bold()
                .foregroundStyle(MelonTheme.accentTeal)
        }
        .font(.system(size: 11))
    }

    private func polarityLabel(_ metrics: NetDensityMetrics) -> String {
        metrics.invertPolarity ? "net lighter than skin" : "net darker than skin"
    }

    private func runAnalysis() async {
        isAnalyzing = true
        errorMessage = nil

        // Both polarities run on every photo, independently.
        async let light = analyze(invert: true)
        async let dark = analyze(invert: false)
        let outcomes = await [light, dark]

        var next = [PolarityState(invert: true), PolarityState(invert: false)]
        for (i, outcome) in outcomes.enumerated() {
            switch outcome {
            case .success(let result):
                next[i].metrics = result.metrics
                next[i].visualization = result.visualization
            case .failure(let error):
                next[i].error = error.localizedDescription
            }
        }
        states = next

        if states.allSatisfy({ !$0.ok }) {
            errorMessage = states
                .map { "\($0.title): \($0.error ?? "analysis failed")" }
                .joined(separator: "\n")
        } else {
            redrawOverlay()
            redrawBinary()
        }
        isAnalyzing = false
    }

    private func analyze(invert: Bool) async -> Result<(metrics: NetDensityMetrics, visualization: NetDensityVisualization), Error> {
        do {
            return .success(try await NetDensityAnalyzer.analyze(segmentedImage: segmentedImage, invertPolarity: invert))
        } catch {
            return .failure(error)
        }
    }

    private func redrawOverlay() {
        for i in states.indices {
            guard let visualization = states[i].visualization else { continue }
            states[i].gngOverlay = NetDensityAnalyzer.renderGNGOverlay(visualization, thickness: CGFloat(edgeThickness))
        }
    }

    private func redrawBinary() {
        for i in states.indices {
            guard let visualization = states[i].visualization else { continue }
            states[i].binaryImage = NetDensityAnalyzer.renderBinary(visualization, radius: Int(dataThickness))
        }
    }
}
