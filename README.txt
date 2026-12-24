ON WHITE FaceScan V2 — research prototype only

iPhone: publish index.html to an HTTPS static host (e.g. GitHub Pages, public repository). Safari must grant camera permission. Do not upload patient information. GitHub Pages hosts code only; the app processes frames in browser and downloads model assets from external CDNs. Internet needed for initial loading. No server-side storage implemented.
Computer: in this folder run python -m http.server 8000 then open http://localhost:8000.

Capture neutral rest first, then repeat each expression three times. Keep lighting, camera distance and pose constant. Export CSV or JSON. Clear between volunteers. First neutral scan is baseline. No absolute millimeter measurements. Iris-center distance is an image-plane proxy, not a measured physical interpupillary distance. Quality gates are experimental heuristics, not clinical thresholds; facial asymmetry itself can cause rejection. No lighting or true 3D pose validation. No clinical decisions or treatment eligibility scoring. Do not use for patient care. Research ethics review may be required before volunteer studies.

Methods are research-informed, not an exact replication of any published study. MediaPipe version 0.10.21. Live camera and browser integration not tested in development environment.
