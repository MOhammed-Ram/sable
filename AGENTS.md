# Sable Project Guidelines

## Versioning & Releases
- **Always bump both version and build number on every change after a release.**
  - Increment `VERSION` (SemVer: patch `x.y.Z` for bug fixes/polish, minor `x.Y.0` for new features, major `X.0.0` for breaking changes) whenever making changes after a published release.
  - Keep fallback version strings in `Sources/Sable/Engine/UpdateChecker.swift` and `Sources/Sable/Views/AboutView.swift` in sync with `VERSION`.
  - `CFBundleVersion` (build number) auto-increments on every commit via `git rev-list --count HEAD` in `scripts/build-app.sh`.
  - Always commit before running `scripts/build-app.sh release` so the built `Sable.app` reflects the incremented build number.

## Build & Test
- Run `swift test --disable-sandbox` and `swift build --disable-sandbox` when running inside sandboxed environments.
- Sign release builds with `scripts/build-app.sh release` (and install to `/Applications/Sable.app` when updating the local app).
- Never modify macOS default file-type associations unless explicitly requested by the user.
