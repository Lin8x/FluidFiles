# Releasing

**Once:** run `bash scripts/release-setup.sh`. It makes the release signing key (backed up
to `~/Lin8x-signing-backup/fluidtransfer/`), commits its public half as
`docs/release-signing-key.asc`, and stores the key and its passphrase as the repository's
`RELEASE_SIGNING_KEY` and `RELEASE_SIGNING_PASSPHRASE` Actions secrets. The passphrase is
read from `~/.config/lin8x/signing-passphrase` (or `LIN8X_SIGNING_PASSPHRASE`) and only
handed to gpg and gh on stdin or a file descriptor.

Then run `bash scripts/android-setup.sh`. It makes the Android signing key
(`~/Lin8x-signing-backup/fluidtransfer/android.keystore`, locked with the same passphrase)
and stores it as the `ANDROID_KEYSTORE` and `ANDROID_KEYSTORE_PASSWORD` secrets. Keep that
file safe: phones only install an update signed with the same key as the app they have.

**Each release:**

1. Update `VERSION`, `version` in `pubspec.yaml` (`0.2.0+2`), and add the version's section
   to `CHANGELOG.md` (its text becomes the release notes). Commit and push.
2. Tag and push: `git tag -s v0.2.0 -m "FluidFiles 0.2.0" && git push origin v0.2.0`.

The **Release** workflow builds Linux (`.deb`, AppImage, `.tar.gz`), Windows (installer and
`.zip`), macOS (`.dmg`, universal, ad-hoc signed) and Android (`.apk`), writes and signs
`SHA256SUMS`, and publishes the release. Without the signing secrets it stops at a draft.
Installed copies update themselves from the latest release, so publishing one offers it to everyone.
To redo a release, run the workflow by hand with its tag. Run by hand with no tag, it only
builds everything (Android with a throwaway key) and attaches the files to the run.

## Google Drive, OneDrive and Dropbox

Each needs the app registered with it. The IDs aren't secret; pass them to every `flutter build` with
`--dart-define`: `FF_GOOGLE_CLIENT_ID` (and `FF_GOOGLE_CLIENT_SECRET`, which Google gives desktop apps
too), `FF_MS_CLIENT_ID`, `FF_DROPBOX_APP_KEY`. Redirects to allow: `http://127.0.0.1` (Google),
`http://localhost` (Microsoft), `http://localhost:53682/` (Dropbox), and
`io.github.lin8x.fluidtransfer:/oauth2redirect` for Android. Without its ID a service shows as
Coming soon. None of the three has been tried with a real account yet.

The macOS app isn't notarized: that needs an Apple Developer ID. Once there is one, add
`codesign` with it and `xcrun notarytool` to the macos job.
