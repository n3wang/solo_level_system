# Secrets (local only)

Keep real Google OAuth JSON here. This folder is gitignored except examples.

1. Copy `google_oauth.example.json` → `google_oauth.json`
2. Fill in client ids/secrets from Google Cloud Console
3. Keep `AppEnvironment.googleServerClientId` as the **Web** client id

If a secret was ever committed, rotate the OAuth **client secret** in Google Cloud.

## Google Maps (web)

The web build loads the Maps JavaScript API with the key in `maps.json`
(copy `maps.example.json`). Run with
`flutter run -d chrome --dart-define-from-file=secrets/maps.json`; the VS Code
launch config already passes it. Phones read the key from
`android/local.properties` and `ios/Flutter/Secrets.xcconfig` instead.
