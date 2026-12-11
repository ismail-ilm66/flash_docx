# Flash Dox — Offline Document Scanner

**Flutter · Dart · OpenCV · Google ML Kit · Android & iOS**

<p align="center">
  <img src="docs/before_after.jpg" alt="A printed form lying at an angle on a wooden desk, and the same form after Flash Dox's edge detection, perspective correction and Auto filter" width="820">
</p>
<p align="center"><sub>Left: the photo as taken. Right: Flash Dox's output after automatic edge detection, perspective correction and the Auto filter.<br>Photo by <a href="https://unsplash.com/photos/a-wooden-table-topped-with-papers-and-a-pen-spScdgWY-_c">2H Media</a> on Unsplash.</sub></p>

Flash Dox is a cross-platform mobile app that turns phone photos into clean, print-ready documents. You capture or import a page, the app finds the document's edges, corrects perspective and lighting, and exports the result as a PDF, JPG or PNG. It also makes real-size ID card print sheets and passport photos, and lets you sign documents. Detection, enhancement, OCR, background removal and PDF generation all run on the device, with no server, no account and no network needed.

---

## Highlights

- Built a **production-structured Flutter app (~38,000 lines of hand-written Dart)** using **Clean Architecture** across 12 feature modules, with **BLoC** state management, **dependency injection** (`get_it` + `injectable`) and a **pure-Dart domain layer**.
- Implemented an **on-device computer-vision pipeline in OpenCV** (about 5,400 lines) covering multi-strategy edge detection, a live page outline on the camera, bent-page flattening, perspective warp, orientation correction, illumination correction, paper whitening, white balance, CLAHE, noise-adaptive denoising, adaptive thresholding, blur detection, finger detection and removal, and person/background matting.
- **Ported a Python/NumPy image pipeline to Dart line by line** and backed it with **automated parity tests**. Every filter matches the reference to within **0.07 grey levels on average** (99th percentile ≤ 3), and the OCR and black-and-white outputs are **pixel-identical**.
- Designed a **finish-once render pipeline**: each page is warped and cleaned once, and its filter runs **once**, at the export size, while the user is still shooting. Enhance, the viewer, the thumbnail and the PDF all use that one result, so opening Enhance on 10 finished pages takes about 0.3 s on a low-end test phone and the PDF builds in about 0.6 s.
- Wrote a **custom background job runner** with two long-lived isolates: a **heavy worker** with interactive and background lanes (warp, filters, detection) and a **light worker** for thumbnails, filter previews and PDF assembly, so quick jobs never wait behind a long filter run. A job made **outdated** by a newer edit stops between its steps instead of finishing for nothing.
- Added a **low-RAM mode** driven by a native memory query (Kotlin / Swift), which caps render sizes and uses a cheaper denoise on clean photos on phones with ≤ 3 GB of RAM.
- Handled **48–200 MP photos** without running out of memory: the app **parses JPEG headers directly** to read image size without decoding, decodes at reduced scale when the target allows, shrinks imports to 3264 px, and never makes a page longer than 2000 px (~170 DPI on A4).
- Designed **non-destructive editing**. Every edit is stored as data, processed images are caches that can be rebuilt at any time, and an unfinished scan is saved as a **draft** that survives the app being killed.
- Built **native platform integrations**: an Android share-intent receiver, device channels, HEIC conversion and a CameraX warm-up in **Kotlin**, a patched camera plugin, and an iOS **Share Extension** in **Swift**.
- Generated **true-to-size print layouts** for ID cards (ISO ID-1, 85.6 × 54 mm), passports (ID-3) and passport photo sheets (35 × 45 mm and US 2 × 2 in), with double-sided and single-page PDF output and dashed cut lines.
- Built a **testing and CI setup**: **560+ tests in 69 files** (unit, bloc, widget, large-font UI and **golden**), a database **migration test**, OpenCV benchmarks, a screen-capture harness, an on-device timing log and a **GitHub Actions** pipeline for analysis, tests and an Android build.

---

## Computer vision at a glance

