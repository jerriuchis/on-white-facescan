import AVFoundation
import CoreMedia
import CoreVideo
import Foundation
import Combine
import QuartzCore

private enum DepthCaptureError: LocalizedError {
    case unsupported, noFormat, configuration, noCalibration
    var errorDescription: String? {
        switch self {
        case .unsupported: return "Front TrueDepth camera is not available."
        case .noFormat: return "No compatible floating-point depth format was found."
        case .configuration: return "Unable to configure a depth capture session."
        case .noCalibration: return "No usable distortion calibration or absolute depth metadata."
        }
    }
}

/// Depth-only research processing. All session and delegate work occurs on one serial queue.
/// RGB video output is attached for stream compatibility; no RGB delegate or data retention.
final class TrueDepthEngine: NSObject, AVCaptureDepthDataOutputDelegate {
    private let queue = DispatchQueue(label:"onwhite.truedepth.capture",qos:.userInitiated)
    private var session: AVCaptureSession?
    private var depthOutput: AVCaptureDepthDataOutput?
    private var observers: [NSObjectProtocol] = []
    private var lastSample = -Double.infinity
    private var lastMessage: String?
    private var onFrame: ((DepthFrame)->Void)?
    private var onState: ((String,Bool)->Void)?
    private var projectionGrid: DepthGrid?
    private var sampleOffsets: [Int?] = []
    private var sourceStride = 0

    func start(onFrame: @escaping (DepthFrame)->Void,onState: @escaping (String,Bool)->Void) {
        queue.async { [weak self] in
            guard let self else { return }
            self.teardown()
            self.onFrame = onFrame; self.onState = onState
            do {
                let newSession = try self.configure()
                self.session = newSession
                self.observers.append(NotificationCenter.default.addObserver(forName:AVCaptureSession.runtimeErrorNotification,object:newSession,queue:nil) { [weak self, weak newSession] _ in
                    self?.queue.async { [weak self, weak newSession] in
                        guard let self,let newSession,self.session === newSession else { return };self.fail("Depth capture encountered a camera runtime error.")
                    }
                })
                self.observers.append(NotificationCenter.default.addObserver(forName:AVCaptureSession.wasInterruptedNotification,object:newSession,queue:nil) { [weak self, weak newSession] _ in
                    self?.queue.async { [weak self, weak newSession] in
                        guard let self,let newSession,self.session === newSession else { return };self.fail("Depth capture was interrupted. Start a new stream when ready.")
                    }
                })
                newSession.startRunning()
                if newSession.isRunning { self.publish("Depth stream active; waiting for absolute depth and calibration.") }
                else { self.fail("Unable to start the TrueDepth stream.") }
            } catch { self.fail(error.localizedDescription) }
        }
    }
    func stop() { queue.async { [weak self] in self?.teardown() } }

    private func configure() throws -> AVCaptureSession {
        guard let device = AVCaptureDevice.default(.builtInTrueDepthCamera,for:.video,position:.front) else {
            throw DepthCaptureError.unsupported
        }
        let input = try AVCaptureDeviceInput(device:device)
        let s = AVCaptureSession()
        s.beginConfiguration()
        defer { s.commitConfiguration() }
        guard s.canAddInput(input) else { throw DepthCaptureError.configuration }
        s.addInput(input)
        if s.canSetSessionPreset(.vga640x480) { s.sessionPreset = .vga640x480 }
        let video = AVCaptureVideoDataOutput(); video.alwaysDiscardsLateVideoFrames = true
        if s.canAddOutput(video) { s.addOutput(video) }
        let depth = AVCaptureDepthDataOutput()
        guard s.canAddOutput(depth) else { throw DepthCaptureError.configuration }
        s.addOutput(depth)
        depth.isFilteringEnabled = false
        depth.alwaysDiscardsLateDepthData = true
        depth.setDelegate(self,callbackQueue:queue)
        guard let connection = depth.connection(with:.depthData) else { throw DepthCaptureError.configuration }
        connection.isEnabled = true
        if connection.isVideoMirroringSupported {
            connection.automaticallyAdjustsVideoMirroring = false
            connection.isVideoMirrored = false
        }
        // Prefer actual Float16/Float32 depth formats; do not promote relative disparity to metric depth.
        let suitable = device.activeFormat.supportedDepthDataFormats.filter {
            let t = CMFormatDescriptionGetMediaSubType($0.formatDescription)
            return t == kCVPixelFormatType_DepthFloat16 || t == kCVPixelFormatType_DepthFloat32
        }
        guard let format = suitable.max(by:{ a,b in
            let x = CMVideoFormatDescriptionGetDimensions(a.formatDescription), y = CMVideoFormatDescriptionGetDimensions(b.formatDescription)
            return Int64(x.width)*Int64(x.height)<Int64(y.width)*Int64(y.height)
        }) else { throw DepthCaptureError.noFormat }
        try device.lockForConfiguration()
        device.activeDepthDataFormat = format
        device.unlockForConfiguration()
        depthOutput = depth
        return s
    }
    private func publish(_ message: String) {
        guard message != lastMessage else { return }
        lastMessage = message
        onState?(message,false)
    }
    private func fail(_ message: String) {
        let callback = onState
        teardown()
        callback?(message,true)
    }
    private func teardown() {
        for observer in observers { NotificationCenter.default.removeObserver(observer) }
        observers.removeAll()
        depthOutput?.setDelegate(nil,callbackQueue:nil)
        if let session,session.isRunning { session.stopRunning() }
        session = nil;depthOutput = nil;onFrame = nil;onState = nil
        lastSample = -.infinity;lastMessage = nil;projectionGrid = nil;sampleOffsets = [];sourceStride = 0
    }

