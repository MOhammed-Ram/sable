# Sable Project Guidelines

## Development, Testing & Release Workflow
- **Test locally before bumping versions or releasing:**
  - When implementing changes after a release, test and build/install locally first and wait for the user to test and explicitly approve before bumping `VERSION` or publishing a GitHub Release.
  - Do **not** bump `VERSION` or publish a new GitHub Release until the user approves the local build.
- **Once approved for release — bump both version and build number:**
  - Increment `VERSION` (SemVer: patch `x.y.Z` for bug fixes/polish, minor `x.Y.0` for new features, major `X.0.0` for breaking changes).
  - Keep fallback version strings in `Sources/Sable/Engine/UpdateChecker.swift`, `Sources/Sable/Views/AboutView.swift`, `README.md`, and `docs/index.html` in sync with `VERSION`.
  - `CFBundleVersion` (build number) auto-increments on every commit via `git rev-list --count HEAD` in `scripts/build-app.sh`.
  - Commit before running `scripts/build-app.sh release` so the built `Sable.app` reflects the incremented build number.

## Build & Test
- Run `swift test --disable-sandbox` and `swift build --disable-sandbox` when running inside sandboxed environments.
- Sign release builds with `scripts/build-app.sh release` (and install to `/Applications/Sable.app` when updating the local app).
- Never modify macOS default file-type associations unless explicitly requested by the user.
