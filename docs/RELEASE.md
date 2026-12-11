# Releasing

Version and build number live in `project.yml` (`MARKETING_VERSION`,
`CURRENT_PROJECT_VERSION`).

1. Update `CHANGELOG.md` and write `docs/release-notes/<version>.md`.
2. `swift test` and `python3 scripts/l10n.py --check`.
3. **Mac:** `scripts/build-mac.sh` archives, signs with Developer ID, notarizes
   and staples, and writes `dist/RemoteDisplay-<version>.dmg` and its `.sha256`.
   It needs `dmgbuild` (`pipx install dmgbuild`) and the `pilothouse-notary`
   notarytool profile.
4. `scripts/prepare-release.sh <version>` updates `Casks/remote-display.rb` and
   creates a **draft** GitHub release with the DMG. Review it, publish it, then
   commit and push the cask.
5. **iPhone and iPad:** `BUILD_NUMBER=<n> scripts/build-ios.sh` uploads to App
   Store Connect. The build shows up in TestFlight after processing. Nothing is
   submitted for App Review.

The Mac app's updater reads the latest GitHub release and installs
`RemoteDisplay-<version>.dmg` after checking its checksum, its signature (same
team) and Gatekeeper.
