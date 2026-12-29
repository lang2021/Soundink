# Soundink local deployment

Use [Soundink.command](../Soundink.command) on this Mac or run Make from the primary checkout.

| Command | Result |
| --- | --- |
| make status | Show the deployment switch, installed version, rollback point and package for the current commit. |
| make package | Build or verify the local ZIP and manifest without quitting the app. |
| make deploy | Verify the release, request a normal quit if needed, replace the app and reopen it if previously running. |
| make rollback | Swap the installed program with the previous version. Repeat to switch back. |
| make cd-on | Enable local hooks and automatic deployment. |
| make cd-off | Disable automatic deployment while retaining pre-merge checks. |

## Automatic deployment

With deployment enabled, a normal local merge into main with desktop changes triggers packaging. Documentation-only changes skip deployment. Retired root web paths are checked by the desktop gate, which rejects reintroduced source files. A running app defers installation until manual deployment. A cancelled quit, ongoing recording or a 15-second quit timeout stops installation. Never force quit. For manual commits or a missed hook, use make deploy. A failed deployment leaves the Git commit intact. Fix the error, retry and check make status.

## Releases

1. Set version and increase macBuild in Sidebar/package.json. Synchronize package-lock.json and commit before packaging. Use script/build_and_run.sh for previews.
2. Reuse checks only for a matching parent and tree. Verify UI asset hashes. Otherwise check the diff from the prior reachable tag, or run all checks without a baseline.
3. Publish from primary main only. Build Swift Release, sign and run --help. Keep one dist/releases/current/Soundink.zip with a manifest recording version, architecture, commit and SHA-256. Verify and reuse a matching release. Validate the new archive before atomic replacement. Remove legacy archives with matching manifests and hashes. Move a corrupt release directory outside the publication directory before rebuilding.
4. Verify the archive, identifier, revision, signature, resources and CLI. Atomically switch the application at ~/Applications/Soundink.app on the same filesystem. Restore it on failed verification. Keep rollback data as a regular file at ~/Library/Application Support/SoundCanvas-CD/previous.dat. Rollback only changes the application. Preserve notes, audio, preferences and models.
5. On first installation create ~/.local/bin/soundcanvas only if vacant. Preserve disabled CLI settings. The --install option of script/build_and_run.sh uses the same checks and opens the app by default.
6. Migrate the old SoundCanvas application and its CLI link on the first upgrade. Preserve the bundle identifier and default notes directory. Use a distinct preview identifier and clean up on exit. Verify the single ZIP, registered app, signature and CLI.

## Requirements

Use the [development dependencies](../README.md#build-and-run) and local model with macOS ditto, codesign, iconutil and plutil. Building may need network access. The app uses ad hoc signing and local Homebrew whisper.cpp and ggml libraries. Exclude models, notes, recordings and Apple developer credentials from the archive. Deployment is local to this Mac.

## Allocator launch configuration

The package declares MallocLargeCache=0 in Info.plist LSEnvironment. Launch Services supplies it before allocator initialization on Finder and open launches. The quality gate exports the same value before starting its test processes. Verify the packaged declaration through Tests/cd_test.py and post-recording release through FinishTests.testReleasedModelReturnsLargeAllocations. The measured rationale and the direct-executable testing environment are described in [the model lifecycle record](Model-Lifecycle.en.md).
