# Melon Segmenter 🍈

**Cut your melon with AI.** Melon Segmenter is an iOS/iPadOS app that isolates a melon from a photo with a single tap, then measures how dense the netting on its rind is. It also keeps a library of the melons you track, with a capture schedule, reminders and a processing queue for field data collection.

Everything runs on the device: the segmentation uses [MobileSAM](https://github.com/ChaoningZhang/MobileSAM) through Core ML, and the net analysis uses a Swift port of the DBL-GNG (Distributed Batch Learning Growing Neural Gas) algorithm. Results can optionally be uploaded to your own Google Drive.

> The app **measures** the rind netting; it does not classify ripeness. The numbers are intended as input for studies of melon appearance, for example ripeness research.

## Screenshots

### iPhone

<table>
  <tr>
    <td align="center"><img src="docs/images/01-home.png" width="220" alt="Home screen"><br><sub><b>1. Home</b><br>Enter a capture index, then take or choose a photo.</sub></td>
    <td align="center"><img src="docs/images/02-select-melon.png" width="220" alt="Photo loaded, waiting for a tap"><br><sub><b>2. Select the melon</b><br>Tap anywhere on the melon.</sub></td>
    <td align="center"><img src="docs/images/03-segmented.png" width="220" alt="Segmented melon cutout"><br><sub><b>3. Segmentation</b><br>MobileSAM cuts the melon out. Retry or continue.</sub></td>
    <td align="center"><img src="docs/images/04-net-analysis.png" width="220" alt="Net analysis results"><br><sub><b>4. Net analysis</b><br>Six-panel breakdown with metrics.</sub></td>
  </tr>
</table>

### iPad: melon library and field workflow

<table>
  <tr>
    <td align="center"><img src="docs/images/ipad-08-melon-list.jpg" width="300" alt="Melon list"><br><sub><b>Melon library</b><br>Every tracked melon with its HST (days after planting). A banner shows when today is a capture day.</sub></td>
    <td align="center"><img src="docs/images/ipad-06-melon-list-queue.jpg" width="300" alt="Melon list with processing queue"><br><sub><b>Processing queue</b><br>Photos taken in the field wait here; <i>Process all waiting</i> runs them in one go.</sub></td>
    <td align="center"><img src="docs/images/ipad-03-add-melon.jpg" width="300" alt="Add melon"><br><sub><b>Add a melon</b><br>Enter the ID and today's HST once. The app counts it up by itself.</sub></td>
  </tr>
  <tr>
    <td align="center"><img src="docs/images/ipad-04-melon-detail.jpg" width="300" alt="Melon detail with kept photos"><br><sub><b>Melon detail</b><br>Take or choose a photo. Kept photos can be processed later.</sub></td>
    <td align="center"><img src="docs/images/ipad-05-select-melon.jpg" width="300" alt="Tap the melon to segment it"><br><sub><b>Select the melon</b><br>Tap the melon in the photo to segment it.</sub></td>
    <td align="center"><img src="docs/images/ipad-07-settings.jpg" width="300" alt="Settings"><br><sub><b>Settings</b><br>Google account, capture schedule (weekdays or every N days), reminder time and photo storage.</sub></td>
  </tr>
</table>

### iPad: net analysis

<table>
  <tr>
    <td align="center"><img src="docs/images/ipad-01-analysis.jpg" width="440" alt="Six-panel analysis with binary thickness slider"><br><sub><b>Six-panel analysis</b><br>Per-panel thickness slider for the binary net mask (panel 4).</sub></td>
    <td align="center"><img src="docs/images/ipad-02-gng.jpg" width="440" alt="GNG overlay with edge thickness slider"><br><sub><b>GNG overlay</b><br>Edge thickness slider for the pruned GNG graph (panel 5). The screenshot predates the light/dark split.</sub></td>
  </tr>
</table>

The iPhone screenshots above were taken in the iOS 27 Simulator with the sample photo [`docs/sample/demo_melon.jpg`](docs/sample/demo_melon.jpg). You can use the same photo to try the app yourself (see [Try it without a melon](#try-it-without-a-melon)). The iPad screenshots come from a physical iPad.

## Features

- **Tap-to-segment.** Tap the melon and MobileSAM returns a clean, cropped cutout with a transparent background. If the mask is wrong, tap again.
- **Scale-independent net analysis.** The cutout is normalized to a fixed equivalent diameter, so photos taken at different distances or resolutions produce comparable numbers.
- **Visual debugging.** The result screen shows every processing stage: segmentation, grayscale, Gaussian blur, binary "net" mask, and the pruned GNG graph.
- **Reproducible results.** Sampling uses a seeded random number generator, so the same image always gives the same metrics.
- **Light and dark net, analyzed separately.** Every photo is analyzed twice in one run: once for a net lighter than the skin and once for a net darker than the skin. The two results are shown and uploaded side by side (never merged), so there is no polarity setting to switch.
- **Melon library.** Add the melons you track with an ID and their HST (days after planting); the HST counts up automatically, and the list can be reordered.
- **Capture schedule and reminders.** One schedule for all melons (days of the week or every N days) with a daily reminder time, plus a banner on capture days.
- **Kept photos and processing queue.** Photos are stored inside the app and can be processed later, one by one or all at once. They are deleted after a successful upload.
- **Adjustable overlays.** Per-panel sliders control the thickness of the binary net mask and the GNG edges.
- **Google login at launch.** Sign in once; uploads retry automatically when a token has expired.
- **Optional Google Drive upload.** The original photo, the cutout, the GNG overlay, a metrics JSON file, and a running CSV log are saved to your Drive.

## How it works

```
Photo ──► MobileSAM (tap prompt) ──► Cutout ──► Normalize ──► ROI ──► Blur + threshold ──► GNG ──► Metrics
```

1. **Segmentation.** The photo (longest side capped at 2048 px) is encoded once by the MobileSAM image encoder. Your tap is the prompt for the mask decoder. The mask is applied to the photo and the result is cropped to the melon's bounding box. Tapping again on the same photo reuses the cached image encoding.
2. **Scale normalization.** The cutout is resized so that its equivalent circular diameter is about 700 px (upscaling is capped at 4×).
3. **Region of interest (ROI).** The mask is eroded by 4 % of the diameter, using a two-pass chamfer distance transform, so that the mask boundary stays out of the measurement.
4. **Net detection.** A small masked Gaussian blur (σ = 1 px) removes noise. Each pixel is then compared against a much larger local average (σ = 2 % of the diameter); pixels that differ by more than a fixed offset are marked as net ("data") pixels.
5. **Growing Neural Gas.** Up to 6,000 net pixels are sampled and used to train a DBL-GNG network (at most 1,200 nodes). Triangle edges are then pruned, which leaves a skeleton-like graph of the net.
6. **Metrics.** The graph and the masks are turned into the numbers below.

| Metric | Meaning |
| --- | --- |
| **Branch density** | Graph nodes with three or more connections, per 10,000 px² of ROI. |
| **Length density** | Total length of the pruned graph edges (px), per 1,000 px² of ROI. |
| **Data fraction** | Share of the ROI that was classified as net. |
| **Stroke width** | Estimated average net thickness in px (net area ÷ total graph length). |
| **Equivalent diameter** | The diameter (px) the cutout was normalized to. |
| **Mean colour (CIE Lab)** | Average L\*, a\*, b\* colour over the ROI. |

The app also reports the GNG node count and the number of pruned edges.

> **Comparing results.** Light and dark results are different measurements. Compare light with light and dark with dark; each upload writes one `density_log.csv` row per polarity, with the polarity in the `polarity` column (`light` or `dark`).

## Android

An Android version built with Flutter lives in [`melon_flutter/`](melon_flutter/) (MobileSAM through ONNX Runtime, same analysis, same Drive upload). Ready-to-install builds are in [`releases/`](releases/):

| File | Use for |
| --- | --- |
| `Melon_Segmenter-android-arm64-v8a.apk` | Almost every current Android phone |
| `Melon_Segmenter-android-armeabi-v7a.apk` | Older 32-bit phones |
| `Melon_Segmenter-android-x86_64.apk` | Emulators |
| `Melon_Segmenter.ipa` | iPhone / iPad (unsigned, for sideloading) |

Android uses the same shared-folder upload; see [`melon_flutter/README.md`](melon_flutter/README.md).

## Requirements

| | |
| --- | --- |
| **Xcode** | 27 or later. The project file format (`objectVersion = 90`) was written by Xcode 27. |
| **iOS** | 17.0 or later (iPhone and iPad). An unsigned `.ipa` for sideloading (for example with AltStore) is in [`releases/`](releases/). |
| **Swift** | 5 language mode. |
| **Apple Developer account** | A free account is enough to run on your own device. |
| **Internet access** | Needed once, to download the Swift packages. Google Drive upload needs it at run time too. |

The Swift packages are fetched automatically by Xcode: [SamKit](https://github.com/john-rocky/SamKit) (MobileSAM runtime for Core ML) and [GoogleSignIn-iOS](https://github.com/google/GoogleSignIn-iOS). The MobileSAM Core ML models are already included in this repository (about 23 MB), so there is nothing else to download.

## Installation

### 1. Clone the repository

```bash
git clone https://github.com/arilix/Melon-segmenter.git
cd Melon-segmenter
```

### 2. Open the project

```bash
open Melon_Segmenter.xcodeproj
```

Wait until Xcode finishes resolving the Swift packages (you can follow the progress in the status bar at the top of the window).

### 3. Set up code signing

1. Select the **Melon_Segmenter** project in the Project navigator, then the **Melon_Segmenter** target.
2. Open the **Signing & Capabilities** tab.
3. Choose your **Team**.
4. Change the **Bundle Identifier** from `com.mohamadyani.MelonSegmenter` to something unique to you, for example `com.yourname.MelonSegmenter`. Apple requires bundle identifiers to be unique, so the original one will not work with your team.

> If you also want Google Drive upload, use this same new bundle identifier in step 2 of [Setting up Google Drive upload](#setting-up-google-drive-upload-optional).

### 4. Run the app

1. Choose an iPhone or iPad simulator, or your own device, in the run destination menu.
2. Press **⌘R**.

The first launch of the segmentation step may take a little longer while Core ML prepares the models.

On a physical device, trust your developer certificate if iOS asks for it (**Settings ▸ General ▸ VPN & Device Management**).

### Try it without a melon

The Simulator has no camera, so **Take Photo** is only available on a physical device. In the Simulator, use **Choose from Library** instead. To add the included demo image to the Simulator's Photos library, run this while a simulator is booted:

```bash
xcrun simctl addmedia booted docs/sample/demo_melon.jpg
```

You can also drag any image file onto the Simulator window.

## Usage

1. **(Optional) Enter a Capture Index** on the home screen, for example `001`. It is used in the uploaded file names and in the CSV log, and it is remembered between launches. If the field is empty, a timestamp-based name is used.
2. **Take a photo** or **choose one from your library.** For the best results:
   - fill most of the frame with the melon,
   - use even, diffuse light and avoid glare on the rind,
   - use a plain background that contrasts with the melon,
   - keep the net in sharp focus.
3. **Tap the melon once.** MobileSAM creates the cutout. If the mask is not right, press **Try Again** and tap a different spot, or press **Retake**.
4. Press **Analyze Net.** Check the six panels. Both the **Light net** and **Dark net** sections are shown. If the binary mask (panel 4) of one section highlights the skin instead of the net, that polarity does not describe this melon; use the other section's result.
5. Press **Upload All** to send the results to Google Drive (optional, see below), or **Retake** to start over.

## Running the tests

The unit tests check the net analyzer against synthetic fixtures whose branch and length values are known independently: a grid-patterned disk, a plain disk (no net should be detected), and a reproducibility check (repeated runs must give identical metrics).

In Xcode, press **⌘U**. From the command line:

```bash
xcodebuild test \
  -project Melon_Segmenter.xcodeproj \
  -scheme Melon_Segmenter \
  -destination 'platform=iOS Simulator,name=<your simulator name>'
```

## Google Drive upload

Uploads from every signed-in Google account go into one shared Drive folder through a small
Google Apps Script relay ([`melon_flutter/apps_script/Code.gs`](melon_flutter/apps_script/Code.gs)).
The app only asks for basic Google sign-in (name and email); it never asks for access to the user's own Drive.
The relay checks the Google ID token on each request and records the uploader's email in `density_log.csv`.

To use your own project:

1. In [Google Cloud Console](https://console.cloud.google.com/), create a project and configure the **OAuth consent screen**
   (publish it to *In production* so any account can sign in).
2. Create an **OAuth client ID** of type **iOS** with your bundle identifier, and one of type **Web application**.
3. In [`Melon_Segmenter/Info.plist`](Melon_Segmenter/Info.plist), set:
   - `GIDClientID` → the iOS client ID
   - the entry under `CFBundleURLTypes` → `com.googleusercontent.apps.<ios-client-id>` (the reversed client ID)
   - `GIDServerClientID` → the Web client ID (the ID token is issued for it)
4. Deploy `Code.gs` as an Apps Script **Web app** (execute as *Me*, access *Anyone*) with `FOLDER_ID` and `CLIENT_ID`
   (the Web client ID) set, then put its `/exec` URL in `GoogleDriveUploader.uploadEndpoint`.

Uploads are organized like this:

```
Shared folder/
├── density_log.csv                one row appended per upload (last column: uploader_email)
└── 26_10_2026/                    dd_MM_yyyy
    ├── melon-001-original.png
    ├── melon-001-segmented.png
    ├── melon-001-gng.png
    └── melon-001-metrics.json
```

See [`PRIVACY.md`](PRIVACY.md) for what is collected.

## Project structure

```
Melon_Segmenter/
├── Melon_Segmenter.xcodeproj
├── Melon_Segmenter/                    App source
│   ├── MyApp.swift                     App entry point, Google Sign-In URL handling
│   ├── ContentView.swift               Main flow: home → segment → analyze → upload
│   ├── SegmentationView.swift          Tap-to-segment screen
│   ├── GNGResultView.swift             Six-panel analysis screen
│   ├── CameraCaptureView.swift         Camera wrapper (UIImagePickerController)
│   ├── MelonSegmenter.swift            MobileSAM session (SamKit) as an actor
│   ├── NetDensityAnalyzer.swift        Normalization, ROI, threshold, metrics
│   ├── GrowingNeuralGas.swift          DBL-GNG implementation
│   ├── KDTree.swift                    Nearest-neighbour search used by the GNG
│   ├── SeededRandomNumberGenerator.swift  Reproducible sampling
│   ├── GoogleDriveUploader.swift       Sign-in and Drive v3 REST upload
│   ├── MelonTheme.swift                Colours and button styles
│   ├── mobile_sam_encoder.mlpackage    MobileSAM image encoder (Core ML)
│   ├── mobile_sam_decoder.mlpackage    MobileSAM mask decoder (Core ML)
│   └── mobile_sam_prompt_encoder_weights.json
├── MelonSegmenterTests/                Unit tests for the net analyzer
├── docs/
│   ├── images/                         README screenshots
│   └── sample/demo_melon.jpg           Sample melon photo
└── LICENSE
```

## Troubleshooting

| Problem | What to try |
| --- | --- |
| **"Signing for Melon_Segmenter requires a development team"** or a bundle-identifier error | Select your team and use a unique bundle identifier (see [step 3](#3-set-up-code-signing)). |
| Xcode cannot resolve packages | Check your internet connection, then choose **File ▸ Packages ▸ Reset Package Caches** and **Resolve Package Versions**. |
| You want to use **Take Photo** in the Simulator | The Simulator has no camera, so use **Choose from Library** instead (see [Try it without a melon](#try-it-without-a-melon)). |
| *"Segmentation failed"* | Make sure the two `.mlpackage` folders in `Melon_Segmenter/` are present and part of the app target. Tap directly on the melon, not on the background. |
| *"Not enough net texture was detected to analyze."* | Check which polarity section shows a result, retake the photo with the melon larger in the frame and in sharper focus, or check that the cutout covers the melon. |
| *"Google didn't grant Drive access for this account."* | Enable the Drive API and add your account as a test user on the OAuth consent screen (see [Google Drive setup](#setting-up-google-drive-upload-optional)). |
| Google Sign-In cannot return to the app | The URL scheme in `Info.plist` must be the reversed client ID that matches `GIDClientID`. |

## Known limitations

- The metrics have **not** been validated against ground-truth ripeness labels, and they depend on lighting, focus, and which polarity (light or dark net) matches the melon.
- The analysis works on a single flat 2-D cutout and normalizes it by its equivalent circular diameter. Net near the edge of the melon is foreshortened in the photo, which the metrics do not correct for.
- The numbers in the screenshots come from a single sample photo and are only an illustration.

## Acknowledgements

- [MobileSAM](https://github.com/ChaoningZhang/MobileSAM) — C. Zhang et al., *Faster Segment Anything: Towards Lightweight SAM for Mobile Applications* (Apache-2.0).
- [SamKit](https://github.com/john-rocky/SamKit) — Core ML runtime for SAM models on Apple platforms (Apache-2.0).
- [DBL-GNG](https://github.com/CornerSiow/DBL-GNG) — the reference implementation that the Swift GNG is ported from.
- [GoogleSignIn-iOS](https://github.com/google/GoogleSignIn-iOS) — Google sign-in (Apache-2.0).

## Copyright registration

Registered with the Directorate General of Intellectual Property, Ministry of Law of the Republic of Indonesia, as a computer program (*Surat Pencatatan Ciptaan*):

| | |
|---|---|
| Title | Melon Segmenter (analisis Kerapatan Net Dan Warna Kulit Pada Melon Sagami) |
| Registration number | 001615861 (application EC002026229287) |
| Authors | Mohamad Yani, Arni Muarifah Amri et al. |
| Copyright holder | Universitas Telkom |
| First published | 12 November 2026, Surabaya |

## License

Released under the [MIT License](LICENSE). The bundled and downloaded third-party components keep their own licenses (see [Acknowledgements](#acknowledgements)).
