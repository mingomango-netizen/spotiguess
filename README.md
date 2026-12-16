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

## Release checks

Every release is checked before and after it's published, so an installed app
never keeps offering the version it already is:

- Each build (Android, Windows, iPhone) must report exactly the release version.
- After publishing, `update-check.yml` installs the new APK over the previous
  one on an Android emulator, opens it against the real GitHub releases and
  fails if it still shows an update banner. If it fails, the release is turned
  into a pre-release so no one is offered it.
- The app only offers a release that has a download for its own device.
