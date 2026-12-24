# ON WHITE FaceScan V3

A browser-based facial movement research prototype for synthetic or non-patient testing only. [Open the app](https://jerriuchis.github.io/on-white-facescan/).

## Workflow
1. Open the app in an HTTPS browser (or serve this folder locally).
2. Import an existing V2 or V3 JSON report, or start the camera.
3. Record neutral rest first; collect three independent repeats of Rest, Brow raise, Frown and Smile, returning to neutral between repeat captures.
4. Review the selected expression's mean, mean difference from neutral, and sample SD. For V3 scans, the movement map displays selected normalized landmark coordinates and displacement arrows.
5. Optionally load an earlier JSON report in Session comparison. Compare matched expressions and capture conditions only.
6. Export the full V3 JSON, measurement CSV, or research summary; or print the selected analysis. Clear the session between volunteers.

## Methods and limits
- V2 imports retain their original measurement records but lack landmark coordinates for the movement map; new V3 neutral and expression captures are needed.
- The first neutral record remains the original per-record delta baseline for backward compatibility. Dashboard and session-summary differences use the mean of all available neutral records. The map uses only captures with V3 point coordinates.
- Geometric values are uncalibrated 2D image-plane ratios divided by apparent iris-center separation, not physical millimeters. Model coefficients are not muscle forces. Repeat variability is the sample SD; there are no validated thresholds or clinical scores.
- Camera quality gates are experimental heuristics; facial asymmetry, pose, camera distance, lighting, occlusion and model error may influence results or rejection.
- This prototype is not a medical device and is not for patient care, diagnosis, treatment eligibility, injection guidance, or treatment planning. Research ethics review may be required for volunteer studies.

## Privacy
Camera frames are processed in the browser; MediaPipe 0.10.21 model and runtime assets are downloaded from external CDNs. The app has no server-side record storage or upload feature. JSON reports can include sensitive derived facial measurements and selected landmarks; do not publish reports or use patient information. Records remain in memory until exported.

## Developer
Run `python -m http.server 8000` from the repository and open `http://localhost:8000`. Camera access requires a secure context and permission. Import and analysis do not require the camera. V3 import, calculations, capture state, and export paths were tested with a mocked browser DOM; live camera and actual iPhone rendering remain unverified.
