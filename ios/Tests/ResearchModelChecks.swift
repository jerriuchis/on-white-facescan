import Foundation

@main
struct ModelChecks {
    static func main() throws {
        let vertices = [MeshPoint(x:0,y:0,z:0),MeshPoint(x:0.01,y:0,z:0),MeshPoint(x:0,y:0.01,z:0)]
        let indices = [0,1,2]
        func sample(_ time: Double, shift: Double = 0, range: Double = 0.35,
                    orientation: [Double] = [0,0,0,1], topology: [Int] = [0,1,2]) -> FrameSample {
            FrameSample(timestamp:time,
                        vertices:vertices.map { MeshPoint(x:$0.x+shift,y:$0.y,z:$0.z) },
                        triangleIndices:topology, blendShapes:["jawOpen":0.2],
                        estimatedCameraDistanceM:range, orientation:orientation, trueDepthHardwareAvailable:true)
        }
        var buffer = StableWindow()
        for i in 0..<8 { precondition(buffer.append(sample(Double(i)*0.1))) }
        let stable = buffer.result!
        precondition(stable.stable && stable.quality.frames == 8)
        precondition(stable.quality.vertexJitterModelMM < 0.000001)
        precondition(abs(stable.quality.windowDurationMs-700) < 0.000001)
        precondition(stable.triangleIndices == indices)
        precondition(stable.blendShapes["jawOpen"] != nil)

        buffer.reset()
        for i in 0..<8 { buffer.append(sample(Double(i)*0.1,shift:i.isMultiple(of: 2) ? 0.004 : -0.004)) }
        precondition(buffer.result?.ready == true && buffer.result?.stable == false)
        buffer.reset()
        for i in 0..<8 { buffer.append(sample(Double(i)*0.1,range:i.isMultiple(of: 2) ? 0.32 : 0.4)) }
        precondition(buffer.result?.stable == false)
        buffer.reset()
        let r = 10.0 * Double.pi / 180
        for i in 0..<8 { buffer.append(sample(Double(i)*0.1,orientation:i.isMultiple(of: 2) ? [0,0,0,1] : [0,sin(r/2),0,cos(r/2)])) }
        precondition(buffer.result?.stable == false)
        buffer.reset()
        buffer.append(sample(0)); buffer.append(sample(0.8))
        precondition(buffer.samples.count == 1)
        precondition(!buffer.append(sample(0.9,topology:[0,3,8])))
        precondition(buffer.samples.isEmpty)
        buffer.append(sample(1)); buffer.append(sample(1.02))
        precondition(buffer.samples.count == 1)

        func capture(_ pose: FacialPose, _ repeatNumber: Int, _ shift: Double) -> MeshCapture {
            let s = sample(0,shift:shift)
            return MeshCapture(id:UUID(),pose:pose,repeatNumber:repeatNumber,vertices:s.vertices,
                               blendShapes:s.blendShapes,quality:stable.quality,
                               estimatedCameraDistanceM:s.estimatedCameraDistanceM,trueDepthHardwareAvailable:true)
        }
        let captures = [capture(.rest,1,0),capture(.smile,1,0.004),capture(.smile,2,0.006)]
        let result = PoseAnalysis(pose:.smile,captures:captures)
        precondition(result.count == 2 && result.neutralCount == 1)
        precondition(abs((result.meanDisplacement ?? -1)-5) < 0.000001)
        precondition(abs((result.repeatScatter ?? -1)-1) < 0.000001)
        precondition(PoseAnalysis(pose:.frown,captures:captures).meanDisplacement == nil)
        let encoded = try JSONEncoder().encode(NativeReport(source:"synthetic",generatedAt:Date(),triangleIndices:indices,captures:captures))
        let json = try JSONSerialization.jsonObject(with:encoded) as! [String:Any]
        precondition(json["clinicalUse"] as? Bool == false)
        precondition((json["captures"] as? [[String:Any]])?.count == 3)
        print("PASS: stable and unstable windows, frame gaps, invalid topology, movement, repeatability, and report metadata")
    }
}
