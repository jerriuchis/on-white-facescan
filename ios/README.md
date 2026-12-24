# ON WHITE FaceScan Native / 03 — Guided Motion + TrueDepth Lab

Native SwiftUI + Apple ARKit and AVFoundation research prototype for synthetic or non-patient testing. The existing browser version remains at the repository root. This is source code for a separate iPhone app, not a signed IPA or App Store release.

## Open in Xcode

1. On a Mac with Xcode 15 or newer, download or clone this repository.
2. Open `ios/FaceScanNative.xcodeproj`, choose the shared **FaceScanNative** scheme.
3. Select an iPhone simulator and Run for the synthetic demo. The simulator does not provide ARKit face tracking.
4. For a physical iPhone running iOS 17 or later, connect or pair the device, select it as the run destination, choose your Apple development team in Signing & Capabilities, and let Xcode manage signing. If the bundle identifier is unavailable, change it to one under your control. Enable Developer Mode on the iPhone if prompted by Xcode.
5. On supported hardware, launch, select Motion or Depth Lab, grant camera permission, and start the selected camera. Only the consenting research volunteer should be in frame; the app does not identify participants.
6. Record **three Rest** captures first. After each successful capture, return to neutral and explicitly confirm that you relaxed before starting a fresh capture window; the app does not verify the expression or independence of a repeat. After the baseline is complete, record three each of Brow raise, Frown and Smile (the app advances automatically when a pose reaches three and allows selection among unfinished expressions). Hold until the stable-window indicator is ready, then record or explicitly arm one automatic capture. The protocol stops recording and closes the Motion camera after 12 accepted captures.
7. Inspect mean mesh movement, per-vertex magnitude, within-capture frame jitter and repeat scatter. Export JSON or a text summary into a private location and clear the session.

## TrueDepth Lab: sensor-derived reference testing

Choose the **Depth lab** tab for an independent AVFoundation camera session. Motion and Depth Lab stop their camera sessions when switching tabs and do not fuse data. Select **Try synthetic reference demo** to test a simulated stepped object without hardware.

### Capture and calibration
- A compatible front TrueDepth camera is required. The capture output requests a floating-point depth format and disables filtering. RGB video output may be attached for capture-session compatibility, but no RGB delegate retains images.
- The lab requires the provider to report absolute depth and to supply camera intrinsics, reference image dimensions, distortion center and lens magnification lookup. Otherwise metric reconstruction is blocked. This metadata does not establish physical accuracy.
- For each regularly sampled rectified grid location, the lens lookup maps rectified output coordinates to distorted source depth coordinates. Nearest valid source depth is used; no invalid cells are filled or interpolated across surfaces. The original reference intrinsics then unproject the rectified pixel and z depth to camera-coordinate XYZ in meters. The central 70% of the original image is sampled at 72 columns (aspect-matched rows), intentionally downsampled. Mismatched calibration aspect ratios are rejected.
- The prototype accepts depth samples from 0.15 to 1.0 m, a software research filter, not a validated sensor working range. To store a snapshot, it requires at least 8 valid samples over at least 600 ms, at most 1,500 ms/18 samples, 75 ms minimum sample spacing and no gap over 350 ms. At least 65% of cells must be retained, with each retained cell valid in at least 80% of frames. A provisional 3 mm RMS temporal-scatter gate reduces unstable captures; it is not an accuracy tolerance.

### Rigid reference-object test
1. Mount the iPhone in a fixed position. Use a stable, matte stepped reference object with two parallel surfaces perpendicular to the camera axis. Independently determine the actual axial step using a suitable reference instrument.
2. Capture a stable snapshot. On the saved depth map, tap an interior patch A and a separate interior patch B, at least five grid cells apart. The app calculates median axial depths (at least 15 valid cells per 5-by-5 patch). Enter the independently known step distance in mm.
3. Store one trial per snapshot. Reposition and reacquire independently. Review mean signed error and sample SD on repeated trials with the same entered known step and data source. This checks axial step separation, not whole-cloud accuracy or clinical validity. Reference dimensions, camera alignment and surface geometry affect error.
4. Review the rotatable sampled point cloud and, optionally, differences between the first and selected capture at identical rectified pixel locations. Fixed-view axial comparison is blocked if grid/calibration/source differ. It is **not** surface registration, multi-view fusion, physical movement or tissue displacement.
5. Export depth JSON (grid, calibration, sampled depth, trial values) and/or selected point cloud as PLY with XYZ meters. Native schema `on-white-truedepth-lab-v1` is separate from ARKit motion and browser reports. Store locally and privately. No import is implemented.

The sensor stream and derived point cloud still require real-device measurement experiments. Independent traceable ground truth, calibration error characterization, and study validation would be necessary for any physical or clinical accuracy claims.

