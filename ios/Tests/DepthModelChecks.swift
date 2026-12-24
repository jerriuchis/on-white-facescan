import Foundation

@main
struct DepthModelChecks {
    static func main() throws {
        let calibration = DepthCalibration(referenceWidth:640,referenceHeight:480,fx:500,fy:400,cx:320,cy:240,skew:0,
                                           distortionCenterX:320,distortionCenterY:240,lensMagnification:[0,0])
        precondition(calibration.valid)
        let rectified = calibration.distortedPixel(u:420,v:280)!
        precondition(rectified.x == 420 && rectified.y == 280)
        let point = calibration.unproject(u:420,v:280,z:0.5)!
        precondition(abs(point.x-0.1)<1e-10 && abs(point.y-0.05)<1e-10 && point.z == 0.5)
        let source = calibration.sourceIndex(u:319.5,v:239.5,depthWidth:320,depthHeight:240)!
        precondition(source.x == 160 && source.y == 120)
        let distortion = DepthCalibration(referenceWidth:640,referenceHeight:480,fx:500,fy:400,cx:320,cy:240,skew:0,
                                          distortionCenterX:320,distortionCenterY:240,lensMagnification:[0.1,0.1])
        let warped = distortion.distortedPixel(u:420,v:240)!
        precondition(abs(warped.x-430)<1e-10 && warped.y==240)
        let grid = DepthGrid(columns:10,rows:10,cropFraction:0.7,calibration:calibration,sourceWidth:320,sourceHeight:240,selfReportedAbsoluteDepth:true)
        precondition(grid.valid)
        let mismatch = DepthGrid(columns:10,rows:10,cropFraction:0.7,calibration:calibration,sourceWidth:320,sourceHeight:180,selfReportedAbsoluteDepth:true)
        precondition(!mismatch.valid)
        let relative = DepthGrid(columns:10,rows:10,cropFraction:0.7,calibration:calibration,sourceWidth:320,sourceHeight:240,selfReportedAbsoluteDepth:false)
        precondition(!relative.valid)
        let depth: [Double?] = (0..<grid.cellCount).map {$0%10<5 ? 0.35:0.37}
        var window = DepthWindow()
        for i in 0..<8 { precondition(window.append(DepthFrame(time:Double(i)*0.1,grid:grid,depthsM:depth))) }
        let candidate = window.result!
        precondition(candidate.stable && candidate.quality.frames==8 && candidate.quality.coverage==1)
        precondition(candidate.quality.temporalScatterMM<1e-6)
        let snapshot = DepthSnapshot(id:UUID(),created:Date(),source:"synthetic",grid:grid,depthsM:candidate.depthsM,quality:candidate.quality)
        precondition(snapshot.cloud().count==100)
        let measured = DepthMath.axialStep(snapshot,first:51,second:58)!
        precondition(abs(measured-20)<1e-9)
        precondition(DepthMath.axialStep(snapshot,first:51,second:52)==nil)
        let trial = ReferenceTrial(id:UUID(),captureID:snapshot.id,source:"synthetic",firstCell:51,secondCell:58,expectedStepMM:19.5,observedStepMM:measured)
        precondition(abs(trial.signedErrorMM-0.5)<1e-9)
        let changed = DepthSnapshot(id:UUID(),created:Date(),source:"synthetic",grid:grid,depthsM:snapshot.depthsM.map{$0.map{$0+0.005}},quality:candidate.quality)
        precondition(abs(DepthMath.axialDifference(snapshot,changed)![0]!-5)<1e-9)
        let other = DepthSnapshot(id:UUID(),created:Date(),source:"truedepth",grid:grid,depthsM:depth,quality:candidate.quality)
        precondition(DepthMath.axialDifference(snapshot,other)==nil)
        window.reset()
        for i in 0..<8 {
            let fluctuating = depth.map {$0.map{$0+(i.isMultiple(of:2) ? -0.01:0.01)}}
            window.append(DepthFrame(time:Double(i)*0.1,grid:grid,depthsM:fluctuating))
        }
        precondition(window.result?.complete==true && window.result?.stable==false)
        window.reset();window.append(DepthFrame(time:0,grid:grid,depthsM:depth));window.append(DepthFrame(time:0.8,grid:grid,depthsM:depth))
        precondition(window.frames.count==1)
        let missing = Array<Double?>(repeating:nil,count:100)
        precondition(!window.append(DepthFrame(time:0.9,grid:grid,depthsM:missing)) && window.frames.isEmpty)
        let report = DepthReport(generatedAt:Date(),snapshots:[snapshot],referenceTrials:[trial])
        let json = try JSONSerialization.jsonObject(with:JSONEncoder().encode(report)) as! [String:Any]
        precondition(json["clinicalUse"] as? Bool == false)
        print("PASS: calibrated projection, radial mapping, invalid depth, stable windows, known step, axial difference and report flags")
    }
}
