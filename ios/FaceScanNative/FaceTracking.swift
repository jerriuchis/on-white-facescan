import ARKit
import AVFoundation
import Combine
import Foundation
import QuartzCore
import UIKit
import SceneKit
import SwiftUI
import simd

final class CaptureStore: ObservableObject {
    @Published private(set) var active = false
    @Published private(set) var starting = false
    @Published private(set) var status = "Camera off"
    @Published private(set) var candidate: WindowResult?
    @Published private(set) var captures: [MeshCapture] = []
    @Published private(set) var topology: [Int] = []
    @Published private(set) var armed = false
    @Published private(set) var demoMode = false
    @Published private(set) var needsRepeatPreparation = false
    @Published private(set) var pose: FacialPose = .rest
    private var buffer = StableWindow()
    private var token = 0
    private var lastArrival = -Double.infinity
    private var lastCaptureTime = -Double.infinity
    private var activeFaceID: UUID?
    private var sessionSource = "arkit"

    let supported = ARFaceTrackingConfiguration.isSupported
    let trueDepthAvailable = AVCaptureDevice.default(.builtInTrueDepthCamera, for: .video, position: .front) != nil
    var studyProgress: StudyProgress { StudyProgress(captures: captures) }
    var recordCount: Int { captures.count }
    var progress: Int { studyProgress.completedCaptures }
    var canArm: Bool { active && !needsRepeatPreparation && studyProgress.canCapture(pose) }
    func canChoose(_ pose: FacialPose) -> Bool { active && studyProgress.canCapture(pose) }
    var canRecord: Bool {
        canArm && candidate?.stable == true && CACurrentMediaTime() - lastArrival < 0.35 &&
        CACurrentMediaTime() - lastCaptureTime >= 1
    }
    func count(for pose: FacialPose) -> Int { captures.filter { $0.pose == pose }.count }

    func start() {
        guard !active, !starting else { return }
        guard supported else { status = "ARKit face tracking is unavailable on this device. Use synthetic demo instead."; return }
        guard !demoMode else { status = "Clear the synthetic demo before starting a real session."; return }
        guard captures.isEmpty else { status = "For continuity, export and clear the previous session before restarting the camera."; return }
        token += 1
        let current = token
        starting = true
        status = "Requesting camera permission…"
        AVCaptureDevice.requestAccess(for: .video) { [weak self] granted in
            DispatchQueue.main.async {
                guard let self, self.token == current else { return }
                self.starting = false
                guard granted else { self.status = "Camera access denied. Allow it in Settings to scan."; return }
                self.resetWindow()
                self.activeFaceID = nil
                self.needsRepeatPreparation = false
                self.active = true
                self.status = "Center your face, then hold your expression steady."
            }
        }
    }
    func stop(message: String = "Camera off") {
        token += 1
        if active || starting { status = message }
        starting = false; active = false; armed = false; needsRepeatPreparation = false
        resetWindow()
        activeFaceID = nil
    }
    func choose(_ newPose: FacialPose) {
        guard canChoose(newPose) else { return }
        if newPose != pose { pose = newPose; armed = false; resetWindow() }
    }
    func toggleAuto() {
        guard canArm else { return }
        armed.toggle()
        resetWindow()
    }
    /// Operator confirms they relaxed; this is not an automated expression check.
    func prepareNextRepeat() {
        guard active, needsRepeatPreparation, studyProgress.canCapture(pose) else { return }
        needsRepeatPreparation = false
        armed = false
        resetWindow()
        status = "Prepare \(pose.rawValue), then hold steady for a fresh scan."
    }
    private func resetWindow() {
        buffer.reset(); candidate = nil; lastArrival = -.infinity
    }
    func missingFace() {
        guard active else { return }
        armed = false; resetWindow()
        if activeFaceID != nil && !captures.isEmpty {
            stop(message: "Tracking continuity lost. Export and clear before starting a new session.")
        } else {
            activeFaceID = nil
            status = "Exactly one continuously tracked face is needed."
        }
    }
    func receive(_ sample: FrameSample, faceID: UUID) {
        guard active else { return }
        if let previous = activeFaceID, previous != faceID {
            if !captures.isEmpty { stop(message: "Tracking anchor changed. Export and clear before scanning again."); return }
            resetWindow()
        }
        activeFaceID = faceID
        guard topology.isEmpty || topology == sample.triangleIndices else {
            stop(message: "Mesh topology changed. Export and clear before scanning again.")
            return
        }
        // Check tracking continuity above even while awaiting the operator.
        guard !needsRepeatPreparation, !studyProgress.complete else { return }
        lastArrival = CACurrentMediaTime()
        if buffer.append(sample) { candidate = buffer.result }
        else if buffer.samples.isEmpty { candidate = nil }
        if let candidate {
            status = candidate.stable ? "Stable window ready" : candidate.ready ? "Hold your head and expression steady" : "Collecting valid frames…"
        } else { status = "Waiting for valid mesh frames" }
        if armed && canRecord { record() }
    }
    func record() {
        guard canRecord, let window = candidate else { return }
        topology = window.triangleIndices
        let item = MeshCapture(id: UUID(), pose: pose, repeatNumber: count(for: pose)+1,
                               vertices: window.vertices, blendShapes: window.blendShapes,
                               quality: window.quality, estimatedCameraDistanceM: window.estimatedCameraDistanceM,
                               trueDepthHardwareAvailable: window.trueDepthHardwareAvailable)
        captures.append(item)
        lastCaptureTime = CACurrentMediaTime()
        armed = false
        resetWindow()
        let recordedPose = item.pose
        if studyProgress.complete {
            stop(message: "All 12 research captures recorded. Camera stopped. Export the report or review a pose.")
        } else {
            if !studyProgress.canCapture(pose), let next = studyProgress.nextPose { pose = next }
            needsRepeatPreparation = true
            status = "Recorded \(recordedPose.rawValue) #\(item.repeatNumber). Relax before the next scan."
        }
    }
    // Keep the capture camera stationary and fail closed if updates stall.
    func refreshFreshness() {
        if active && candidate != nil && CACurrentMediaTime()-lastArrival >= 0.35 {
            resetWindow()
            status = "Tracking paused; waiting for fresh frames."
        }
    }
    func clear() {
        stop()
        captures = []; topology = []; pose = .rest; demoMode = false
        sessionSource = "arkit"; lastCaptureTime = -.infinity; status = "Session cleared"
    }
    func report() -> NativeReport {
        NativeReport(source: sessionSource, generatedAt: Date(), triangleIndices: topology, captures: captures)
    }
    func loadDemo() {
        guard !active, !starting, captures.isEmpty else { return }
        demoMode = true; sessionSource = "synthetic"
        let demo = SyntheticMesh.makeCaptures()
        captures = demo.captures; topology = demo.indices; pose = .smile
        status = "Synthetic demo — not a real face scan"
    }
}

