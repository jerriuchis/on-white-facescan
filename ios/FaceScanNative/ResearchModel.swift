import Foundation

enum FacialPose: String, Codable, CaseIterable, Identifiable {
    case rest = "Rest", browRaise = "Brow raise", frown = "Frown", smile = "Smile"
    var id: String { rawValue }
    var instruction: String {
        switch self {
        case .rest: return "Relax your face, keep your lips at rest and look directly at the camera."
        case .browRaise: return "Raise both eyebrows naturally. Relax before each repeat."
        case .frown: return "Bring your eyebrows together naturally. Relax before each repeat."
        case .smile: return "Smile naturally while keeping your head level."
        }
    }
}

struct MeshPoint: Codable, Equatable {
    let x: Double
    let y: Double
    let z: Double
    static let zero = MeshPoint(x: 0, y: 0, z: 0)
    static func + (a: Self, b: Self) -> Self {
        Self(x: a.x + b.x, y: a.y + b.y, z: a.z + b.z)
    }
    static func - (a: Self, b: Self) -> Self {
        Self(x: a.x - b.x, y: a.y - b.y, z: a.z - b.z)
    }
    static func / (a: Self, b: Double) -> Self {
        Self(x: a.x / b, y: a.y / b, z: a.z / b)
    }
    var length: Double { (x*x + y*y + z*z).squareRoot() }
    var isFinite: Bool { x.isFinite && y.isFinite && z.isFinite }
}

struct FrameSample {
    // ARKit model-space vertices: not calibrated physical measurements.
    let timestamp: TimeInterval
    let vertices: [MeshPoint]
    let triangleIndices: [Int]
    let blendShapes: [String: Double]
    let estimatedCameraDistanceM: Double
    // Unit quaternion of face relative to camera.
    let orientation: [Double]
    let trueDepthHardwareAvailable: Bool
}

struct FrameQuality: Codable {
    let frames: Int
    let windowDurationMs: Double
    let vertexJitterModelMM: Double
    let estimatedDistanceVariationPercent: Double
    let rotationDriftDegrees: Double
}

struct MeshCapture: Codable, Identifiable {
    let id: UUID
    let pose: FacialPose
    let repeatNumber: Int
    let vertices: [MeshPoint]
    let blendShapes: [String: Double]
    let quality: FrameQuality
    let estimatedCameraDistanceM: Double
    let trueDepthHardwareAvailable: Bool
}

/// Capture-count completion only, not proof of repeat independence or measurement accuracy.
struct StudyProgress: Encodable {
    static let targetRepeats = 3
    let counts: [String: Int]
    let missingCounts: [String: Int]
    let requiredRepeatsPerPose: Int
    let completedCaptures: Int
    let requiredCaptures: Int
    let neutralReady: Bool
    let complete: Bool

    init(captures: [MeshCapture]) {
        let target = Self.targetRepeats
        let counts = Dictionary(uniqueKeysWithValues: FacialPose.allCases.map { pose in
            (pose.rawValue, captures.filter { $0.pose == pose }.count)
        })
        self.counts = counts
        missingCounts = counts.mapValues { max(0, target - $0) }
        requiredRepeatsPerPose = target
        completedCaptures = counts.values.reduce(0) { $0 + min(target, $1) }
        requiredCaptures = FacialPose.allCases.count * target
        neutralReady = (counts[FacialPose.rest.rawValue] ?? 0) >= target
        complete = counts.values.allSatisfy { $0 >= target }
    }
    func count(for pose: FacialPose) -> Int { counts[pose.rawValue] ?? 0 }
    func canCapture(_ pose: FacialPose) -> Bool {
        count(for: pose) < Self.targetRepeats && (pose == .rest || neutralReady)
    }
    var nextPose: FacialPose? { FacialPose.allCases.first { canCapture($0) } }
}

struct NativeReport: Encodable {
    let schema = "on-white-arkit-research-v1"
    let prototype = true
    let clinicalUse = false
    let coordinateSystem = "ARKit estimated face-anchor local model coordinates in meters; not calibrated physical measurements"
    let source: String
    let generatedAt: Date
    let triangleIndices: [Int]
    let captures: [MeshCapture]
    let acquisitionProtocol = "guided-repeat-v1"
    let protocolProgress: StudyProgress

