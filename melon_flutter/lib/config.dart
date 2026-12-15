/// Google Sign-In on Android needs an OAuth *Web application* client ID as the
/// server client ID, plus an *Android* OAuth client for this app's package name
/// and signing SHA-1 in the same Google Cloud project. See README.
///
/// The default below is this project's Web client. Override it at build time:
///   flutter build apk --dart-define=GOOGLE_SERVER_CLIENT_ID=xxxx.apps.googleusercontent.com
const googleServerClientId = String.fromEnvironment(
  'GOOGLE_SERVER_CLIENT_ID',
  defaultValue: '742595593039-vb78tud004lfu27sc1vl9urghs86ujat.apps.googleusercontent.com',
);

/// Apps Script web app that writes uploads into the shared Drive folder
/// (see apps_script/Code.gs). Override at build time with
///   --dart-define=UPLOAD_ENDPOINT=https://script.google.com/macros/s/.../exec
const uploadEndpoint = String.fromEnvironment(
  'UPLOAD_ENDPOINT',
  defaultValue: 'https://script.google.com/macros/s/AKfycbz5ZE9W7jSnUAA-6gg5NzSLm3V-vf300kY5Oj-nijOZFHYU8r545xe2nz0BZB_16Z5x/exec',
);