struct FaceCameraView: UIViewRepresentable {
    @ObservedObject var store: CaptureStore
    func makeCoordinator() -> Coordinator { Coordinator(store: store) }
    func makeUIView(context: Context) -> ARSCNView {
        let view = ARSCNView(frame: .zero)
        view.scene = SCNScene()
        view.automaticallyUpdatesLighting = false
        view.delegate = context.coordinator
        view.session.delegate = context.coordinator
        view.session.delegateQueue = DispatchQueue(label: "onwhite.facescan.frames")
        view.backgroundColor = .black
        return view
    }
    func updateUIView(_ view: ARSCNView, context: Context) {
        let coordinator = context.coordinator
        if store.active && !coordinator.running {
            guard ARFaceTrackingConfiguration.isSupported else { return }
            let configuration = ARFaceTrackingConfiguration()
            configuration.maximumNumberOfTrackedFaces = 1
            coordinator.running = true
            coordinator.beginSession()
            view.session.run(configuration, options: [.resetTracking, .removeExistingAnchors])
        } else if !store.active && coordinator.running {
            coordinator.running = false
            coordinator.endSession()
            view.session.pause()
        }
    }
    static func dismantleUIView(_ view: ARSCNView, coordinator: Coordinator) {
        coordinator.endSession()
        view.session.pause()
    }

