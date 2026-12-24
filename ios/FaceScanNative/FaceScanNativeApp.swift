import SwiftUI
import Combine
import UniformTypeIdentifiers

@main
struct FaceScanNativeApp: App {
    var body: some Scene {
        WindowGroup {
            TabView {
                FaceScanHome().tabItem { Label("Motion",systemImage:"faceid") }
                DepthLabView().tabItem { Label("Depth lab",systemImage:"scope") }
            }.tint(Color(red:0.09,green:0.09,blue:0.085))
        }
    }
}

struct ResearchDocument: FileDocument {
    static var plyType: UTType { UTType(filenameExtension:"ply") ?? UTType(exportedAs:"com.onwhite.facescan.ply",conformingTo:.plainText) }
    static var readableContentTypes: [UTType] { [.json, .plainText, plyType] }
    var data: Data
    init(data: Data = Data()) { self.data = data }
    init(configuration: ReadConfiguration) throws {
        guard let contents = configuration.file.regularFileContents else { throw CocoaError(.fileReadCorruptFile) }
        data = contents
    }
    func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper { .init(regularFileWithContents: data) }
}

struct FaceScanHome: View {
    @StateObject private var store = CaptureStore()
    @Environment(\.scenePhase) private var scenePhase
    @State private var exportDocument: ResearchDocument?
    @State private var exportType: UTType = .json
    @State private var exportFilename = "facescan-native"
    @State private var exporting = false
    @State private var exportStatus = ""
    @State private var confirmClear = false
    @State private var displayPose: FacialPose = .rest
    @State private var magnitudeMap = true
    private let tick = Timer.publish(every: 0.25, on: .main, in: .common).autoconnect()

    private let surface = Color(red: 0.95, green: 0.945, blue: 0.925)
    private let ink = Color(red: 0.09, green: 0.09, blue: 0.085)
    private let accent = Color(red: 0.67, green: 0.23, blue: 0.13)