All of it runs on the phone, with OpenCV called from Dart over FFI. Details are in [Image-processing engine](#image-processing-engine).

| Area | What was built |
|---|---|
| **Reference port** | A Python/NumPy pipeline ported line by line, with parity tests: **≤ 0.07 grey levels mean difference**, p99 ≤ 3, OCR and B&W **pixel-identical**. NumPy's `median`, `percentile` and `astype(uint8)` rounding re-implemented exactly so errors don't build up from step to step. |
| **Detection and geometry** | **Multi-cue document detection** (Canny edges, Otsu on LAB lightness, inverse Otsu on HSV saturation) → convex hull → `approxPolyDP` → minimum-area-rectangle fallback, scored on corner angles, area, rectangularity and expected aspect ratio. **Magnetic edges** from `HoughLinesP`, collinear-segment merging and line intersections. A **live page outline** on the camera preview (320 px analysis frames in their own isolate) whose corners are refined at capture, so most shots skip full detection. Perspective warp with **bent-page flattening**, and **orientation correction without EXIF** using the motion sensors' reading at capture time. |
| **Enhancement** | **Illumination normalisation** (dividing by an estimated paper background), gray-world white balance, CLAHE on lightness only and paper whitening, all in **float**, which removed the contour and "marble" artefacts that rounding had caused. **Noise-adaptive denoising**: σ estimated per image, a bilateral filter on luma only, chroma smoothed at ¼ size (~20× faster than the non-local means it replaced). Adaptive-threshold B&W, a separate OCR render (Google ML Kit), and **finger detection** (skin colour entering from the page edge) with removal on request. |
| **Quality analysis** | **Partial-blur detection** on a 3 × 3 grid: the ratio of median Laplacian to gradient on each cell's strongest edges (≈ 1/σ of the blur). A retake is suggested only when part of the page is clearly softer than the rest. |
| **Segmentation and matting** | Passport-photo background replacement: ML Kit selfie segmentation on a head-and-shoulders crop, a **guided filter** that keeps the soft hair edge, then **blur-fusion foreground estimation** (Forte & Pitié 2021) so the old wall colour is removed from edge pixels before blending with the new background. A mask covering under 5 % or over 95 % keeps the photo's own background. |
| **Mobile performance** | A **finish-once render architecture**: each page is warped, cleaned and filtered once at export size while the user shoots, and Enhance, the viewer and the PDF reuse that result (a turned page is the same result turned). A heavy worker with priority lanes plus a light worker, outdated jobs stopped mid-run, a **low-RAM mode**, explicit native `Mat` ownership checked by a test, and **JPEG header parsing + reduced-scale decoding** for 48–200 MP photos. |

---

## Features

| Area | What it does |
|---|---|
| **Capture** | Camera with Document, ID Card (front + back), Passport and Passport photo modes. A 4:3 preview that shows exactly what the photo will contain, a live page outline with optional auto capture, instant shutter, focus and exposure on the page, flash, HD, low-light and tilt hints, shutter sound and haptics. The screen opens at once and the camera starts behind "Starting camera…". |
| **Import** | Multi-select from the gallery or Files app, plus images shared *into* the app from WhatsApp, Files and other apps (Android and iOS). Imports take the camera's pipeline: upright, at most 3264 px, HEIC converted and transparent PNGs put on white, and a picture with no page found used whole. Adjust edges opens with the first picture; the rest join as they're ready. |
| **Auto clean-up** | Orientation fix (even without EXIF), edge detection, bent-page flattening, perspective correction and automatic enhancement, applied to imports as well as camera shots. A check flags pages where part of the page is blurry and offers a retake, and fingers holding the page are found and can be removed with one tap. |
| **Manual adjust** | Drag corners with a magnifier loupe and **magnetic edges** that snap to detected lines and corners. Shape validation keeps the crop a valid convex quad. Rotate, retake, re-run detection. Back from Enhance returns here. |
| **Filters** | Original, Auto (colour), ID colour, Color boost, Grayscale and B&W print, with brightness and contrast sliders and *apply to all pages*. Finished pages open at once; a page still being made shows its crop under "Enhancing…" until its result is ready. |
| **Documents** | Multi-page documents with smart names, folders (Bills, IDs, Education, Receipts, Office), rename, drag-to-reorder, add and delete pages. Long-press in Recent to select several documents and delete (with Undo), share or move them. |
| **Viewer** | Opens on saved 1600 px display images, so pages appear instantly and never show the unfiltered photo. Pinch to zoom, page counter. |
| **OCR** | Offline text extraction with Google ML Kit, run on a dedicated OCR-optimised render rather than the user's chosen filter. Edit, copy, or share the text as `.txt`. |
| **Export** | PDF / JPG / PNG through the system share sheet or saved to the phone. Smaller file (1200 px, q70), Standard (1600 px, q80) or Best for printing (2000 px, q92) with a per-page size estimate, page size (Auto, A4, Letter, same as scan), layout, image size, a maximum file size, and an optional "Scanned with Flash Dox" footer. A page whose filter fails is retried, then the user is asked (Retry or Use without filter), so a page is never shared unfiltered silently. The last choices are remembered per scan type. |
| **Print layouts** | Cut-ready ID card and passport sheets at real physical size, as a double-sided PDF, a one-page PDF or an image, with a full-width swipeable preview and a front/back swap. |
| **Passport photos** | On-device background removal (ML Kit selfie segmentation + matting) with white, off-white, light blue, sky blue or dark blue backgrounds, Original or Natural (white balance and exposure only; the face is never retouched), several people on one sheet, and up to 25 photos on A4 as PDF or JPG. |
| **Signature** | Draw a signature once (smoothed with Catmull-Rom splines) or lift one from a photo, then place it on any page. |
| **Reduce size** | Make a PDF or photos fit a size limit (e.g. for an upload form), with a custom maximum in KB. |
| **Settings** | System / Light / Dark theme, scan and export defaults, footer, storage usage, privacy policy, FAQ, rate and share. |

---

## Architecture

```
presentation (pages, widgets, blocs/cubits)
        │
        ▼
domain (entities, repository contracts, use cases)   ← pure Dart, no Flutter imports
        ▲
        │
data (Drift DB, OpenCV, ML Kit, PDF implementations)
```

- **Feature-first layout.** Each feature (`documents`, `scanner`, `editor`, `ocr`, `export`, `print_layout`, `photo`, `signature`, `reduce`, `rewards`, `settings`, `splash`) has its own `data / domain / presentation` layers.
- **Dependency inversion for every heavy dependency.** Image processing, OCR, background segmentation, person masking, PDF building and the premium-feature gate are interfaces in the domain layer (`ImageProcessor`, `TextRecognizer`, `BackgroundSegmenter`, `PersonMasker`, `PdfBuilder`, `RewardGate`) with concrete implementations in data. Each one can be swapped or mocked in tests.
- **Functional error handling.** Repositories return `Either<Failure, T>` (`fpdart`), so failures are values instead of thrown exceptions.
- **Immutable models and sealed states.** `freezed` entities, plus sealed `Idle / Working(progress) / Done / Failed` states for every long-running job.
- **Strategy pattern for scan modes.** A `ScanModeRules` object per mode defines page limits, card sides, target aspect ratio and completion rules, so widgets contain no `if (mode == …)` branches.
- **Declarative navigation.** `go_router` with a `StatefulShellRoute` for the bottom navigation, plus back-navigation guards: Camera and Adjust edges ask before discarding a scan, and drafts are autosaved.
- **Build flavors** as separate Dart entry points (`main_dev.dart` / `main_prod.dart`); dev adds bloc logging, prod silences logs.

### State management

| Type | Used for |
|---|---|
| **Bloc** (event-driven) | `ScanSessionBloc` (capture queue), `PageEditorBloc`, `ExportBloc` |
| **Cubit** (simple screens) | Home (incl. multi-select), Viewer, OCR, Print layout, Settings, Theme, Rewards |

`bloc_concurrency` transformers control how events overlap. Preview renders are debounced and `restartable`, so moving a slider quickly cancels the old render instead of queueing stale ones.

---

## Image-processing engine

The core of the app is an OpenCV pipeline of about 5,400 lines (`features/editor/data/opencv/pipeline.dart`). It is written as small synchronous functions that can be tested in isolation and run inside the background isolate.

### Capture
- **Photos kept as the camera saved them.** The scanner camera is camerawesome (a patched copy in `packages/camerawesome`): a 4:3 preview, ~8 MP photos (HD: the sensor's largest) and a separate 320 px NV21 analysis stream for the live outline. A photo is never decoded or re-encoded to make it upright: the turn it needs (`tagUpright`, from the EXIF tag and what the camera knew) is written into its EXIF orientation tag, and every read applies it.
- **Live outline.** The camera's 320 px analysis frames (about 3 a second, paused while a photo is taken) go to their own long-lived isolate, which finds the page. When the outline is steady (or was seen in the last 0.5 s) the shot starts from those corners and only refines them at 800 px.
- **Prepared while shooting.** Each photo gets a 1000 px work copy and its corners at once (on the interactive lane), then its cleaned base, finger check and finished result in the background (`ScanWarmer` → `PageFinisher`), so Done opens Adjust edges and Enhance on pages that are already made. Done right after a shot opens Adjust edges on the photo with "Finding edges…" until its corners are ready.
- **Imports.** `ImportPipeline` runs each picked picture through the same steps: copied and decoded on the worker (`importOriginal`: reduced decode, upright, at most 3264 px, PNG transparency on white; HEIC converted to JPEG on Android first), then ingested and finished in the background like a camera shot.
- **Partial-blur check.** `blurryRegions` scores a 3 × 3 grid on each cell's strongest edges (median |Laplacian| / |gradient|, about 1/σ for an edge blurred by σ whatever the ink's darkness). A warning needs 2 of 9 cells under 0.4 × the sharpest, which keeps false alarms rare.

### Edge detection
- Builds **several candidate binary maps** for each photo: Canny edges, bright regions (Otsu on LAB lightness), low-saturation regions (inverse Otsu on HSV saturation) and smoothed variants of both. This finds pale cards on dark tables, documents on busy backgrounds and pages in poor lighting, where edge-only detectors fail.
- Turns contours into quads through a **convex hull → `approxPolyDP` with increasing ε → minimum-area rectangle** fallback. This handles rounded card corners and slightly curled pages.
- Scores candidates on corner angles, area, rectangularity, contact with the image border and **aspect-ratio hints** (ID-1 at 1.585, ID-3 at 1.42). In card modes it searches the on-screen guide frame first.
- **Speed.** The candidate maps are built at 500 px with kernels scaled to match, then scaled up for contour finding and scoring at 800 px (the maps' large openings had taken ~2 s on a low-end phone). A page that already fills the photo (a flat scan, a screenshot) is kept whole without a warp.
- **Magnetic edges:** Canny + `HoughLinesP`, collinear segment merging and line intersections produce snap targets for manual corner adjustment; the page candidates found at capture are reused, not looked for again.

### Cleaning and filters
- **Fast denoise.** A bilateral filter on luma only (YCrCb, 5 px, colour σ = strength × 6), with chroma blurred at quarter size. Strength follows the measured noise (`clamp(σ × 0.8, 3, 6)`), and a clean photo (σ < 1.5) is left alone. It replaced non-local means (round 11c), which cost ~8 s per dim-light page on a low-end phone.
- **Statistics on a sixteenth.** Every percentile, median and gray-world mean is taken on every 4th row and column, through histograms (no sorting); the whitening curve is a 1001-step lookup table.
- **Auto:** gray-world white balance → illumination normalisation (dividing by an estimated paper background) → **paper whitening** → CLAHE on lightness only → slight saturation boost, all in **float**. Rounding between steps used to draw grey "marble" patches and contour lines on plain paper; working in float removes them. Text stays crisp, and stamps and photos keep their colour.
- **ID colour:** sharp, true colours with no background whitening, because a card is not white paper.
- **B&W print:** normalise → adaptive threshold with a block size scaled to the image width → median filter, for photocopy-style output.
- **Page border clean-up:** dark slivers of desk left along the page edge are painted with the paper colour, while content that reaches deeper (a header bar, a photo printed to the edge) is kept.
- **Fingers:** skin-coloured areas entering from the page edge are found on the cleaned 1200 px copy (in the same job that makes the base) and filled with paper when the user taps Remove.
- **Numerical fidelity:** custom `median` and `percentile` functions reproduce NumPy's definitions exactly, and a half-level bias makes OpenCV's rounding match NumPy's `astype(uint8)` truncation. Without these, the port drifts at each step.

### Passport photos
- ML Kit selfie segmentation (behind the `PersonMasker` interface, so a matting model can replace it) runs on a head-and-shoulders crop around the face. `replaceBackground` keeps the mask's soft values, refines them with a **guided filter** on the photo itself, takes the wall's colour out of edge pixels with **blur-fusion foreground estimation** (Forte & Pitié 2021) and feathers the edge 2 px. A mask covering under 5 % or over 95 % keeps the photo's own background, never a flat silhouette. The wide averages run on a ~320 px copy; only per-pixel steps run at full size.
- **Natural** is white balance from the wall and exposure only; nothing smooths or retouches the face. `photoSheetImage` composes JPG sheets with dashed cut lines; PDF sheets place each photo at real size.

### Render pipeline and performance
- **Clean once, filter once.** `CleanBaseService` owns one job per page and crop: decode → warp → denoise → a JPEG base (q95) at the default export size, a 1200 px copy, and the finger check. `PageFinisher` then runs the page's filter **once** at that size and writes the export JPEG, Enhance's 1200 px image and the 240 px thumbnail from the same run. Every filter is split into a `…From(clean)` step, so a filter change only re-runs the cheap part (a quick 1200 px run for the screen, the full one after).
- **Jobs that follow the user.** Jobs are keyed by the page's result key (original + all edits), joined by whoever needs them next and promoted to the interactive lane when the user is waiting. A newer edit **stops** an outdated job, even mid-run, at its next step (decode, warp, clean-up, filter); a page that was only turned reuses its finished result turned (~0.1 s), never warped and filtered again.
- **Size tiers.** 240 px thumbnails, 1200 px Enhance previews, 1600 px viewer images (q85), and exports at Smaller 1200 px (q70), Standard 1600 px (q80) or Best 2000 px (q92).
- **Encode once.** Every output is JPEG-encoded a single time, and PDFs embed those JPEG bytes directly instead of decoding and re-compressing them.
- **Caches that survive saving.** Cache names are keyed on file size and modification time rather than path, so renders made while editing still match after the page moves into its document folder. Older documents get their viewer images built in the background shortly after launch.
- **Huge photos without running out of memory.** Image size is read straight from the JPEG header (no decode), and 48–200 MP photos are decoded at ½ or ¼ scale (`IMREAD_REDUCED_COLOR_*`) when the target size allows.
- **Pre-shrink before warp.** When the target is much smaller than the source, the image is downscaled with `INTER_AREA` before the perspective warp, so the warp itself never has to downsample.
- **Explicit native memory ownership.** OpenCV `Mat`s live outside the Dart GC. Every function follows a documented ownership rule (never dispose an input, always return a new Mat or the same one), and an *ownership matrix* test checks it.
- **Background capture queue.** The shutter is ready again right after `takePicture()`. Pages are processed one at a time in the background; Done opens Adjust edges at once and pages still being prepared join it as they're ready.
- **Two workers.** `IsolateRunner` keeps a heavy worker (one job at a time, interactive before background) and a light worker for thumbnails, filter-strip sketches, crop-only placeholders, turning finished pages and PDF assembly from finished JPEGs, so those never wait behind a filter run. Both start, with OpenCV loaded, right after Home appears, along with the live-outline isolate.
- **Never silently unfiltered.** A page whose export job fails is retried at 1200 px; if that fails too, Share asks whether to retry or use that page without its filter.
- **Footer.** The optional "Scanned with Flash Dox" footer is vector text and a link in PDFs, and a pre-rendered mark alpha-blended onto JPG/PNG pages (`stampFooter`). It moves to the left when a signature sits in the bottom-right corner, and is never added to ID card or passport output.

---

## Data and persistence

- **Drift (SQLite)** stores documents, pages, drafts and the activity log. A **versioned schema (v4) with tested migrations** moves v1 Single/Batch rows into the Document mode and adds folders and draft pages.
- **Reactive queries.** Home watches a `Stream<List<ScanDocument>>`, so it updates on its own after any change.
- A **file store** keeps each page's upright original plus its caches in the document folder, and cleans capture and export temp files after use and on launch.
- `shared_preferences` holds user defaults (scan, export, last share choices per scan type, passport background), which the scan and export flows apply.

---

## Platform integration

- **Android:** a Kotlin `MainActivity` receives `ACTION_SEND` / `ACTION_SEND_MULTIPLE` intents (both cold start and `onNewIntent`) and passes file paths to Dart over a `MethodChannel`. Further channels report free storage (low-space warnings), total and free RAM / `isLowRamDevice` (low-RAM mode), convert HEIC pictures to JPEG (`ImageDecoder`), report the camera warm-up and permission, and, in test builds, collect the app's own log for a crash report. `FlashDoxApplication` starts the CameraX warm-up when the process starts.
- **iOS:** a Swift **Share Extension** target with an app group, so photos shared from other apps open in Flash Dox; `ProcessInfo.physicalMemory` feeds the same device profile.
- **Camera:** camerawesome (CameraX on Android) runs the preview, ~8 MP photos and a small 4:3 analysis stream at once. A patched copy (`packages/camerawesome/FLASHDOX_PATCH.md`) honours the photo size, keeps photos and frames portrait, skips rebinding a session that hasn't changed, starts CameraX on a background thread at app start (only the main back and front cameras) and waits for it without blocking Android's main thread. The camera screen opens first and starts the camera once its transition has finished; the camera is released before leaving and when the app goes to the background.
- **Native splash** (`flutter_native_splash`) hands off to an in-app splash drawn at the same size and position, with night-mode-aware backgrounds.
- **Native build hook config:** the OpenCV build includes only `imgproc`, `imgcodecs` and `photo`, which keeps the binary small.
- **Permissions:** the release build asks for `CAMERA`, plus storage on Android 9 and below only (Save to phone).

---

## Monetisation and privacy

- Android shows an AdMob banner at the bottom of Home (Remote Config `banner_ads_enabled`) and native ads between Recent files (`recent_ad_every`), and has a rewarded video for high-quality export that stays off until Remote Config enables it. Firebase Analytics and Crashlytics are on by default with opt-out controls in Settings, and a Remote Config switch can require a Play update. See [Android release setup](docs/release-checklist.md).
- Document capture, enhancement, OCR and standard export work offline. Document contents and filenames are excluded from custom analytics events.

---

## Design system and UI

- **Theme tokens** and `ThemeExtension`s for full **light and dark** themes, plus a System option. Capture and editing screens stay dark on purpose.
- A **shared widget library of about 20 components** (buttons, dialogs, bottom sheets with pinned footers, segmented pills, sliders, page thumbnails, zoomable pages, dashed add-page tiles, empty/error/loading states) used across screens.
- **Custom SVG icon set** and the **Manrope** typeface (400–800 weights).
- **Localisation-ready**, with every string in ARB files compiled to `AppLocalizations`.
- **Large-font tests** render key screens at large text scales to catch cut-off text, and **golden tests** lock in the shared widgets and the brand mark.

---

## Testing and tooling

| Kind | Examples |
|---|---|
| **Unit** | Quad geometry and crop validity, print-layout and photo-sheet calculators, scan-mode rules, smart names, home sorting and selection, capture orientation, device profile, timing report, OpenCV module availability |
| **Bloc** | `ScanSessionBloc`, `PageEditorBloc`, `ExportBloc` (with `mocktail`) |
| **Integration-style** | Document repository against an in-memory Drift DB, schema migrations, drafts, isolate runner priorities, the light worker and stopping outdated jobs, page render, clean-base and finisher services, imports, export (share, save, footer, max file size, a failed page) |
| **Image pipeline** | Reference-parity test against Python outputs, edge-detection fixtures with labelled ground-truth corners, blur check, page border, "never the raw photo" checks, print, photo and footer renders, Mat ownership matrix |
| **UI** | Large-font screen tests, camera layout and overlay, back guards, zoomable pages |
| **Golden** | Shared widget library and brand mark |
| **Benchmarks** | Tagged `bench` suite that times decode / ingest / enhance / export on 12 MP and 16 MP images, an import against a camera shot, and the detector's map step, and writes a before/after visual evidence sheet |

- **69 test files, 560+ test cases**, linted with **`very_good_analysis`** (strict rules).
- **GitHub Actions CI:** code generation → `flutter analyze` → `flutter test` → Android APK build, triggered on demand.
- **Code generation** with `build_runner` for `freezed`, `json_serializable`, `drift` and `injectable`.
- **Python reference tooling** (`tool/reference/`) regenerates the expected outputs for the parity tests.
- **Screen captures** (`test/tools/screens_test.dart`, tag `screens`) render every main screen to `build/screens/` for design review.

---

## Tech stack

| Category | Technologies |
|---|---|
| Language / framework | Dart 3.10, Flutter 3.38 |
| Architecture | Clean Architecture, feature-first modules, SOLID, Strategy pattern |
| State management | `flutter_bloc`, `bloc_concurrency` |
| DI / navigation | `get_it`, `injectable`, `go_router` |
| Models / errors | `freezed`, `json_serializable`, `fpdart` (`Either`) |
| Persistence | `drift` (SQLite), `shared_preferences` |
| Computer vision | OpenCV via `opencv_dart` (FFI) |
| Machine learning | Google ML Kit Text Recognition and Selfie Segmentation (on-device) |
| Documents | `pdf` (PDF generation), `flutter_svg`, `share_plus`, `gal` |
| Device | `camerawesome` (patched copy), `sensors_plus`, `image_picker`, `file_picker`, `audioplayers` |
| Native | Kotlin (Android `MethodChannel`s), Swift (iOS Share Extension, device channel) |
| Testing / CI | `flutter_test`, `mocktail`, golden tests, `very_good_analysis`, GitHub Actions |

---

## Project structure

```
lib/
├── app/              # app shell, router, DI, theme tokens, flavors, bootstrap
├── core/             # failures, use-case base, constants, services
│                     # (file store, isolate runner + light worker, job
│                     #  abort, device profile, image formats, prefs, share,
│                     #  save, storage, share-in) and perf (timing log,
│                     #  UI-freeze watch, test switches)
├── shared/widgets/   # reusable component library
├── l10n/             # ARB strings → generated AppLocalizations
└── features/
    ├── documents/    # Drift DB, repository, Home (Recent, folders), Viewer
    ├── scanner/      # camera, live outline, scan modes (strategy), import
    │                 # pipeline, capture queue, drafts
    ├── editor/       # OpenCV pipeline, clean-base, page finisher, scan warmer
    │                 # and page render services, Adjust edges, Enhance
    ├── ocr/          # ML Kit recogniser, extracted-text screen
    ├── export/       # PDF / JPG / PNG export, share sheet, footer
    ├── print_layout/ # real-size ID card and passport sheets
    ├── photo/        # passport photos: person mask, segmentation, crop, sheets
    ├── signature/    # draw / lift a signature, place it on a page
    ├── reduce/       # make a PDF or photos fit a size limit
    ├── rewards/      # premium-feature gate (currently unlocks everything)
    ├── settings/
    └── splash/
```

---

## Development

The full product plan (screens, flows, domain model) is in `flash_dox_plan.md`; each round's notes are in `docs/`.

### Commands

```sh
flutter pub get
dart run build_runner build --force-jit --delete-conflicting-outputs
git checkout -- lib/features/documents/domain/entities/   # see note below
flutter gen-l10n                           # after editing lib/l10n/app_en.arb
flutter analyze && flutter test
flutter test --update-goldens test/shared  # after intentional UI changes
flutter test test/tools/screens_test.dart --tags screens --run-skipped --update-goldens

flutter run -t lib/main_dev.dart           # dev flavor: bloc logs
flutter build appbundle -t lib/main_prod.dart
flutter build apk --split-per-abi -t lib/main_prod.dart
flutter build apk --split-per-abi -t lib/main_prod.dart --dart-define=FD_TEST=true   # test build (timing log, test panel)
```

- `--force-jit` is required for `build_runner` on this toolchain: `sqlite3` ships a native build hook that the AOT builder compile does not support.
- `build_runner` currently fails on `quad.dart` and deletes the generated files of the document entities; restore them with the `git checkout` line above. Edit those `.g.dart` files by hand when an entity changes (e.g. a new enum value).
- Flavors are Dart entry points (`main_dev.dart` / `main_prod.dart`), not native product flavors, so no Xcode scheme work is needed.
- Installing on a phone that has a release build: build, sign with the release key (`android/key.properties`) and `adb install -r`. A `flutter run` debug build has a different signature and Android uninstalls the app (and its documents) to install it.
- Many budget phones run a 32-bit Android: give testers the `armeabi-v7a` APK unless the phone is known to be arm64.
- Never run `dart format` on large hand-formatted files such as `camera_page.dart` or `pipeline.dart`: they mix line widths, and it rewraps untouched code.

### Engine notes

* **Reference port.** Detection, warp and filters are a line-by-line port of
  the owner's `tool/reference/flashdox_reference.py`
  (`features/editor/data/opencv/pipeline.dart`). `python3
  tool/reference/dump_reference.py` writes the reference's outputs for every
  photo in `test/fixtures/edges/`; `reference_parity_test.dart` checks the
  Dart port against them (mean difference < 0.3 levels, p99 ≤ 3; OCR and B&W
  print identical). Keep the two in step when either changes. Detection's
  candidate maps are built at 500 px (the reference uses 800), so its corners
  are checked against the reference but not which branch won.
* **Waiting on the reference.** The round 11f fixes to `_paper_background`
  (shadow rim and "smooth inside" test), `_despeckle_L` (keep marks with ink
  nearby), the new `_repair_shadow_edges` and the coloured border in
  `clean_page_border` are to be ported line by line from the updated
  `flashdox_reference.py` (its "Round 12" lines) once it arrives.
* **Render cache version.** When a change alters how saved pages look, bump
  `FileStore.renderVersion` so documents' cached images are rebuilt once.
* **Thresholds to calibrate** on real phones: `CaptureChecks.blurThreshold`
  and `darkThreshold`, and the `blurryRegions` ratio (every capture logs its
  values).
* **Logs.** `[capture]`, `[ingest]`, `[orient]`, `[step]`, `[queue]` and
  `[perf]` lines give per-step timings on a device (debug and profile builds).
  In debug, profile and the test build (`--dart-define=FD_TEST=true`) these
  are also written to `perf.log`:
  * `[FD-PERF] page=3 step=detect ms=412 in=… out=… isolate=worker`: every
    step and worker job (with its wait and lane), the camera's opening steps
    timed from the Scan tap (`camera_tap`, `route_shown`, `perm_ok`,
    `cam_init_start/end`, `first_preview_frame`, `camerax_ready`…), and
    `prepare_steps` / `detect` lines that split those steps further;
  * `[FD-PAGE] page=N id=… key=… state=…`: each page's result (queued, base,
    finished, turned, stale, aborted at a step, failed);
  * `[FD-QUEUE]`, `[FD-MEM]` (resident memory) and `[FD-UI] jank=…` (a frame
    or the UI isolate blocked, with the last step).
  A scan or import is also timed from the first shot to the PDF; the report
  opens with **Copy times** once the file is shared. Settings → About →
  long-press the version shares the log, copies the last report, shares a
  crash log (the phone's own log of the app, for a phone that can't be
  connected) and holds the test switches (live outline, bent pages,
  fingers, grain cleaner, "page 2 fails").
* **Edge fixtures.** `test/fixtures/edges/*.jpg` + corner JSON (README
  there).
* **OpenCV modules:** `hooks.user_defines.dartcv4.include_modules` in
  pubspec — `photo` is required.
* **iOS share-in** needs a one-time Xcode step: see `ios/ShareExtension/README.md`.
* **Benchmarks / evidence:** `flutter test test/bench --tags bench
  --run-skipped` prints timings and writes `docs/round3/results_dart.jpg`.

### Notes

* Edits are non-destructive: `ScanPage.edits` is the source of truth; cleaned
  bases, display images and thumbnails are caches rebuilt by
  `CleanBaseService` and `PageRenderService`.
* All OpenCV / PDF work runs through `IsolateRunner`: one heavy worker
  isolate with an interactive and a background queue, so two heavy renders
  never overlap, and one light worker for small jobs (thumbnails, filter
  sketches, placeholders, PDF assembly). A job cancelled with
  `CancelToken.abort()` stops at its next `JobAbort.check`; `cancel()` only
  takes it out of the queue (used to move it up).
* `pdf` 3.12 pins `archive < 4.1`; `image` is overridden to 4.5.4 in
  `pubspec.yaml` so `flutter_native_splash` builds. Remove the override once
  `pdf` ≥ 3.13 resolves on your Dart SDK.