    private func calibration(_ data: AVCameraCalibrationData) -> DepthCalibration? {
        guard let table = data.lensDistortionLookupTable,table.count >= 8,table.count.isMultiple(of:MemoryLayout<Float>.size) else { return nil }
        let values: [Double] = table.withUnsafeBytes { bytes in
            stride(from:0,to:bytes.count,by:MemoryLayout<Float>.size).map {
                Double(bytes.loadUnaligned(fromByteOffset:$0,as:Float.self))
            }
        }
        let k = data.intrinsicMatrix, dims = data.intrinsicMatrixReferenceDimensions, center = data.lensDistortionCenter
        let result = DepthCalibration(referenceWidth:Double(dims.width),referenceHeight:Double(dims.height),
                                      fx:Double(k.columns.0.x),fy:Double(k.columns.1.y),
                                      cx:Double(k.columns.2.x),cy:Double(k.columns.2.y),skew:Double(k.columns.1.x),
                                      distortionCenterX:Double(center.x),distortionCenterY:Double(center.y),lensMagnification:values)
        return result.valid ? result:nil
    }

    func depthDataOutput(_ output: AVCaptureDepthDataOutput,didOutput original: AVDepthData,
                         timestamp: CMTime,connection: AVCaptureConnection) {
        guard output === depthOutput else { return }
        let t = CMTimeGetSeconds(timestamp)
        guard t.isFinite,t-lastSample >= DepthWindow.minGap-0.000001 else { return }
        lastSample = t
        let thermal = ProcessInfo.processInfo.thermalState
        if thermal == .serious || thermal == .critical { queue.async { [weak self,weak output] in
            guard let self,let output,self.depthOutput === output else { return };self.fail("Device is hot. Let it cool before restarting depth capture.")
        };return }
        guard original.depthDataAccuracy == .absolute else {
            publish("Depth provider reports relative accuracy. Metric reconstruction is blocked.");return
        }
        guard let data = original.cameraCalibrationData,let calibration = calibration(data) else {
            publish("Waiting for valid camera intrinsics and lens-distortion calibration.");return
        }
        let depth = original.converting(toDepthDataType:kCVPixelFormatType_DepthFloat32)
        let pixels = depth.depthDataMap
        guard CVPixelBufferGetPixelFormatType(pixels) == kCVPixelFormatType_DepthFloat32 else { publish("Unsupported depth map format.");return }
        let width = CVPixelBufferGetWidth(pixels),height = CVPixelBufferGetHeight(pixels)
        guard width>0,height>0 else { return }
        // A central, regular rectified grid deliberately downsamples the depth map.
        let columns = 72, rows = max(24,min(96,Int((72*calibration.referenceHeight/calibration.referenceWidth).rounded())))
        let grid = DepthGrid(columns:columns,rows:rows,cropFraction:0.70,calibration:calibration,
                             sourceWidth:width,sourceHeight:height,selfReportedAbsoluteDepth:true)
        guard grid.valid else { publish("Depth and calibration dimensions are incompatible. No point cloud reconstructed.");return }
        guard CVPixelBufferLockBaseAddress(pixels,.readOnly) == kCVReturnSuccess else { return }
        defer { CVPixelBufferUnlockBaseAddress(pixels,.readOnly) }
        guard let address = CVPixelBufferGetBaseAddress(pixels) else { return }
        let stride = CVPixelBufferGetBytesPerRow(pixels)
        if projectionGrid != grid || sourceStride != stride {
            sampleOffsets = (0..<grid.cellCount).map { i in
                guard let target = grid.referencePixel(index:i),
                      let source = calibration.sourceIndex(u:target.u,v:target.v,depthWidth:width,depthHeight:height) else { return nil }
                return source.y*stride+source.x*MemoryLayout<Float>.stride
            }
            projectionGrid = grid;sourceStride = stride
        }
        let values: [Double?] = sampleOffsets.map { offset in
            guard let offset else { return nil }
            let z = Double(address.load(fromByteOffset:offset,as:Float.self))
            return DepthMath.validDepth(z) ? z:nil
        }
        publish("Absolute-depth metadata · rectified depth grid · no RGB recordings.")
        onFrame?(DepthFrame(time:t,grid:grid,depthsM:values))
    }
}