## Native source
- `FaceScanNative/FaceScanNativeApp.swift`: SwiftUI controls, ARKit camera preview, projected 3D mesh movement views, file export.
- `FaceScanNative/FaceTracking.swift`: ARKit front-camera session, wireframe overlay, face continuity, permission and capture state; synthetic demo.
- `FaceScanNative/ResearchModel.swift`: mesh statistics, frame averaging, report schema.
- `FaceScanNative/TrueDepthCapture.swift`: separate AVFoundation capture, calibration gating, rectification and in-memory state.
- `FaceScanNative/DepthModel.swift`: projection, temporal depth averaging and axial-reference math.
- `FaceScanNative/DepthLabView.swift`: depth maps, known-step reference tests, point-cloud display and exports.
- `Tests/ResearchModelChecks.swift` and `Tests/DepthModelChecks.swift`: deterministic synthetic math tests runnable with Swift.

## Data and measurement method

ARKit's estimated face-anchor-local mesh vertices are used directly, with constant triangle ordering across captures. Camera-relative anchor rotation and estimated range are checked for temporal stability; absolute face frontal alignment and physical dimensions are not independently verified. A camera hardware availability flag is reported, **not confirmation that a raw TrueDepth depth map was acquired**. The Motion tab does not access Apple's Face ID enrollment, match identities, or acquire sensor depth maps. The separate Depth Lab described below captures sampled sensor-derived depth.

The temporal window uses at least eight valid samples spanning at least 600 ms, no more than 1,500 ms or 28 samples, spaced by at least 50 ms. A gap over 250 ms or invalid/topology-changing frame resets collection. The experimental acceptance heuristics are RMS vertex scatter no greater than 1.5 model mm, estimated camera range variation no greater than 6%, and pairwise rotation drift no greater than 4 degrees. The values are engineering starting points, not validated biological or clinical tolerances. Each accepted capture averages its window in face-anchor coordinates.

Comparisons use corresponding vertices in the selected-expression mean mesh and mean neutral mesh. Euclidean distance is shown in **model-coordinate mm** (ARKit estimated model meters multiplied by 1,000), not verified physical tissue displacement. Repeat scatter is RMS vertex deviation from the pose's mean mesh. Frame scatter and repeat scatter are distinct measures of internal consistency. The magnitude map is a 2D projection of model vertex differences, not a clinical heatmap.

Native reports use a distinct `on-white-arkit-research-v1` schema: estimated model vertices, mesh triangle indices, expression coefficients, capture-quality metadata, repeat numbers and a synthetic-vs-ARKit source label. The additive `acquisitionProtocol` and `protocolProgress` fields identify guided-repeat-v1, missing counts and completion. Incomplete exports remain available but are explicitly labeled. Protocol completion is a count-based administrative milestone, not a validated accuracy or clinical threshold. Rest displacement is the rest mean compared with itself, so zero is expected; repeat scatter (available with two or more scans) is more informative. Browser V2–V4 image-plane ratios and native mesh data are not directly interchangeable. Native motion reports can be exported but not imported into this initial app. Depth Lab exports a separate sensor-depth schema.

## Privacy and limitations

No camera photo, RGB video, name, or identity template is saved. The Depth Lab retains downsampled rectified depth grids locally, not raw sensor frames. There is no network transfer or backend in the native code. Mesh geometry and expression coefficients may still be sensitive: do not publish real scan reports, use patient data, or share without appropriate consent. The demo is wholly synthetic.

This prototype is not a medical device or validated for patient care, diagnosis, treatment, injection placement, eligibility, physical measurement, or treatment planning. Live on-device validation is required. Do not compare different individuals or restart and append to an existing live session after tracking is lost. Tracking anchor continuity helps prevent accidental mixing but is not identity verification.

## Public references
- [ARFaceAnchor](https://developer.apple.com/documentation/arkit/arfaceanchor)
- [ARFaceGeometry](https://developer.apple.com/documentation/arkit/arfacegeometry)
- [ARFaceTrackingConfiguration](https://developer.apple.com/documentation/arkit/arfacetrackingconfiguration)
- [Apple face tracking and visualization sample documentation](https://developer.apple.com/documentation/arkit/tracking-and-visualizing-faces)
- [Apple streaming depth data from TrueDepth](https://developer.apple.com/documentation/avfoundation/streaming-depth-data-from-the-truedepth-camera)
- [AVDepthData](https://developer.apple.com/documentation/avfoundation/avdepthdata)
- [AVCameraCalibrationData](https://developer.apple.com/documentation/avfoundation/avcameracalibrationdata)
- [Lens distortion lookup table](https://developer.apple.com/documentation/avfoundation/avcameracalibrationdata/lensdistortionlookuptable)

## Validation and delivery

The repository includes an unsigned simulator compile and deterministic model checks via a macOS GitHub Actions workflow. A successful simulator build is not a signed app or a real-camera test. Device installation and TestFlight distribution require Apple development signing and, for TestFlight, an appropriate Apple Developer Program/App Store Connect setup. Use native non-patient/synthetic tests on a supported iPhone to evaluate behavior before any wider deployment.