    init(source: String, generatedAt: Date, triangleIndices: [Int], captures: [MeshCapture]) {
        self.source = source
        self.generatedAt = generatedAt
        self.triangleIndices = triangleIndices
        self.captures = captures
        self.protocolProgress = StudyProgress(captures: captures)
    }
}

enum MeshMath {
    static func mean(_ values: [Double]) -> Double? {
        guard !values.isEmpty else { return nil }
        return values.reduce(0, +) / Double(values.count)
    }
    static func meanMesh(_ meshes: [[MeshPoint]]) -> [MeshPoint]? {
        guard let first = meshes.first, !first.isEmpty, meshes.allSatisfy({ $0.count == first.count }) else { return nil }
        var result = Array(repeating: MeshPoint.zero, count: first.count)
        for mesh in meshes {
            for index in result.indices { result[index] = result[index] + mesh[index] }
        }
        return result.map { $0 / Double(meshes.count) }
    }
    static func distances(_ a: [MeshPoint], _ b: [MeshPoint]) -> [Double]? {
        guard !a.isEmpty, a.count == b.count else { return nil }
        return zip(a, b).map { ($0.0 - $0.1).length * 1_000 } // model mm
    }
    static func rmsScatter(_ meshes: [[MeshPoint]], around mean: [MeshPoint]) -> Double? {
        guard !mean.isEmpty, !meshes.isEmpty, meshes.allSatisfy({ $0.count == mean.count }) else { return nil }
        var sum = 0.0
        for mesh in meshes {
            for (a,b) in zip(mesh, mean) { let d = (a-b).length * 1_000; sum += d*d }
        }
        return (sum / Double(meshes.count * mean.count)).squareRoot()
    }
    static func rotationDistance(_ a: [Double], _ b: [Double]) -> Double {
        guard a.count == 4, b.count == 4 else { return .infinity }
        let dot = abs(zip(a,b).reduce(0.0) { $0 + $1.0*$1.1 })
        return 2 * acos(min(1, dot)) * 180 / .pi
    }
    static func maxRotationDistance(_ quaternions: [[Double]]) -> Double {
        var maximum = 0.0
        for i in quaternions.indices {
            for j in 0..<i { maximum = max(maximum, rotationDistance(quaternions[i], quaternions[j])) }
        }
        return maximum
    }
    static func validTopology(_ vertices: [MeshPoint], _ indices: [Int]) -> Bool {
        !vertices.isEmpty && !indices.isEmpty && indices.count % 3 == 0 &&
        indices.allSatisfy { $0 >= 0 && $0 < vertices.count }
    }
    static func format(_ value: Double?, digits: Int = 2) -> String {
        guard let value, value.isFinite else { return "—" }
        return String(format: "%.*f", digits, value)
    }
}

struct StableWindow {
    static let minFrames = 8
    static let minDuration = 0.6
    static let maxDuration = 1.5
    static let maxFrames = 28
    static let minInterval = 0.05
    static let maxGap = 0.25
    // Design-time heuristics requiring real-device testing, not clinical tolerances.
    static let maxJitterModelMM = 1.5
    static let maxDistanceVariationPercent = 6.0
    static let maxRotationDriftDegrees = 4.0
    private(set) var samples: [FrameSample] = []
    mutating func reset() { samples.removeAll(keepingCapacity: true) }

