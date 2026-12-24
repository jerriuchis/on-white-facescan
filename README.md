# ON WHITE FaceScan V4

A browser-based facial movement research prototype for synthetic or non-patient testing only. [Open the app](https://jerriuchis.github.io/on-white-facescan/).

## Native iPhone prototype

[ON WHITE FaceScan Native / 03](ios/README.md) is a separate SwiftUI Xcode project with two modes: ARKit Motion for estimated 3D face tracking, and the AVFoundation TrueDepth Lab for calibrated, sampled sensor depth, point clouds and rigid reference-object research tests. Includes guided three-repeat capture with explicit relaxation confirmation, completeness-labeled local exports and synthetic demos. Requires Apple development signing for physical-device installation. The web app remains unchanged.

## Add the web research app to iPhone Home Screen

Open the [browser app](https://jerriuchis.github.io/on-white-facescan/) in Safari, use Share → Add to Home Screen, and enable Open as Web App if offered. The Home Screen icon opens the browser-based FaceScan interface; camera permission and internet access for model assets are still needed. It does not provide native ARKit or TrueDepth depth access, offline support, or clinical validation.

## Workflow
1. Open the app in an HTTPS browser (or serve this folder locally).
2. Import an existing V2, V3 or V4 JSON report, or start the camera.
3. Record neutral rest first; collect three independent repeats of Rest, Brow raise, Frown and Smile, returning to neutral between repeat captures.
4. Review the selected expression's mean, mean difference from neutral, and sample SD. V3 and V4 captures support a selected-landmark displacement vector map; V4 also includes magnitude circles and a numeric table.
5. Optionally load an earlier JSON report in Session comparison. Compare matched expressions and capture conditions only.
6. Export the full V4 JSON, measurement CSV, or research summary; or print the selected analysis. Clear the session between volunteers.

## Frame-averaged capture (V4)
- Hold the selected expression. The capture window requires at least eight valid samples over at least 600 ms, with at most 1,500 ms of recent samples and at most 28 frames. Sampling is spaced at least 50 ms apart; a gap over 250 ms or an invalid frame resets the window.
- The experimental stability gates are maximum RMS selected-point scatter of 0.025 IPD; apparent iris-spacing range divided by mean of 6%; and in-plane roll range of 3 degrees. These are software heuristics chosen for prototyping, **not validated accuracy cutoffs**. They may need adjustment after testing real hardware.
- Manual recording or an explicitly armed, one-shot automatic capture averages the recent stable window; each capture clears the buffer. Automatic mode disarms after one capture or on switching expressions, stopping or replacing the session.
- V4 export includes the sample count, duration and three consistency measures. Temporal variation is distinct from repeat-scan sample SD and neither proves physical accuracy. The magnitude view shows discrete point movements, not a continuous tissue heatmap.

## Methods and limits
- V2 imports retain their original measurement records but lack landmark coordinates for the movement map; new V3/V4 neutral and expression captures are needed.
- The first neutral record remains the original per-record delta baseline for backward compatibility. Dashboard and session-summary differences use the mean of all available neutral records. The map uses only captures with V3/V4 point coordinates.
- Geometric values are uncalibrated 2D image-plane ratios divided by apparent iris-center separation, not physical millimeters. Model coefficients are not muscle forces. Repeat variability is the sample SD; there are no validated thresholds or clinical scores.
- Camera quality gates are experimental heuristics; facial asymmetry, pose, camera distance, lighting, occlusion and model error may influence results or rejection.
- This prototype is not a medical device and is not for patient care, diagnosis, treatment eligibility, injection guidance, or treatment planning. Research ethics review may be required for volunteer studies.

## Privacy
Camera frames are processed in the browser; MediaPipe 0.10.21 model and runtime assets are downloaded from external CDNs. The app has no server-side record storage or upload feature. JSON reports can include sensitive derived facial measurements and selected landmarks; do not publish reports or use patient information. Records remain in memory until exported.

## Developer
Run `python -m http.server 8000` from the repository and open `http://localhost:8000`. Camera access requires a secure context and permission. Import and analysis do not require the camera. V2/V3/V4 import compatibility, synthetic frame averaging, stability heuristics, one-shot capture, calculations, and export paths were tested with a mocked browser DOM; live camera and actual iPhone rendering remain unverified.

## Public technical references
- [Apple ARKit face anchor](https://developer.apple.com/documentation/arkit/arfaceanchor): public example of face orientation, geometry and expression representations. Native ARKit and depth have not been implemented in this browser app.
- [AWS face liveness documentation](https://docs.aws.amazon.com/rekognition/latest/dg/face-liveness.html): reference for guided camera capture; FaceScan does not implement identity verification or liveness classification.
- [NIST 1:1 face verification evaluation](https://pages.nist.gov/frvt/html/frvt11.html): example of transparent independent evaluation. Its identity recognition performance does not validate facial movement measurements.
- [MediaPipe](https://github.com/google-ai-edge/mediapipe): existing landmark tracking runtime. No proprietary identity-matching technology was copied.
