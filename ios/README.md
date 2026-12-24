# ON WHITE FaceScan Native / 01

Native SwiftUI + Apple ARKit research prototype for synthetic or non-patient testing. The existing browser version remains at the repository root. This is source code for a separate iPhone app, not a signed IPA or App Store release.

## Open in Xcode

1. On a Mac with Xcode 15 or newer, download or clone this repository.
2. Open `ios/FaceScanNative.xcodeproj`, choose the shared **FaceScanNative** scheme.
3. Select an iPhone simulator and Run for the synthetic demo. The simulator does not provide ARKit face tracking.
4. For a physical iPhone running iOS 17 or later, connect or pair the device, select it as the run destination, choose your Apple development team in Signing & Capabilities, and let Xcode manage signing. If the bundle identifier is unavailable, change it to one under your control. Enable Developer Mode on the iPhone if prompted by Xcode.
5. On supported hardware, launch, grant camera permission, and start camera. Only the consenting research volunteer should be in frame; the app does not identify participants.
6. Do **Rest** first, then three independent repeats each of Brow raise, Frown and Smile. Hold until the stable-window indicator is ready, then record or explicitly arm one automatic capture. Return to neutral after each repeat.
7. Inspect mean mesh movement, per-vertex magnitude, within-capture frame jitter and repeat scatter. Export JSON or a text summary into a private location and clear the session.

## Native source
- `FaceScanNative/FaceScanNativeApp.swift`: SwiftUI controls, ARKit camera preview, projected 3D mesh movement views, file export.
- `FaceScanNative/FaceTracking.swift`: ARKit front-camera session, wireframe overlay, face continuity, permission and capture state; synthetic demo.
- `FaceScanNative/ResearchModel.swift`: mesh statistics, frame averaging, report schema.
- `Tests/ResearchModelChecks.swift`: deterministic synthetic math tests runnable with Swift.

## Data and measurement method

ARKit's estimated face-anchor-local mesh vertices are used directly, with constant triangle ordering across captures. Camera-relative anchor rotation and estimated range are checked for temporal stability; absolute face frontal alignment and physical dimensions are not independently verified. A camera hardware availability flag is reported, **not confirmation that a raw TrueDepth depth map was acquired**. This app does not access Apple's Face ID enrollment, match identities, or record raw depth maps.

The temporal window uses at least eight valid samples spanning at least 600 ms, no more than 1,500 ms or 28 samples, spaced by at least 50 ms. A gap over 250 ms or invalid/topology-changing frame resets collection. The experimental acceptance heuristics are RMS vertex scatter no greater than 1.5 model mm, estimated camera range variation no greater than 6%, and pairwise rotation drift no greater than 4 degrees. The values are engineering starting points, not validated biological or clinical tolerances. Each accepted capture averages its window in face-anchor coordinates.

Comparisons use corresponding vertices in the selected-expression mean mesh and mean neutral mesh. Euclidean distance is shown in **model-coordinate mm** (ARKit estimated model meters multiplied by 1,000), not verified physical tissue displacement. Repeat scatter is RMS vertex deviation from the pose's mean mesh. Frame scatter and repeat scatter are distinct measures of internal consistency. The magnitude map is a 2D projection of model vertex differences, not a clinical heatmap.

Native reports use a distinct `on-white-arkit-research-v1` schema: estimated model vertices, mesh triangle indices, expression coefficients, capture-quality metadata, repeat numbers and a synthetic-vs-ARKit source label. Browser V2–V4 image-plane ratios and native mesh data are not directly interchangeable. Native reports can be exported but not imported into this initial app.

## Privacy and limitations

No camera photo, video, name, identity template or raw depth map is saved. There is no network transfer or backend in the native code. Mesh geometry and expression coefficients may still be sensitive: do not publish real scan reports, use patient data, or share without appropriate consent. The demo is wholly synthetic.

This prototype is not a medical device or validated for patient care, diagnosis, treatment, injection placement, eligibility, physical measurement, or treatment planning. Live on-device validation is required. Do not compare different individuals or restart and append to an existing live session after tracking is lost. Tracking anchor continuity helps prevent accidental mixing but is not identity verification.

## Public references
- [ARFaceAnchor](https://developer.apple.com/documentation/arkit/arfaceanchor)
- [ARFaceGeometry](https://developer.apple.com/documentation/arkit/arfacegeometry)
- [ARFaceTrackingConfiguration](https://developer.apple.com/documentation/arkit/arfacetrackingconfiguration)
- [Apple face tracking and visualization sample documentation](https://developer.apple.com/documentation/arkit/tracking-and-visualizing-faces)

## Validation and delivery

The repository includes an unsigned simulator compile and deterministic model checks via a macOS GitHub Actions workflow. A successful simulator build is not a signed app or a real-camera test. Device installation and TestFlight distribution require Apple development signing and, for TestFlight, an appropriate Apple Developer Program/App Store Connect setup. Use native non-patient/synthetic tests on a supported iPhone to evaluate behavior before any wider deployment.