    @discardableResult
    mutating func append(_ sample: FrameSample) -> Bool {
        guard sample.timestamp.isFinite, MeshMath.validTopology(sample.vertices, sample.triangleIndices),
              sample.vertices.allSatisfy(\.isFinite), sample.blendShapes.values.allSatisfy(\.isFinite),
              sample.estimatedCameraDistanceM.isFinite, sample.estimatedCameraDistanceM > 0,
              sample.orientation.count == 4, sample.orientation.allSatisfy(\.isFinite),
              abs(sample.orientation.reduce(0) { $0 + $1*$1 } - 1) < 0.01 else { reset(); return false }
        if let previous = samples.last {
            let gap = sample.timestamp - previous.timestamp
            if gap < 0 || gap > Self.maxGap || sample.vertices.count != previous.vertices.count ||
                sample.triangleIndices != previous.triangleIndices || sample.trueDepthHardwareAvailable != previous.trueDepthHardwareAvailable { reset() }
            else if gap < Self.minInterval - 0.000_001 { return false }
        }
        samples.append(sample)
        samples.removeAll { sample.timestamp - $0.timestamp > Self.maxDuration }
        if samples.count > Self.maxFrames { samples.removeFirst(samples.count - Self.maxFrames) }
        return true
    }
    var result: WindowResult? {
        guard let first = samples.first, let last = samples.last,
              let mesh = MeshMath.meanMesh(samples.map(\.vertices)),
              let jitter = MeshMath.rmsScatter(samples.map(\.vertices), around: mesh) else { return nil }
        let distances = samples.map(\.estimatedCameraDistanceM)
        guard let meanDistance = MeshMath.mean(distances), meanDistance > 0,
              let low = distances.min(), let high = distances.max() else { return nil }
        let duration = last.timestamp - first.timestamp
        let q = FrameQuality(frames: samples.count, windowDurationMs: duration*1_000,
                             vertexJitterModelMM: jitter,
                             estimatedDistanceVariationPercent: (high-low)/meanDistance*100,
                             rotationDriftDegrees: MeshMath.maxRotationDistance(samples.map(\.orientation)))
        let complete = q.frames >= Self.minFrames && duration >= Self.minDuration - 0.000_001
        let stable = complete && jitter <= Self.maxJitterModelMM && q.estimatedDistanceVariationPercent <= Self.maxDistanceVariationPercent &&
            q.rotationDriftDegrees <= Self.maxRotationDriftDegrees
        // Average coefficients available on every frame only; never fill missing values with zero.
        var coefficients: [String: Double] = [:]
        for key in first.blendShapes.keys {
            let values = samples.compactMap { $0.blendShapes[key] }
            if values.count == samples.count { coefficients[key] = MeshMath.mean(values) }
        }
        return WindowResult(vertices: mesh, triangleIndices: first.triangleIndices, blendShapes: coefficients,
                            quality: q, estimatedCameraDistanceM: meanDistance,
                            trueDepthHardwareAvailable: first.trueDepthHardwareAvailable,
                            ready: complete, stable: stable)
    }
}

struct WindowResult {
    let vertices: [MeshPoint]
    let triangleIndices: [Int]
    let blendShapes: [String: Double]
    let quality: FrameQuality
    let estimatedCameraDistanceM: Double
    let trueDepthHardwareAvailable: Bool
    let ready: Bool
    let stable: Bool
}

struct PoseAnalysis {
    let pose: FacialPose
    let count: Int
    let neutralCount: Int
    let neutralMesh: [MeshPoint]?
    let expressionMesh: [MeshPoint]?
    let displacementModelMM: [Double]?
    let meanDisplacement: Double?
    let peakDisplacement: Double?
    let repeatScatter: Double?
    let meanIntraCaptureJitter: Double?
    let meanCoefficients: [String: Double]

    init(pose: FacialPose, captures: [MeshCapture]) {
        self.pose = pose
        let current = captures.filter { $0.pose == pose }, neutral = captures.filter { $0.pose == .rest }
        count = current.count; neutralCount = neutral.count
        let e = MeshMath.meanMesh(current.map(\.vertices)), n = MeshMath.meanMesh(neutral.map(\.vertices))
        expressionMesh = e; neutralMesh = n
        let d: [Double]?
        if let e, let n { d = MeshMath.distances(e,n) } else { d = nil }
        displacementModelMM = d
        meanDisplacement = d.flatMap { MeshMath.mean($0) }
        peakDisplacement = d?.max()
        repeatScatter = current.count >= 2 ? e.flatMap { MeshMath.rmsScatter(current.map(\.vertices), around: $0) } : nil
        meanIntraCaptureJitter = MeshMath.mean(current.map { $0.quality.vertexJitterModelMM })
        var coefficients: [String: Double] = [:]
        if let first = current.first {
            for key in first.blendShapes.keys {
                let values = current.compactMap { $0.blendShapes[key] }
                if values.count == current.count { coefficients[key] = MeshMath.mean(values) }
            }
        }
        meanCoefficients = coefficients
    }
}
