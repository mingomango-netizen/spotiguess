# Spotiguess

A song guessing game. It plays music from your Spotify, your own music files, or a
Nextcloud Music / Navidrome (Subsonic) server, and you guess the song, artist, album
and (optionally) the year.

- Android: built locally (`flutter build apk --release`).
- Windows and iPhone: built by GitHub Actions (see `.github/workflows/build.yml`);
  download them from the run's **Artifacts**.

The iPhone build is unsigned. Install it with Sideloadly or AltStore and your Apple ID
(free accounts need to re-sign every 7 days).