    final class Coordinator: NSObject, ARSCNViewDelegate, ARSessionDelegate {
        weak var store: CaptureStore?
        var running = false // touched only on the main thread
        private let queueLock = NSLock()
        private var epoch = 0
        private var processing = false
        private var lastTimestamp = -Double.infinity
        private var hadFace = false
        init(store: CaptureStore) { self.store = store }
        func beginSession() {
            queueLock.lock(); epoch += 1; processing = true; lastTimestamp = -.infinity; hadFace = false; queueLock.unlock()
        }
        func endSession() {
            queueLock.lock(); epoch += 1; processing = false; queueLock.unlock()
        }
        private func currentEpoch() -> Int? {
            queueLock.lock(); defer { queueLock.unlock() }
            return processing ? epoch : nil
        }
        func renderer(_ renderer: SCNSceneRenderer, nodeFor anchor: ARAnchor) -> SCNNode? {
            guard anchor is ARFaceAnchor, let device = renderer.device,
                  let mesh = ARSCNFaceGeometry(device: device) else { return nil }
            let material = SCNMaterial()
            material.fillMode = .lines
            material.isDoubleSided = true
            material.lightingModel = .constant
            material.diffuse.contents = UIColor(red: 0.85, green: 1, blue: 0.85, alpha: 0.8)
            mesh.materials = [material]
            return SCNNode(geometry: mesh)
        }
        func renderer(_ renderer: SCNSceneRenderer, didUpdate node: SCNNode, for anchor: ARAnchor) {
            if let face = anchor as? ARFaceAnchor, let geometry = node.geometry as? ARSCNFaceGeometry {
                geometry.update(from: face.geometry)
            }
        }
        func session(_ session: ARSession, didUpdate frame: ARFrame) {
            queueLock.lock()
            guard processing, frame.timestamp - lastTimestamp >= StableWindow.minInterval - 0.000_001 else { queueLock.unlock(); return }
            lastTimestamp = frame.timestamp
            let eventEpoch = epoch
            let tracked = frame.anchors.compactMap { $0 as? ARFaceAnchor }.filter(\.isTracked)
            let previouslyHadFace = hadFace
            hadFace = tracked.count == 1
            queueLock.unlock()
            guard tracked.count == 1, let face = tracked.first else {
                if previouslyHadFace {
                    DispatchQueue.main.async { [weak self] in
                        guard let self, self.currentEpoch() == eventEpoch else { return }
                        self.store?.missingFace()
                    }
                }
                return
            }
            let cameraRelativeTransform = simd_inverse(frame.camera.transform) * face.transform
            let t = cameraRelativeTransform.columns.3
            let distance = simd_length(SIMD3<Float>(t.x, t.y, t.z))
            let rotation = simd_float3x3(columns: (
                SIMD3<Float>(cameraRelativeTransform.columns.0.x, cameraRelativeTransform.columns.0.y, cameraRelativeTransform.columns.0.z),
                SIMD3<Float>(cameraRelativeTransform.columns.1.x, cameraRelativeTransform.columns.1.y, cameraRelativeTransform.columns.1.z),
                SIMD3<Float>(cameraRelativeTransform.columns.2.x, cameraRelativeTransform.columns.2.y, cameraRelativeTransform.columns.2.z)))
            let orientation = simd_normalize(simd_quatf(rotation).vector)
            let vertices = face.geometry.vertices.map { MeshPoint(x: Double($0.x), y: Double($0.y), z: Double($0.z)) }
            let indices = face.geometry.triangleIndices.map(Int.init)
            let coefficients = Dictionary(uniqueKeysWithValues: face.blendShapes.map { ($0.key.rawValue, $0.value.doubleValue) })
            let sample = FrameSample(timestamp: frame.timestamp, vertices: vertices, triangleIndices: indices,
                                     blendShapes: coefficients, estimatedCameraDistanceM: Double(distance),
                                     orientation: [Double(orientation.x), Double(orientation.y), Double(orientation.z), Double(orientation.w)],
                                     trueDepthHardwareAvailable: store?.trueDepthAvailable ?? false)
            let identifier = face.identifier
            DispatchQueue.main.async { [weak self] in
                guard let self, self.currentEpoch() == eventEpoch else { return }
                self.store?.receive(sample, faceID: identifier)
            }
        }
        func session(_ session: ARSession, didFailWithError error: Error) {
            let message = error.localizedDescription
            guard let e = currentEpoch() else { return }
            DispatchQueue.main.async { [weak self] in
                guard let self, self.currentEpoch() == e else { return }
                self.store?.stop(message: "Camera session failed: \(message)")
            }
        }
        func sessionWasInterrupted(_ session: ARSession) {
            guard let e = currentEpoch() else { return }
            DispatchQueue.main.async { [weak self] in
                guard let self, self.currentEpoch() == e else { return }
                self.store?.stop(message: "Camera was interrupted. Export and clear before restarting if scans exist.")
            }
        }
    }
}

enum SyntheticMesh {
    static func makeCaptures() -> (captures: [MeshCapture], indices: [Int]) {
        // Abstract curved grid, never a real person's mesh.
        let width = 15, height = 19
        var indices: [Int] = []
        for y in 0..<(height-1) { for x in 0..<(width-1) {
            let a = y*width+x, b = a+1, c = a+width, d = c+1
            indices.append(contentsOf: [a,b,c,b,d,c])
        } }
        var result: [MeshCapture] = []
        for pose in FacialPose.allCases {
            for repeatIndex in 1...3 {
                var vertices: [MeshPoint] = []
                for j in 0..<height { for i in 0..<width {
                    let x = (Double(i)/Double(width-1)-0.5)*0.15
                    let y = (0.5-Double(j)/Double(height-1))*0.19
                    let z = 0.02 * (1-min(1, abs(x)/0.075))
                    let brow = exp(-pow((y-0.035)/0.015,2))*exp(-pow((abs(x)-0.035)/0.025,2))
                    let mouth = exp(-pow((y+0.035)/0.016,2))*exp(-pow((abs(x)-0.035)/0.028,2))
                    let movement: Double
                    switch pose { case .rest: movement = 0; case .browRaise: movement = 0.007*brow; case .frown: movement = -0.004*brow; case .smile: movement = 0.006*mouth }
                    vertices.append(.init(x:x, y:y+movement+Double(repeatIndex-2)*0.0002, z:z))
                } }
                let q = FrameQuality(frames: 10, windowDurationMs: 900, vertexJitterModelMM: 0.22,
                                     estimatedDistanceVariationPercent: 1.1, rotationDriftDegrees: 0.8)
                result.append(MeshCapture(id: UUID(), pose: pose, repeatNumber: repeatIndex, vertices: vertices,
                                          blendShapes: [:], quality: q, estimatedCameraDistanceM: 0.35,
                                          trueDepthHardwareAvailable: false))
            }
        }
        return (result, indices)
    }
}
