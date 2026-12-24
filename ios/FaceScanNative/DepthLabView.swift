import SwiftUI
import UniformTypeIdentifiers
import Combine

struct DepthLabView: View {
    @StateObject private var store = DepthLabStore()
    @Environment(\.scenePhase) private var scenePhase
    @State private var viewMode = "saved"
    @State private var first: Int?
    @State private var second: Int?
    @State private var pickingFirst = true
    @State private var known = "20"
    @State private var referenceMessage = ""
    @State private var yaw = 0.0
    @State private var exportDocument: ResearchDocument?
    @State private var exportType: UTType = .json
    @State private var exportFilename = ""
    @State private var exporting = false
    @State private var exportStatus = ""
    @State private var confirmClear = false
    private let timer = Timer.publish(every:0.25,on:.main,in:.common).autoconnect()
    private let paper = Color(red:0.95,green:0.945,blue:0.925)
    private let ink = Color(red:0.09,green:0.09,blue:0.085)
    private let accent = Color(red:0.67,green:0.23,blue:0.13)

    var body: some View {
        ScrollView {
            VStack(alignment:.leading,spacing:15) {
                HStack {
                    Text("ON WHITE").font(.system(size:36,weight:.black)).tracking(-3)
                    Spacer()
                    Text("FACESCAN\nDEPTH LAB").font(.caption2.weight(.heavy)).tracking(1).multilineTextAlignment(.trailing)
                }
                Rectangle().fill(ink).frame(height:1)
                Text("TrueDepth research").font(.system(size:34,weight:.bold)).tracking(-1.4).accessibilityAddTraits(.isHeader)
                Text("Sensor-derived surface depth").font(.subheadline).foregroundStyle(.secondary)
                Text("For rigid reference objects and non-patient research only. Camera calibration metadata is used for reconstruction; physical accuracy has not been established.")
                    .font(.footnote).padding(12).frame(maxWidth:.infinity,alignment:.leading).background(Color.white,in:RoundedRectangle(cornerRadius:8))
                captureCard
                depthCard
                referenceCard
                if let current = store.current {
                    cloudCard(current)
                    differenceCard(current)
                }
                exportCard
                Text("No RGB images are retained. Depth maps, point clouds and measurements may be sensitive. The app does not transmit them; save reports privately. This lab is not a clinical device, identity verifier, or treatment-planning tool.")
                    .font(.footnote).foregroundStyle(.secondary)
            }.padding(17)
        }
        .background(paper.ignoresSafeArea()).foregroundStyle(ink).preferredColorScheme(.light)
        .onReceive(timer) { _ in store.fresh() }
        .onChange(of:scenePhase) { phase in if phase == .background { store.stop() } }
        .onDisappear { store.stop() }
        .onChange(of:store.selectedID) { _ in first = nil;second = nil;pickingFirst = true;referenceMessage = "" }
        .onChange(of:store.snapshots.count) { count in if count>0 { viewMode = "saved" } }
        .confirmationDialog("Clear depth lab session?",isPresented:$confirmClear,titleVisibility:.visible) {
            Button("Clear snapshots and trials",role:.destructive) { store.clear();first = nil;second = nil;referenceMessage = "";viewMode = "saved" }
            Button("Cancel",role:.cancel) {}
        } message: { Text("Unexported depth measurements will be removed from memory.") }
        .fileExporter(isPresented:$exporting,document:exportDocument,contentType:exportType,defaultFilename:exportFilename) { result in
            switch result {
            case .success: exportStatus = "Exported to the location you selected."
            case .failure(let error): exportStatus = "Export failed: \(error.localizedDescription)"
            }
        }
    }
    private func card<Content:View>(@ViewBuilder _ content:()->Content)->some View {
        VStack(alignment:.leading,spacing:10,content:content)
            .padding(16).frame(maxWidth:.infinity,alignment:.leading)
            .background(Color.white,in:RoundedRectangle(cornerRadius:15))
            .overlay(RoundedRectangle(cornerRadius:15).strokeBorder(Color.black.opacity(0.08)))
    }
    private func button(_ label:String,primary:Bool = false,disabled:Bool = false,action:@escaping()->Void)->some View {
        Button(action:action) {
            Text(label).font(.subheadline.weight(.semibold)).multilineTextAlignment(.center)
                .frame(maxWidth:.infinity).padding(.vertical,12)
                .foregroundStyle(primary ? Color.white:ink)
                .background(primary ? ink:Color.clear,in:RoundedRectangle(cornerRadius:7))
                .overlay(RoundedRectangle(cornerRadius:7).strokeBorder(ink.opacity(primary ? 0:0.16)))
                .opacity(disabled ? 0.4:1)
        }.buttonStyle(.plain).disabled(disabled)
    }
    private func stat(_ name:String,_ value:String)->some View {
        VStack(alignment:.leading,spacing:4) {
            Text(name).font(.caption2).foregroundStyle(.secondary)
            Text(value).font(.subheadline.weight(.semibold)).monospacedDigit().minimumScaleFactor(0.65)
        }.padding(9).frame(maxWidth:.infinity,alignment:.leading).background(paper,in:RoundedRectangle(cornerRadius:7))
    }
    private var captureCard: some View {
        card {
            Text("Depth acquisition").font(.title3.weight(.bold))
            Text(store.available ? "Front TrueDepth hardware detected" : "TrueDepth hardware not available")
                .font(.caption).foregroundStyle(.secondary)
            HStack(spacing:8) {
                button(store.starting ? "Starting…" : "Start depth camera",primary:true,
                       disabled:!store.available || store.active || store.starting || store.demo) { viewMode = "live";store.start() }
                button("Stop",disabled:!store.active && !store.starting) { store.stop();viewMode = "saved" }
            }
            Text(store.status).font(.footnote).foregroundStyle(.secondary)
            if let q = store.candidate?.quality {
                HStack(spacing:8) {
                    stat("Frames",String(q.frames))
                    stat("Valid coverage",MeshMath.format(q.coverage*100,digits:0)+"%")
                    stat("Depth scatter",MeshMath.format(q.temporalScatterMM)+" mm")
                }
                ProgressView(value:min(1,min(Double(q.frames)/Double(DepthWindow.minFrames),q.durationMs/600))).tint(ink)
                Text(store.candidate?.stable == true ? "Stable window ready":"Keep camera and target stationary").font(.caption.weight(.semibold))
            } else { Text("Waiting for stable, calibrated absolute-depth frames.").font(.caption).foregroundStyle(.secondary) }
            button("Record depth snapshot (\(store.snapshots.count)/12)",primary:true,disabled:!store.canCapture) { store.capture() }
            if store.snapshots.isEmpty && !store.active && !store.starting {
                button("Try synthetic reference demo") { store.loadDemo() }
            }
            Text("Samples a central downsampled grid. The stable-window gate is experimental. Mount the camera, keep the target fixed and avoid specular surfaces. Missing depth is never replaced with invented geometry.")
                .font(.caption).foregroundStyle(.secondary)
        }
    }
    private var depthCard: some View {
        card {
            Text("Rectified depth map").font(.title3.weight(.bold))
            if store.demo { Text("SYNTHETIC DEMO — simulated depth").font(.caption.weight(.bold)).foregroundStyle(accent) }
            Picker("Display",selection:$viewMode) {
                Text("Live").tag("live")
                Text("Saved").tag("saved")
            }.pickerStyle(.segmented)
            if viewMode == "live", let frame = store.preview {
                let values = frame.depthsM.map { $0.map { $0*1000 } }
                DepthImage(grid:frame.grid,values:values,first:nil,second:nil,diverging:false,onTap:nil)
                rangeLabel(values)
                Text("Live depth preview · camera axes · millimeters").font(.caption).foregroundStyle(.secondary)
            } else if viewMode == "saved",let current = store.current {
                Picker("Snapshot",selection:$store.selectedID) {
                    ForEach(store.snapshots) { snapshot in
                        let index = store.snapshots.firstIndex(where:{$0.id == snapshot.id}) ?? 0
                        Text("Snapshot \(index+1) — \(snapshot.source)").tag(Optional(snapshot.id))
                    }
                }.pickerStyle(.menu).font(.subheadline)
                let values = current.depthsM.map { $0.map { $0*1000 } }
                DepthImage(grid:current.grid,values:values,first:first,second:second,diverging:false) { cell in
                    if pickingFirst { first = cell;pickingFirst = false }
                    else { second = cell;pickingFirst = true }
                    referenceMessage = ""
                }
                rangeLabel(values)
                Text("Tap two interior patches on the saved map for a known-step reference trial. Dark blank regions contain no valid measurement.")
                    .font(.caption).foregroundStyle(.secondary)
                HStack {
                    stat("Source resolution","\(current.grid.sourceWidth) × \(current.grid.sourceHeight)")
                    stat("Sample grid","\(current.grid.columns) × \(current.grid.rows)")
                }
            } else {
                RoundedRectangle(cornerRadius:8).fill(ink).aspectRatio(4.0/3,contentMode:.fit)
                    .overlay(Text(viewMode == "live" ? "Waiting for depth frames":"Record or load a demo snapshot").font(.subheadline).foregroundStyle(.white).multilineTextAlignment(.center).padding(12))
            }
        }
    }
    private func rangeLabel(_ values:[Double?])->some View {
        let valid = values.compactMap { $0 }
        return HStack {
            Text("Near \(MeshMath.format(valid.min(),digits:1)) mm")
            Spacer()
            Text("Far \(MeshMath.format(valid.max(),digits:1)) mm")
        }.font(.caption.monospacedDigit()).foregroundStyle(.secondary)
    }
    private var referenceCard: some View {
        card {
            Text("Reference-object test").font(.title3.weight(.bold))
            Text("Use a rigid stepped target with two matte surfaces parallel to each other and perpendicular to the camera axis. Independently measure the axial step using a suitable reference instrument; avoid edges. This checks depth separation only, not overall scanner accuracy.")
                .font(.caption).foregroundStyle(.secondary)
            HStack(spacing:8) {
                button(pickingFirst ? "Select A ✓":"Select A",disabled:store.current == nil) { pickingFirst = true;viewMode = "saved" }
                button(!pickingFirst ? "Select B ✓":"Select B",disabled:store.current == nil) { pickingFirst = false;viewMode = "saved" }
            }
            HStack {
                Text("Known step (mm)").font(.subheadline)
                TextField("20",text:$known).keyboardType(.decimalPad).textFieldStyle(.roundedBorder)
            }
            if let capture = store.current,let a = first,let b = second {
                let measured = DepthMath.axialStep(capture,first:a,second:b), expected = Double(known.replacingOccurrences(of:",",with:"."))
                HStack(spacing:8) {
                    stat("Observed step",MeshMath.format(measured)+" mm")
                    stat("Signed error",MeshMath.format(measured.flatMap { m in expected.map { m-$0 } })+" mm")
                }
                button("Save one trial for this snapshot",primary:true,disabled:measured == nil || expected == nil || store.trials.contains{$0.captureID == capture.id}) {
                    if let expected,store.trial(snapshot:capture,first:a,second:b,expected:expected) {
                        referenceMessage = "Trial stored. Reposition and record an independent snapshot."
                    } else { referenceMessage = "Select non-overlapping patches with enough valid cells and a positive known step." }
                }
            } else { Text("Select patch A and patch B on a saved depth map.").font(.caption).foregroundStyle(.secondary) }
            if !referenceMessage.isEmpty { Text(referenceMessage).font(.caption).foregroundStyle(.secondary) }
            if let expected = Double(known.replacingOccurrences(of:",",with:".")),let current = store.current {
                let matching = store.trials.filter { $0.expectedStepMM == expected && $0.source == current.source }
                if !matching.isEmpty {
                    Text("Independent trials: \(matching.count) · same entered reference size").font(.subheadline.weight(.semibold))
                    HStack(spacing:8) {
                        stat("Mean signed error",MeshMath.format(MeshMath.mean(matching.map(\.signedErrorMM)))+" mm")
                        stat("Observed-step SD",MeshMath.format(DepthMath.sd(matching.map(\.observedStepMM)))+" mm")
                    }
                    Text("Re-select and re-measure each snapshot. Repeatability is not proof of trueness; reference error, alignment and surface choice affect these results.").font(.caption).foregroundStyle(.secondary)
                }
            }
        }
    }
    private func cloudCard(_ capture:DepthSnapshot)->some View {
        let cloud = capture.cloud()
        return card {
            Text("Sensor-derived point cloud").font(.title3.weight(.bold))
            DepthCloudView(points:cloud,yaw:yaw).aspectRatio(4.0/3,contentMode:.fit)
                .background(ink,in:RoundedRectangle(cornerRadius:8))
            HStack {
                Text("Rotate view").font(.caption)
                Slider(value:$yaw,in:-60...60).tint(ink)
                Text("\(Int(yaw))°").font(.caption.monospacedDigit())
            }
            Text("\(cloud.count) valid points · camera-coordinate meters. Projection only; no multi-view fusion or body/face registration.")
                .font(.caption).foregroundStyle(.secondary)
        }
    }
    @ViewBuilder private func differenceCard(_ current:DepthSnapshot)->some View {
        if let baseline = store.snapshots.first,baseline.id != current.id {
            card {
                Text("Fixed-view depth difference").font(.title3.weight(.bold))
                if let d = DepthMath.axialDifference(baseline,current) {
                    DepthImage(grid:current.grid,values:d,first:nil,second:nil,diverging:true,onTap:nil)
                    let values = d.compactMap { $0 }, span = values.map(abs).max()
                    Text("Blue: nearer · orange: farther · scale ±\(MeshMath.format(span)) mm").font(.caption).foregroundStyle(.secondary)
                    HStack(spacing:8) {
                        stat("Mean axial difference",MeshMath.format(MeshMath.mean(values))+" mm")
                        stat("Matched cells","\(values.count)")
                    }
                    Text("First snapshot versus selected snapshot at matching rectified pixel positions. Only meaningful with a fixed camera and unchanged alignment. It does not register surfaces or measure true tissue displacement.")
                        .font(.caption).foregroundStyle(.secondary)
                } else { Text("Calibration, grid or source differs. Cross-snapshot comparison blocked.").font(.caption).foregroundStyle(.secondary) }
            }
        }
    }
    private var exportCard: some View {
        card {
            Text("Depth lab exports").font(.title3.weight(.bold))
            Text("The JSON includes depth grids, camera calibration metadata and reference trials. PLY contains the selected point cloud. Export only to a private location.")
                .font(.caption).foregroundStyle(.secondary)
            HStack(spacing:8) {
                button("Export JSON",primary:true,disabled:store.snapshots.isEmpty) {
                    do {
                        let encoder = JSONEncoder();encoder.outputFormatting = [.prettyPrinted,.sortedKeys];encoder.dateEncodingStrategy = .iso8601
                        exportDocument = ResearchDocument(data:try encoder.encode(store.report()));exportType = .json
                        exportFilename = store.demo ? "facescan-depth-synthetic.json":"facescan-depth-research.json";exporting = true
                    } catch { exportStatus = error.localizedDescription }
                }
                button("Export PLY",disabled:store.current == nil) {
                    if let current = store.current {
                        let points = current.cloud()
                        var lines = ["ply","format ascii 1.0","comment ON WHITE research only - \(current.source)","comment camera coordinates in meters","element vertex \(points.count)","property float x","property float y","property float z","end_header"]
                        lines += points.map { "\($0.x) \($0.y) \($0.z)" }
                        exportDocument = ResearchDocument(data:Data((lines.joined(separator:"\n")+"\n").utf8))
                        exportType = ResearchDocument.plyType
                        exportFilename = "facescan-depth-\(current.source).ply";exporting = true
                    }
                }
            }
            button("Clear lab",disabled:store.snapshots.isEmpty && !store.active) { confirmClear = true }
            if !exportStatus.isEmpty { Text(exportStatus).font(.caption).foregroundStyle(.secondary) }
        }
    }
}

