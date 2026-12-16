# Melon Segmenter (Flutter / Android)

Android port of the iOS app in the parent repository. It cuts a melon out of a photo with one tap
(MobileSAM, ONNX Runtime, fully on-device) and measures the rind netting with a Dart port of
DBL-GNG. Results can be uploaded to your own Google Drive.

Same features as the iOS version: melon library with HST, capture schedule and reminders, kept
photos and a processing queue, six-panel analysis with thickness sliders, light and dark net analyzed separately, and
Drive upload with `density_log.csv`.

## Build

```bash
flutter pub get
flutter build apk --release --split-per-abi   # arm64-v8a is the one for modern phones
```

Install `build/app/outputs/flutter-apk/app-arm64-v8a-release.apk` on the phone (allow installs
from unknown sources). Requires Android 8.0 (API 26) or later.

## Google Drive upload

Uploads go to one shared Drive folder through a small Google Apps Script relay
([`apps_script/Code.gs`](apps_script/Code.gs)), so every signed-in Google account
lands in the same place. The app only asks for basic Google sign-in (name and email);
it never asks for access to the user's own Drive.

1. Create an **OAuth client ID of type Android** (package `com.arilix.melon_segmenter` and the SHA-1 of the
   signing key) and one of type **Web application** in the same Google Cloud project, and publish the
   OAuth consent screen to *In production* so any account can sign in.
2. Create an Apps Script project from `apps_script/Code.gs`, set `FOLDER_ID` and `CLIENT_ID` (the Web
   client ID), and deploy it as a **Web app**: execute as *Me*, access *Anyone*. The script checks the
   Google ID token on every request and records the uploader's email in `density_log.csv`.
3. Pass the endpoints at build time (the defaults in `lib/config.dart` point at this project):

```bash
flutter build apk --release --split-per-abi \
  --dart-define=GOOGLE_SERVER_CLIENT_ID=<web-client-id>.apps.googleusercontent.com \
  --dart-define=UPLOAD_ENDPOINT=https://script.google.com/macros/s/<id>/exec
```

Without sign-in the app still segments and analyzes; use "Continue without signing in".
Privacy policy: [`PRIVACY.md`](../PRIVACY.md).

## Models

`assets/models/mobilesam.encoder.onnx` and `mobilesam.decoder.onnx` come from the
[PulpCut/mobilesam-onnx](https://huggingface.co/PulpCut/mobilesam-onnx) export of
[MobileSAM](https://github.com/ChaoningZhang/MobileSAM) (Apache-2.0). The encoder takes the photo
resized to a 1024 px long side and pads it itself.

## Notes

- Photos are decoded in Dart (`image` package), so a 12 MP photo takes a few seconds to prepare.
  Segmentation after that is quick, and a second tap on the same photo reuses the encoding.
- Metrics follow the iOS algorithm. Because image resizing and the random shuffle differ slightly
  between platforms, numbers can differ a little from the iPad for the same photo.

## Tests

```bash
flutter test
```

## CI and releases

`.github/workflows/ci.yml` runs on every pull request and on `main`: analyze, test and
build the Android APKs, and build an unsigned iOS `.ipa`. The results are attached to
the workflow run as artifacts.

`.github/workflows/release.yml` runs when a tag `v*` is pushed and publishes signed APKs
as a GitHub Release. It needs a release keystore, created once and backed up outside
the repository:

```sh
keytool -genkeypair -v -keystore melon-release.jks -alias melon \
  -keyalg RSA -keysize 2048 -validity 10000
base64 -w0 melon-release.jks | gh secret set ANDROID_KEYSTORE_BASE64
gh secret set ANDROID_KEYSTORE_PASSWORD
gh secret set ANDROID_KEY_ALIAS      # melon
gh secret set ANDROID_KEY_PASSWORD
keytool -list -v -keystore melon-release.jks -alias melon | grep SHA1
```

Register that SHA-1 for package `com.arilix.melon_segmenter` as an Android OAuth client
in Google Cloud, or Google sign-in fails. Switching from the debug key means existing
installs must be uninstalled once.

```sh
git tag v1.1.0 && git push origin v1.1.0
```
