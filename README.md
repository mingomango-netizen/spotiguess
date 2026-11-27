# Spotiguess

A song guessing game. It plays music from your Spotify, your own music files, or a
Nextcloud Music / Navidrome (Subsonic) server, and you guess the song, artist, album
and (optionally) the year.

## Download

Get everything from the **[Releases](../../releases/latest)** page:

| File | What it is |
|------|-----------|
| `Spotiguess-Android.apk` | Android app. Open it on your phone and allow installing. |
| `Spotiguess-Setup.exe` | Windows installer (no admin rights needed). |
| `Spotiguess-Windows-portable.zip` | Windows, no install: unzip anywhere and run `spotiguess.exe`. |
| `Spotiguess-unsigned.ipa` | iPhone app, to install with Sideloadly or AltStore. |

All apps are built by GitHub Actions (`.github/workflows/build.yml`). Pushing a
tag like `v1.8.0` publishes a new release. The Android build needs two repository
secrets with the signing key: `ANDROID_KEYSTORE_BASE64` and `ANDROID_KEY_PASSWORD`.

The iPhone build is unsigned. Install it with Sideloadly or AltStore and your Apple ID
(free accounts need to re-sign every 7 days).