struct DepthImage: View {
    let grid: DepthGrid
    let values: [Double?]
    let first: Int?
    let second: Int?
    let diverging: Bool
    let onTap: ((Int)->Void)?
    var body: some View {
        GeometryReader { geometry in
            let width = geometry.size.width, height = geometry.size.height
            Canvas { context,size in
                let valid = values.compactMap { $0 }, lo = valid.min() ?? 0, hi = valid.max() ?? 0
                let limit = max(abs(lo),abs(hi)), dx = size.width/CGFloat(grid.columns), dy = size.height/CGFloat(grid.rows)
                let lowColor = Color(red:0.15,green:0.35,blue:0.66), highColor = Color(red:0.82,green:0.34,blue:0.10)
                var paths = Array(repeating:Path(),count:33)
                for i in 0..<min(values.count,grid.cellCount) {
                    guard let v = values[i],v.isFinite else { continue }
                    let norm = diverging ? (limit>0 ? (v/limit+1)/2:0.5) : (hi>lo ? (v-lo)/(hi-lo):0.5)
                    let bin = max(0,min(32,Int((norm*32).rounded())))
                    let rect = CGRect(x:CGFloat(i%grid.columns)*dx,y:CGFloat(i/grid.columns)*dy,width:dx+0.5,height:dy+0.5)
                    paths[bin].addRect(rect)
                }
                for i in paths.indices {
                    let f = Double(i)/32
                    let color: Color
                    if diverging {
                        color = f < 0.5 ? lowColor.opacity(0.3+0.7*(1-2*f)):highColor.opacity(0.3+0.7*(2*f-1))
                    } else {
                        color = Color(red:0.96-0.75*f,green:0.87-0.57*f,blue:0.63-0.32*f)
                    }
                    context.fill(paths[i],with:.color(color))
                }
                for (index,label) in [(first,"A"),(second,"B")] {
                    guard let index else { continue }
                    let point = CGPoint(x:(CGFloat(index%grid.columns)+0.5)*dx,y:(CGFloat(index/grid.columns)+0.5)*dy)
                    let ring = Path(ellipseIn:CGRect(x:point.x-11,y:point.y-11,width:22,height:22))
                    context.fill(ring,with:.color(.black.opacity(0.8)));context.stroke(ring,with:.color(.white),lineWidth:1.5)
                    context.draw(Text(label).font(.caption.weight(.bold)).foregroundColor(.white),at:point)
                }
            }.background(Color.black.opacity(0.9)).clipShape(RoundedRectangle(cornerRadius:8))
                .contentShape(Rectangle())
                .gesture(DragGesture(minimumDistance:0).onEnded { event in
                    guard let onTap,width>0,height>0,event.location.x>=0,event.location.y>=0,event.location.x<width,event.location.y<height else { return }
                    let x = Int(event.location.x/width*CGFloat(grid.columns)),y = Int(event.location.y/height*CGFloat(grid.rows))
                    onTap(y*grid.columns+x)
                })
        }.aspectRatio(CGFloat(grid.columns)/CGFloat(grid.rows),contentMode:.fit)
            .accessibilityLabel("Rectified depth map; missing cells are black")
    }
}

