import Foundation

/// Camera intrinsics in the original calibration reference image coordinate system.
/// The lens lookup represents relative radial magnification for rectification.
struct DepthCalibration: Codable, Equatable {
    let referenceWidth: Double
    let referenceHeight: Double
    let fx: Double
    let fy: Double
    let cx: Double
    let cy: Double
    let skew: Double
    let distortionCenterX: Double
    let distortionCenterY: Double
    let lensMagnification: [Double]

    var valid: Bool {
        [referenceWidth,referenceHeight,fx,fy,cx,cy,skew,distortionCenterX,distortionCenterY].allSatisfy(\.isFinite) &&
        referenceWidth > 0 && referenceHeight > 0 && fx > 0 && fy > 0 &&
        lensMagnification.count >= 2 && lensMagnification.allSatisfy { $0.isFinite && $0 > -1 }
    }

    /// Output rectified image pixel -> source distorted image pixel. All coordinates
    /// are in the calibration reference resolution; sample source with nearest neighbor
    /// to avoid inventing depth across object boundaries.
    func distortedPixel(u: Double, v: Double) -> (x: Double, y: Double)? {
        guard valid, u.isFinite, v.isFinite else { return nil }
        let dx = u-distortionCenterX, dy = v-distortionCenterY
        let farX = max(abs(distortionCenterX),abs(referenceWidth-distortionCenterX))
        let farY = max(abs(distortionCenterY),abs(referenceHeight-distortionCenterY))
        let maxR = hypot(farX,farY)
        guard maxR > 0 else { return nil }
        let radius = hypot(dx,dy)
        let position = max(0,min(Double(lensMagnification.count-1),radius/maxR*Double(lensMagnification.count-1)))
        let low = Int(floor(position)), high = min(low+1,lensMagnification.count-1)
        let fraction = position-Double(low)
        let relative = lensMagnification[low]*(1-fraction)+lensMagnification[high]*fraction
        return (distortionCenterX+dx*(1+relative),distortionCenterY+dy*(1+relative))
    }

    func sourceIndex(u: Double, v: Double, depthWidth: Int, depthHeight: Int) -> (x: Int, y: Int)? {
        guard depthWidth > 0,depthHeight > 0, let q = distortedPixel(u:u,v:v) else { return nil }
        guard q.x.isFinite,q.y.isFinite,q.x>=(-0.5),q.x<referenceWidth-0.5,q.y>=(-0.5),q.y<referenceHeight-0.5 else { return nil }
        let x = Int((((q.x+0.5)*Double(depthWidth)/referenceWidth)-0.5).rounded())
        let y = Int((((q.y+0.5)*Double(depthHeight)/referenceHeight)-0.5).rounded())
        guard x >= 0, x < depthWidth, y >= 0, y < depthHeight else { return nil }
        return (x,y)
    }
    func unproject(u: Double, v: Double, z: Double) -> MeshPoint? {
        guard valid, u.isFinite, v.isFinite, z.isFinite, z > 0 else { return nil }
        let yRay = (v-cy)/fy
        let xRay = (u-cx-skew*yRay)/fx
        return MeshPoint(x:xRay*z,y:yRay*z,z:z)
    }
}

struct DepthGrid: Codable, Equatable {
    let columns: Int
    let rows: Int
    let cropFraction: Double
    let calibration: DepthCalibration
    let sourceWidth: Int
    let sourceHeight: Int
    let selfReportedAbsoluteDepth: Bool

    var cellCount: Int { columns*rows }
    var valid: Bool {
        columns > 1 && rows > 1 && columns <= 160 && rows <= 160 &&
        cropFraction > 0 && cropFraction <= 1 && sourceWidth > 0 && sourceHeight > 0 &&
        calibration.valid && selfReportedAbsoluteDepth &&
        abs((Double(sourceWidth)/Double(sourceHeight))/(calibration.referenceWidth/calibration.referenceHeight)-1) < 0.02
    }
    func referencePixel(index: Int) -> (u: Double, v: Double)? {
        guard index >= 0, index < cellCount else { return nil }
        let x = index%columns, y = index/columns
        return ((0.5-cropFraction/2+cropFraction*(Double(x)+0.5)/Double(columns))*calibration.referenceWidth-0.5,
                (0.5-cropFraction/2+cropFraction*(Double(y)+0.5)/Double(rows))*calibration.referenceHeight-0.5)
    }
    func point(index: Int, z: Double) -> MeshPoint? {
        guard let p = referencePixel(index:index) else { return nil }
        return calibration.unproject(u:p.u,v:p.v,z:z)
    }
}