    private var analysis: PoseAnalysis { PoseAnalysis(pose: displayPose, captures: store.captures) }
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 15) {
                header
                Text("Facial movement study")
                    .font(.system(size: 34, weight: .bold)).tracking(-1.6)
                    .accessibilityAddTraits(.isHeader)
                Text("Native 3D mesh research")
                    .font(.subheadline).foregroundStyle(.secondary)
                Text("Synthetic or non-patient research only. ARKit outputs estimated face-model geometry, not calibrated clinical measurements or injection guidance.")
                    .font(.footnote).foregroundStyle(ink)
                    .padding(12).frame(maxWidth: .infinity, alignment: .leading)
                    .background(Color.white.opacity(0.65), in: RoundedRectangle(cornerRadius: 9))
                cameraCard
                captureCard
                analysisCard
                exportCard
                Text("The app does not retain camera photos, send measurements over the network, or identify people. Exported meshes may be sensitive. Store reports privately. No clinical diagnosis, eligibility or treatment-planning use.")
                    .font(.footnote).foregroundStyle(.secondary).padding(.top, 4)
            }
            .padding(17)
        }
        .background(surface.ignoresSafeArea())
        .foregroundStyle(ink)
        .preferredColorScheme(.light)
        .onReceive(tick) { _ in store.refreshFreshness() }
        .onDisappear { store.stop(message: "Motion camera stopped. Export and clear before restarting if scans exist.") }
        .onChange(of: scenePhase) { phase in
            if phase == .background { store.stop(message: "Camera paused in background. Export and clear before restarting if scans exist.") }
        }
        .onChange(of: store.pose) { displayPose = $0 }
        .onChange(of: store.recordCount) { _ in displayPose = store.pose }
        .confirmationDialog("Clear this research session?", isPresented: $confirmClear, titleVisibility: .visible) {
            Button("Clear session", role: .destructive) { store.clear(); displayPose = .rest; exportStatus = "" }
            Button("Cancel", role: .cancel) {}
        } message: { Text("Unexported measurements will be removed from memory.") }
        .fileExporter(isPresented: $exporting, document: exportDocument, contentType: exportType, defaultFilename: exportFilename) { result in
            switch result {
            case .success: exportStatus = "Exported to the location you selected."
            case .failure(let error): exportStatus = "Export failed: \(error.localizedDescription)"
            }
        }
    }

    private var header: some View {
        VStack(spacing: 10) {
            HStack {
                Text("ON WHITE").font(.system(size: 36, weight: .black)).tracking(-3)
                Spacer()
                Text("FACESCAN\nNATIVE / 03").font(.caption2.weight(.heavy)).tracking(1)
                    .multilineTextAlignment(.trailing)
            }
            Rectangle().fill(ink).frame(height: 1)
        }
    }
    private func card<Content: View>(@ViewBuilder _ content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 11, content: content)
            .padding(16).frame(maxWidth: .infinity, alignment: .leading)
            .background(Color.white, in: RoundedRectangle(cornerRadius: 16))
            .overlay(RoundedRectangle(cornerRadius: 16).strokeBorder(Color.black.opacity(0.08)))
    }
    private func primary(_ title: String, disabled: Bool = false, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title).font(.subheadline.weight(.semibold)).frame(maxWidth: .infinity).padding(.vertical, 12)
                .foregroundStyle(Color.white)
                .background(ink, in: RoundedRectangle(cornerRadius: 8))
                .opacity(disabled ? 0.38 : 1)
        }.buttonStyle(.plain).disabled(disabled)
    }
    private func secondary(_ title: String, disabled: Bool = false, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title).font(.subheadline.weight(.semibold)).frame(maxWidth:.infinity).padding(.vertical,12)
                .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(Color.black.opacity(0.18)))
                .opacity(disabled ? 0.35 : 1)
        }.buttonStyle(.plain).disabled(disabled)
    }
    private var cameraCard: some View {
        card {
            Text("Live face mesh").font(.title3.weight(.bold)).accessibilityAddTraits(.isHeader)
            Text(store.supported ? (store.trueDepthAvailable ? "ARKit supported · TrueDepth hardware detected" : "ARKit supported · TrueDepth hardware not detected") : "ARKit face tracking not supported on this device")
                .font(.footnote).foregroundStyle(.secondary)
            ZStack {
                RoundedRectangle(cornerRadius: 11).fill(Color(red: 0.11, green: 0.13, blue: 0.12))
                if store.active {
                    FaceCameraView(store: store)
                        .clipShape(RoundedRectangle(cornerRadius: 11))
                        .accessibilityLabel("Front camera with live ARKit mesh")
                } else {
                    VStack(spacing: 11) {
                        Image(systemName: "faceid").font(.system(size: 45, weight: .light))
                        Text(store.demoMode ? "Synthetic session loaded" : "Camera is off").font(.headline)
                        Text("No images stored").font(.caption)
                    }.foregroundStyle(.white.opacity(0.85))
                }
            }.aspectRatio(4/3, contentMode: .fit)
            HStack(spacing: 8) {
                primary(store.starting ? "Starting…" : "Start camera", disabled: store.active || store.starting || !store.supported || store.demoMode || !store.captures.isEmpty) { store.start() }
                secondary("Stop", disabled: !store.active && !store.starting) { store.stop() }
            }
            Text(store.status).font(.footnote).foregroundStyle(.secondary)
                .accessibilityLabel("Camera status: \(store.status)")
            Text("Only one participant in frame. Once a session stops or loses its tracking anchor, export and clear before starting a new one.")
                .font(.caption).foregroundStyle(.secondary)
            if !store.active && !store.starting && store.captures.isEmpty {
                secondary("Try synthetic demo") { store.loadDemo() }
            }
        }
    }
    private var captureCard: some View {
        card {
            HStack(alignment: .firstTextBaseline) {
                Text("Capture protocol").font(.title3.weight(.bold)).accessibilityAddTraits(.isHeader)
                Spacer()
                Text("\(store.progress) of \(store.studyProgress.requiredCaptures)").font(.caption.weight(.semibold)).monospacedDigit()
            }
            ProgressView(value: Double(store.progress), total: Double(store.studyProgress.requiredCaptures)).tint(ink)
            Text(store.studyProgress.complete ? "Capture protocol complete — not clinical validation." : store.studyProgress.neutralReady ? "Complete three separate scans of each remaining expression." : "Complete 3 separate rest scans before moving to expressions.")
                .font(.caption).foregroundStyle(.secondary)
            LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 8) {
                ForEach(FacialPose.allCases) { p in
                    let available = store.canChoose(p)
                    let done = store.count(for: p) >= StudyProgress.targetRepeats
                    Button {
                        store.choose(p); displayPose = p
                    } label: {
                        VStack(alignment: .leading, spacing: 5) {
                            HStack {
                                Text(p.rawValue).font(.caption.weight(.semibold))
                                Spacer()
                                if done { Image(systemName: "checkmark.circle.fill").font(.caption) }
                                else if store.pose == p { Image(systemName: "circle.inset.filled").font(.caption) }
                            }
                            Text("\(store.count(for: p)) / 3").font(.system(size: 23, weight: .bold)).monospacedDigit()
                            HStack(spacing: 3) {
                                ForEach(0..<3) { i in Capsule().fill(i < store.count(for: p) ? ink : Color.black.opacity(0.12)).frame(height: 4) }
                            }
                        }.padding(12)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .background(surface, in: RoundedRectangle(cornerRadius: 8))
                            .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(store.pose == p ? ink : .clear, lineWidth: 1.6))
                            .opacity(available || done ? 1 : 0.42)
                    }.buttonStyle(.plain).disabled(!available)
                        .accessibilityLabel("\(p.rawValue), \(store.count(for: p)) of 3")
                }
            }
            if store.studyProgress.complete {
                Text("All planned scans recorded. Select an expression in analysis below or export your results.")
                    .font(.subheadline)
            } else if store.needsRepeatPreparation {
                Text("Relax your face completely. When ready, prepare the next capture: \(store.pose.rawValue).")
                    .font(.subheadline.weight(.semibold))
                primary("I relaxed — prepare next scan", disabled: !store.active) { store.prepareNextRepeat() }
                Text("This is an operator confirmation, not automated verification of a new expression.")
                    .font(.caption).foregroundStyle(.secondary)
            } else {
                Text(store.pose.instruction).font(.subheadline)
            }
            if let candidate = store.candidate {
                HStack {
                    Text(candidate.stable ? "Stable window ready" : candidate.ready ? "Hold steady" : "Collecting frames").font(.caption.weight(.bold))
                    Spacer()
                    Text("\(candidate.quality.frames) frames").font(.caption.monospacedDigit())
                }
                ProgressView(value: min(1, min(Double(candidate.quality.frames)/Double(StableWindow.minFrames), candidate.quality.windowDurationMs/600)))
                    .tint(ink)
                HStack(spacing: 8) {
                    metric("Mesh jitter", MeshMath.format(candidate.quality.vertexJitterModelMM)+" mm*")
                    metric("Range variation", MeshMath.format(candidate.quality.estimatedDistanceVariationPercent, digits: 1)+"%")
                    metric("Rotation drift", MeshMath.format(candidate.quality.rotationDriftDegrees, digits: 1)+"°")
                }
            } else if !store.needsRepeatPreparation && !store.studyProgress.complete {
                Text(store.active ? "Waiting for a new stable frame window." : "Start the camera to collect fresh frames.").font(.caption).foregroundStyle(.secondary)
            }
            if !store.studyProgress.complete && !store.needsRepeatPreparation {
                primary("Record \(store.pose.rawValue) scan", disabled: !store.canRecord) { store.record() }
                secondary(store.armed ? "Cancel auto capture" : "Arm one-shot auto capture", disabled: !store.canArm) { store.toggleAuto() }
            }
            Text(store.armed ? "Armed — records once when a stable window is available." : "Return to neutral between repeats. *Model-coordinate millimeters are not clinically calibrated distances.")
                .font(.caption).foregroundStyle(.secondary)
        }
    }
    private func metric(_ title: String, _ value: String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title).font(.caption2).foregroundStyle(.secondary).lineLimit(2)
            Text(value).font(.subheadline.weight(.semibold)).monospacedDigit().minimumScaleFactor(0.75)
        }
        .frame(maxWidth: .infinity, alignment: .leading).padding(9)
        .background(surface, in: RoundedRectangle(cornerRadius: 7))
    }
    private var analysisCard: some View {
        card {
            Text("3D movement analysis").font(.title3.weight(.bold)).accessibilityAddTraits(.isHeader)
            Picker("Expression", selection: $displayPose) {
                ForEach(FacialPose.allCases) { p in Text(p.rawValue).tag(p) }
            }.pickerStyle(.segmented)
            if store.demoMode {
                Text("SYNTHETIC DEMO — simulated values only").font(.caption.weight(.bold)).foregroundStyle(accent)
            }
            Text("\(analysis.count) selected captures · \(analysis.neutralCount) neutral captures").font(.caption).foregroundStyle(.secondary)
            if displayPose == .rest && analysis.count > 0 {
                Text("Rest is compared with its own mean: displacement is zero by definition. Repeat scatter is the useful consistency measure.")
                    .font(.caption).foregroundStyle(.secondary)
            }
            if !store.studyProgress.complete {
                Text("Incomplete protocol — interpret available results as preliminary.")
                    .font(.caption.weight(.semibold)).foregroundStyle(accent)
            }
            if let neutral = analysis.neutralMesh, let expression = analysis.expressionMesh,
               let displacement = analysis.displacementModelMM {
                Toggle("Show movement magnitude", isOn: $magnitudeMap).font(.subheadline).tint(ink)
                MeshMap(neutral: neutral, expression: expression, indices: store.topology, displacement: displacement, magnitude: magnitudeMap)
                    .aspectRatio(5/4, contentMode: .fit)
                    .background(surface, in: RoundedRectangle(cornerRadius: 9))
                    .accessibilityLabel("Projected view of estimated 3D model vertex movement")
                Text(magnitudeMap ? "Larger, darker points indicate higher relative displacement (0 to \(MeshMath.format(analysis.peakDisplacement)) model mm)." : "Gray: neutral mean mesh. Terracotta: selected mean mesh.")
                    .font(.caption).foregroundStyle(.secondary)
                HStack(spacing: 8) {
                    metric("Mean displacement", MeshMath.format(analysis.meanDisplacement)+" mm*")
                    metric("Peak displacement", MeshMath.format(analysis.peakDisplacement)+" mm*")
                }
                HStack(spacing: 8) {
                    metric("Repeat scatter (RMS)", MeshMath.format(analysis.repeatScatter)+" mm*")
                    metric("Frame jitter (mean)", MeshMath.format(analysis.meanIntraCaptureJitter)+" mm*")
                }
                if !analysis.meanCoefficients.isEmpty {
                    DisclosureGroup("Selected expression coefficients") {
                        ForEach(["browInnerUp","browOuterUpLeft","browOuterUpRight","browDownLeft","browDownRight","mouthSmileLeft","mouthSmileRight","jawOpen"], id: \.self) { key in
                            if let value = analysis.meanCoefficients[key] {
                                HStack {
                                    Text(key).font(.caption)
                                    Spacer()
                                    Text(MeshMath.format(value,digits:3)).font(.caption.monospacedDigit())
                                }.padding(.vertical,2)
                            }
                        }
                    }.font(.subheadline)
                }
            } else {
                Text("Record neutral and the selected expression to compare the corresponding estimated 3D vertices.")
                    .font(.subheadline).foregroundStyle(.secondary).padding(.vertical, 14)
            }
            Text("Displays 3D vertex differences in a 2D projection. RMS scatter describes internal consistency, not clinical accuracy. Model coefficients are not muscle force. *Distances are ARKit model units converted to mm.")
                .font(.caption).foregroundStyle(.secondary)
        }
    }
    private var exportCard: some View {
        card {
            Text("Research report").font(.title3.weight(.bold)).accessibilityAddTraits(.isHeader)
            Text("FaceScan Native uses a separate ARKit JSON schema from the browser application. 2D and 3D model coordinates cannot be directly combined.")
                .font(.caption).foregroundStyle(.secondary)
            HStack(spacing:8) {
                primary("Export JSON", disabled: store.captures.isEmpty) { exportJSON() }
                secondary("Export summary", disabled: store.captures.isEmpty) { exportSummary() }
            }
            secondary("Clear session", disabled: store.captures.isEmpty) { confirmClear = true }
            if !exportStatus.isEmpty { Text(exportStatus).font(.caption).foregroundStyle(.secondary) }
        }
    }
    private func exportJSON() {
        do {
            let encoder = JSONEncoder(); encoder.outputFormatting = [.prettyPrinted, .sortedKeys]; encoder.dateEncodingStrategy = .iso8601
            let data = try encoder.encode(store.report())
            exportDocument = ResearchDocument(data: data); exportType = .json
            exportFilename = store.demoMode ? "facescan-native-synthetic.json" : "facescan-native-research.json"
            exporting = true
        } catch { exportStatus = "Unable to prepare report: \(error.localizedDescription)" }
    }
    private func exportSummary() {
        var lines = ["ON WHITE / FaceScan Native research summary",
                     store.demoMode ? "SYNTHETIC DEMO — simulated values only" : "ARKit estimated 3D mesh study",
                     "Non-patient research only. Not calibrated for clinical measurement or treatment.",
                     "Distances are model-coordinate mm. Coefficients do not measure muscle force.",
                     "Total captures: \(store.recordCount)",
                     "Protocol: \(store.studyProgress.complete ? "COMPLETE" : "INCOMPLETE") (\(store.progress)/\(store.studyProgress.requiredCaptures) planned captures)",
                     "Counts alone do not prove repeat independence, physical accuracy, or clinical validity.",
                     "Rest displacement compares the rest mean with itself; zero by definition. Repeat scatter is unavailable with fewer than two captures.", ""]
        if !store.studyProgress.complete {
            for p in FacialPose.allCases {
                let missing = store.studyProgress.missingCounts[p.rawValue] ?? 0
                if missing > 0 { lines.append("Missing \(p.rawValue): \(missing)") }
            }
            lines.append("")
        }
        for p in FacialPose.allCases {
            let a = PoseAnalysis(pose:p,captures:store.captures)
            lines += [p.rawValue + " (n=\(a.count); neutral n=\(a.neutralCount))",
                      "Mean displacement: \(MeshMath.format(a.meanDisplacement)) model mm",
                      "Peak displacement: \(MeshMath.format(a.peakDisplacement)) model mm",
                      "Repeat scatter (RMS): \(MeshMath.format(a.repeatScatter)) model mm",
                      "Mean frame jitter: \(MeshMath.format(a.meanIntraCaptureJitter)) model mm", ""]
        }
        exportDocument = ResearchDocument(data: Data(lines.joined(separator:"\n").utf8)); exportType = .plainText
        exportFilename = store.demoMode ? "facescan-native-synthetic-summary.txt" : "facescan-native-research-summary.txt"
        exporting = true
    }
}