struct DepthCloudView: View {
    let points: [MeshPoint]
    let yaw: Double
    var body: some View {
        Canvas { context,size in
            guard !points.isEmpty,let centerX = MeshMath.mean(points.map(\.x)),
                  let centerY = MeshMath.mean(points.map(\.y)),let centerZ = MeshMath.mean(points.map(\.z)) else { return }
            let angle = yaw*Double.pi/180
            let transformed = points.map { p -> MeshPoint in
                let x = p.x-centerX,z = p.z-centerZ
                return MeshPoint(x:x*cos(angle)+z*sin(angle),y:p.y-centerY,z:-x*sin(angle)+z*cos(angle))
            }
            let spanX = max(0.001,(transformed.map{$0.x}.max() ?? 0)-(transformed.map{$0.x}.min() ?? 0))
            let spanY = max(0.001,(transformed.map{$0.y}.max() ?? 0)-(transformed.map{$0.y}.min() ?? 0))
            let scale = min(Double(size.width)*0.80/spanX,Double(size.height)*0.80/spanY)
            let lo = transformed.map(\.z).min() ?? 0,hi = transformed.map(\.z).max() ?? 0
            var paths = Array(repeating:Path(),count:17)
            for p in transformed {
                let norm = hi>lo ? (p.z-lo)/(hi-lo):0.5
                let bin = max(0,min(16,Int((norm*16).rounded())))
                let x = size.width/2+CGFloat(p.x*scale),y = size.height/2+CGFloat(p.y*scale)
                paths[bin].addEllipse(in:CGRect(x:x-1.2,y:y-1.2,width:2.4,height:2.4))
            }
            for i in paths.indices.reversed() {
                let f = Double(i)/16
                context.fill(paths[i],with:.color(Color(red:0.96-0.45*f,green:0.87-0.32*f,blue:0.63+0.25*f)))
            }
        }.accessibilityLabel("Rotatable projection of valid sensor-derived 3D points")
    }
}