final class DepthLabStore: ObservableObject {
    @Published private(set) var active = false
    @Published private(set) var starting = false
    @Published private(set) var status = "Depth camera off"
    @Published private(set) var preview: DepthFrame?
    @Published private(set) var candidate: DepthCandidate?
    @Published private(set) var snapshots: [DepthSnapshot] = []
    @Published private(set) var trials: [ReferenceTrial] = []
    @Published private(set) var demo = false
    @Published var selectedID: UUID?
    private var window = DepthWindow()
    private var lastArrival = -Double.infinity
    private var generation = 0
    private let engine = TrueDepthEngine()
    let available = AVCaptureDevice.default(.builtInTrueDepthCamera,for:.video,position:.front) != nil
    var current: DepthSnapshot? { snapshots.first { $0.id == selectedID } ?? snapshots.last }
    var canCapture: Bool {
        active && candidate?.stable == true && CACurrentMediaTime()-lastArrival < 0.5 && snapshots.count < 12
    }

    func start() {
        guard available,!active,!starting,!demo else { return }
        generation += 1;let request = generation
        starting = true;status = "Requesting camera permission…"
        AVCaptureDevice.requestAccess(for:.video) { [weak self] granted in
            DispatchQueue.main.async {
                guard let self,self.generation == request else { return }
                guard granted else { self.starting = false;self.status = "Camera access denied. Check Settings.";return }
                self.engine.start(onFrame:{ [weak self] frame in
                    DispatchQueue.main.async {
                        guard let self,self.generation == request else { return }
                        self.active = true;self.starting = false;self.lastArrival = CACurrentMediaTime()
                        self.preview = frame
                        if self.window.append(frame) { self.candidate = self.window.result }
                        else if self.window.frames.isEmpty { self.candidate = nil }
                    }
                },onState:{ [weak self] message,failed in
                    DispatchQueue.main.async {
                        guard let self,self.generation == request else { return }
                        self.status = message
                        self.starting = false;self.active = !failed
                        if failed { self.window.reset();self.candidate = nil;self.preview = nil }
                        else if !message.hasPrefix("Absolute-depth metadata") { self.window.reset();self.candidate = nil;self.preview = nil }
                    }
                })
            }
        }
    }
    func stop() {
        generation += 1
        engine.stop()
        active = false;starting = false;window.reset();candidate = nil;preview = nil
        status = "Depth camera off. Saved snapshots remain in memory."
    }
    func fresh() {
        if active && candidate != nil && CACurrentMediaTime()-lastArrival >= 0.5 {
            candidate = nil;preview = nil;window.reset()
        }
    }
    func capture() {
        guard canCapture,let c = candidate else { return }
        let snapshot = DepthSnapshot(id:UUID(),created:Date(),source:"truedepth",grid:c.grid,depthsM:c.depthsM,quality:c.quality)
        snapshots.append(snapshot);selectedID = snapshot.id
        window.reset();candidate = nil;status = "Snapshot \(snapshots.count) recorded. Reposition the reference object for an independent trial."
    }
    func clear() {
        stop();snapshots = [];trials = [];selectedID = nil;demo = false
        status = "Session cleared"
    }
    func trial(snapshot: DepthSnapshot,first: Int,second: Int,expected: Double) -> Bool {
        guard expected.isFinite,expected>0,expected<=500,
              !trials.contains(where:{$0.captureID == snapshot.id}),
              let measured = DepthMath.axialStep(snapshot,first:first,second:second) else { return false }
        trials.append(ReferenceTrial(id:UUID(),captureID:snapshot.id,source:snapshot.source,
                                     firstCell:first,secondCell:second,expectedStepMM:expected,observedStepMM:measured))
        return true
    }
    func report() -> DepthReport { DepthReport(generatedAt:Date(),snapshots:snapshots,referenceTrials:trials) }
    func loadDemo() {
        guard !active,!starting,snapshots.isEmpty else { return }
        let calibration = DepthCalibration(referenceWidth:640,referenceHeight:480,fx:520,fy:520,cx:320,cy:240,skew:0,
                                           distortionCenterX:320,distortionCenterY:240,lensMagnification:[0,0])
        let grid = DepthGrid(columns:72,rows:54,cropFraction:0.70,calibration:calibration,sourceWidth:640,sourceHeight:480,selfReportedAbsoluteDepth:true)
        let quality = DepthWindowQuality(frames:10,durationMs:900,coverage:1,temporalScatterMM:0.3)
        snapshots = (0..<3).map { i in
            let values: [Double?] = (0..<grid.cellCount).map { cell in
                cell%grid.columns < grid.columns/2 ? 0.350+Double(i)*0.0005 : 0.370+Double(i)*0.0009
            }
            return DepthSnapshot(id:UUID(),created:Date(),source:"synthetic",grid:grid,depthsM:values,quality:quality)
        }
        selectedID = snapshots.first?.id;demo = true
        status = "Synthetic stepped reference demo — simulated data, no sensor measurement."
    }
}