enum DepthMath {
    static func validDepth(_ z: Double) -> Bool { z.isFinite && z >= 0.15 && z <= 1.0 }
    static func median(_ xs: [Double]) -> Double? {
        guard !xs.isEmpty else { return nil }
        let a = xs.sorted(), n = a.count
        return n%2 == 1 ? a[n/2] : (a[n/2-1]+a[n/2])/2
    }
    static func sd(_ xs: [Double]) -> Double? {
        guard xs.count >= 2,let m = MeshMath.mean(xs) else { return nil }
        return (xs.reduce(0) { $0+($1-m)*($1-m) }/Double(xs.count-1)).squareRoot()
    }
    static func countValid(_ depths: [Double?]) -> Int { depths.compactMap { $0 }.count }
    static func patchDepths(_ capture: DepthSnapshot, index: Int, radius: Int = 2) -> [Double] {
        guard index >= 0,index < capture.grid.cellCount else { return [] }
        let x = index%capture.grid.columns,y = index/capture.grid.columns
        var values: [Double] = []
        for j in max(0,y-radius)...min(capture.grid.rows-1,y+radius) {
            for i in max(0,x-radius)...min(capture.grid.columns-1,x+radius) {
                if let v = capture.depthsM[j*capture.grid.columns+i] { values.append(v) }
            }
        }
        return values
    }
    static func axialStep(_ capture: DepthSnapshot, first: Int, second: Int) -> Double? {
        guard first != second else { return nil }
        let a = patchDepths(capture,index:first), b = patchDepths(capture,index:second)
        let dx = abs(first%capture.grid.columns-second%capture.grid.columns)
        let dy = abs(first/capture.grid.columns-second/capture.grid.columns)
        guard max(dx,dy) >= 5,a.count >= 15,b.count >= 15,
              let az = median(a),let bz = median(b) else { return nil }
        return abs(bz-az)*1000
    }
    static func axialDifference(_ baseline: DepthSnapshot, _ current: DepthSnapshot) -> [Double?]? {
        guard baseline.grid == current.grid,baseline.source == current.source else { return nil }
        return zip(baseline.depthsM,current.depthsM).map { pair in
            guard let a = pair.0,let b = pair.1 else { return nil }
            return (b-a)*1000
        }
    }
}

struct DepthFrame {
    let time: TimeInterval
    let grid: DepthGrid
    let depthsM: [Double?]
}
struct DepthWindowQuality: Codable {
    let frames: Int
    let durationMs: Double
    let coverage: Double
    let temporalScatterMM: Double
}
struct DepthCandidate {
    let grid: DepthGrid
    let depthsM: [Double?]
    let quality: DepthWindowQuality
    let complete: Bool
    let stable: Bool
}
struct DepthSnapshot: Codable, Identifiable {
    let id: UUID
    let created: Date
    let source: String
    let grid: DepthGrid
    let depthsM: [Double?]
    let quality: DepthWindowQuality
    func cloud() -> [MeshPoint] {
        depthsM.enumerated().compactMap { i,depth in depth.flatMap { grid.point(index:i,z:$0) } }
    }
}
struct ReferenceTrial: Codable, Identifiable {
    let id: UUID
    let captureID: UUID
    let source: String
    let firstCell: Int
    let secondCell: Int
    let expectedStepMM: Double
    let observedStepMM: Double
    var signedErrorMM: Double { observedStepMM-expectedStepMM }
}
struct DepthReport: Encodable {
    let schema = "on-white-truedepth-lab-v1"
    let prototype = true
    let clinicalUse = false
    let coordinateSystem = "Rectified camera-axis coordinates in meters; x right, y down, z forward; no physical accuracy established"
    let generatedAt: Date
    let snapshots: [DepthSnapshot]
    let referenceTrials: [ReferenceTrial]
}

struct DepthWindow {
    static let minFrames = 8
    static let minSpan = 0.6
    static let maxSpan = 1.5
    static let maxFrames = 18
    static let minGap = 0.075
    static let maxGap = 0.35
    static let minCoverage = 0.65
    static let maxScatterMM = 3.0 // provisional repeatability gate; not accuracy
    private(set) var frames: [DepthFrame] = []

    mutating func reset() { frames.removeAll(keepingCapacity:true) }
    @discardableResult
    mutating func append(_ incoming: DepthFrame) -> Bool {
        guard incoming.time.isFinite,incoming.grid.valid,incoming.depthsM.count == incoming.grid.cellCount,
              incoming.depthsM.allSatisfy({ $0.map(DepthMath.validDepth) ?? true }),
              Double(DepthMath.countValid(incoming.depthsM))/Double(incoming.grid.cellCount) >= Self.minCoverage else { reset(); return false }
        if let last = frames.last {
            let gap = incoming.time-last.time
            if gap < 0 || gap > Self.maxGap || incoming.grid != last.grid { reset() }
            else if gap < Self.minGap-0.000001 { return false }
        }
        frames.append(incoming)
        frames.removeAll { incoming.time-$0.time > Self.maxSpan }
        if frames.count > Self.maxFrames { frames.removeFirst(frames.count-Self.maxFrames) }
        return true
    }

    var result: DepthCandidate? {
        guard let first = frames.first,let last = frames.last else { return nil }
        let n = frames.count, size = first.grid.cellCount
        let required = Int(ceil(0.8*Double(n)))
        var means = Array<Double?>(repeating:nil,count:size)
        var ss = 0.0, observations = 0
        for index in 0..<size {
            let values = frames.compactMap { $0.depthsM[index] }
            guard values.count >= required, let m = MeshMath.mean(values) else { continue }
            means[index] = m
            for z in values { let e = (z-m)*1000;ss += e*e;observations += 1 }
        }
        let coverage = Double(DepthMath.countValid(means))/Double(size)
        let scatter = observations>0 ? (ss/Double(observations)).squareRoot() : .infinity
        let span = last.time-first.time
        let quality = DepthWindowQuality(frames:n,durationMs:span*1000,coverage:coverage,temporalScatterMM:scatter)
        let complete = n>=Self.minFrames && span>=Self.minSpan-0.000001
        return DepthCandidate(grid:first.grid,depthsM:means,quality:quality,complete:complete,
                              stable:complete && coverage>=Self.minCoverage && scatter<=Self.maxScatterMM)
    }
}
