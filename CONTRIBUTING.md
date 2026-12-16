# Contributing

Use a short-lived branch and a pull request against `main`. Include the OBS version, OS, architecture and capture method. Use synthetic test windows. Follow the [code of conduct](CODE_OF_CONDUCT.md) and use the [security guide](SECURITY.md) for private reports. Contributions are accepted under GPL-2.0-or-later.

## Build and test

Install Xcode, CMake 3.25+, Ninja, Git and OBS Studio 33.0.3 on Apple Silicon. The project uses the [OBS plugin template](https://github.com/obsproject/obs-plugintemplate) conventions of CMake presets, pull request checks and tagged releases. It links against the installed OBS framework and fetches the pinned OBS and SIMDe header revisions in `scripts/dependencies.sh`.

```sh
cmake --preset macos-arm64
cmake --build --preset macos-arm64
ctest --preset macos-arm64
scripts/package.sh
```

Set `-DOBS_APP=/path/to/OBS.app` on the configure command for a custom installation. The installable bundle is in `build/cmake-arm64/`. The Makefile provides an alternative Xcode command-line build and additional live test targets. Run graphical tests while logged in. See [the OBS test instructions](Tests/OBS/README.md) before running anything that changes Spaces. Use **only** test profiles when recording.

For the Python prototype run `python3 Tests/test_prototypes.py`. On a disposable Windows or X11 desktop, `python Tests/native_geometry.py` creates a small test window and checks its geometry. The release workflow runs these checks. A geometry test cannot validate actual workspace capture. [The platform test plan](docs/platforms.md) describes the remaining manual checks.

Use `clang-format` with the repository configuration for Objective-C. Run `shellcheck scripts/*.sh Tests/OBS/*.sh` and `actionlint` when changing packaging or workflows. Never commit real OBS settings, personal captures, local signing files or machine-specific paths.

## Publish a prerelease

1. Update the semantic version in `CMakeLists.txt` and `Sources/Info.plist`, increment the bundle build number, and write `docs/releases/vX.Y.Z.md` and a changelog entry.
2. Merge the reviewed change to main. Wait for the build to pass. Download and exercise the packaged plugin in an isolated profile before tagging. A manual workflow run builds and tests without publishing.
3. Push a matching `vX.Y.Z` tag on the tested commit. The tag workflow builds both ZIPs, checks the plugin signature, runs the tests, verifies checksums and publishes a GitHub **prerelease**. Only the publish job has repository write access. Do not move a published tag. Use a new patch version for fixes.
4. Check both downloads and compare them to `SHA256SUMS.txt`. Ad hoc signing is for the preview build. Developer ID signing, notarization and a clean-machine installation test remain prerequisites for a broadly distributed stable Mac release.
