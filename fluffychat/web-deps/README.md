# Web build files

Files that `scripts/prepare-web.sh` needs, kept here so that builds don't depend on downloads from GitHub.

| File | Source |
|---|---|
| `vodozemac-web-0.10.0.zip` | https://github.com/famedly/dart-vodozemac/releases/tag/v0.10.0 |
| `native_imaging-2.0.0.zip` | https://github.com/famedly/dart_native_imaging/releases/tag/v2.0.0 |
| `livekit-client-sdk-flutter.tar.gz` | https://github.com/livekit/client-sdk-flutter, commit `b777585c94968e94127debf35910daa2e421c98f` (only what the build needs) |

After an update of `vodozemac` or `native_imaging`, the script looks for a file with the new version number and downloads it if it isn't here. Add the new file to make builds work without GitHub again.