struct MeshMap: View {
    let neutral: [MeshPoint]
    let expression: [MeshPoint]
    let indices: [Int]
    let displacement: [Double]
    let magnitude: Bool
    var body: some View {
        Canvas { context, size in
            guard !neutral.isEmpty, neutral.count == expression.count, expression.count == displacement.count,
                  MeshMath.validTopology(neutral, indices) else { return }
            let all = neutral + expression
            guard let minX = all.map(\.x).min(), let maxX = all.map(\.x).max(),
                  let minY = all.map(\.y).min(), let maxY = all.map(\.y).max() else { return }
            let spanX = max(maxX-minX,0.001), spanY = max(maxY-minY,0.001)
            let scale = min(Double(size.width)*0.82/spanX, Double(size.height)*0.82/spanY)
            let midX = (minX+maxX)/2, midY = (minY+maxY)/2
            func project(_ point: MeshPoint) -> CGPoint {
                CGPoint(x: size.width/2 + CGFloat((point.x-midX)*scale),
                        y: size.height/2 - CGFloat((point.y-midY)*scale))
            }
            func paths(_ vertices: [MeshPoint]) -> Path {
                var p = Path()
                for i in stride(from:0,to:indices.count,by:3) {
                    p.move(to: project(vertices[indices[i]]))
                    p.addLine(to: project(vertices[indices[i+1]]))
                    p.addLine(to: project(vertices[indices[i+2]]))
                    p.closeSubpath()
                }
                return p
            }
            let accent = Color(red:0.67,green:0.23,blue:0.13)
            context.stroke(paths(neutral), with:.color(.gray.opacity(0.45)), lineWidth:0.3)
            if magnitude {
                let maxValue = displacement.max() ?? 0
                for i in expression.indices {
                    let amount = maxValue > 0 ? displacement[i]/maxValue : 0
                    let radius = CGFloat(0.7+2.2*amount)
                    let p = project(expression[i])
                    context.fill(Path(ellipseIn:CGRect(x:p.x-radius,y:p.y-radius,width:radius*2,height:radius*2)),
                                 with:.color(accent.opacity(0.20+0.75*amount)))
                }
            } else {
                context.stroke(paths(expression),with:.color(accent.opacity(0.75)),lineWidth:0.4)
            }
        }
    }
}
