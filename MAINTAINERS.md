# Maintainer guide

Start from the public repository's `main` and read [CONTRIBUTING.md](CONTRIBUTING.md) for setup and validation. iOSExtendBattery adds a **Since Unplugged** view to Settings → Battery. The current release is [v0.2.25](https://github.com/twomee/ios-extend-battery/releases/tag/v0.2.25).

If your checkout predates the documentation history rewrite, use a fresh clone for new contributions. Reapply any local changes on a new branch from the current `main`.

## Build and release

- Build the shipping rootless package from [producerprobe](producerprobe/Makefile) using `THEOS="$HOME/theos" make -C producerprobe package FINALPACKAGE=1`. The [top-level Makefile](Makefile) builds the historical prototype.
- The release package is `com.twomee.unplugged` (display name **Unplugged**). Up to 0.2.24 it had a different package ID; there is no automatic migration, so users remove the old package before installing (see README). It ships as architecture `iphoneos-arm64`. Set the package version in [producerprobe/control](producerprobe/control) and keep the version in [IEBDiagnosticReport.m](Sources/Diagnostics/IEBDiagnosticReport.m) in sync.
- Attach the built `.deb` to a GitHub Release tagged at the source revision and verify the asset checksum before sharing the download. Builds verify archive ownership, license files, and localization resources. The public download currently uses GitHub Releases. An APT source for Sileo or Zebra is a separate distribution task.

## Source map

| Area | Start here |
| --- | --- |
| Settings integration and native charts | [Settings.x](producerprobe/Settings.x), [Presentation](Sources/Presentation), and [Native chart tests](tests/NativeChartDataTests.m) |
| PowerLog collection and startup | [Tweak.x](producerprobe/Tweak.x), [Native capture](producerprobe/IEBNativeCapture.m), and [Compatibility](Sources/Compatibility) |
| Charge cycle boundaries and recovery | [Session](Sources/Session) and [Session store tests](tests/SessionStoreTests.m) |
| Battery usage, chart data, and uncertainty | [Statistics](Sources/Statistics) and [Data quality tests](tests/DataQualityTests.m) |
| System process sampling and diagnostic export | [Root reader](rootreader), [Diagnostics](Sources/Diagnostics), and [Process attribution tests](tests/ProcessAttributionTests.m) |
| System language and English fallback | [Localization](Sources/Localization) and [Translation guide](TRANSLATING.md) |

## Support and validation

- The shipping [version gate](Sources/Compatibility/IEBPlatformSupport.h) has two tiers. **Verified**: iOS 17.1.1 (21B91), device-tested on an iPhone 15 Pro with a rootless jailbreak. **Experimental**: release builds of iOS 15 and 16; static firmware metadata for 15.5 (19F77) and 16.4 (20E247) matches every hooked method and ivar, but no device acceptance has been done. Every hook still verifies its class, selector and type encoding at runtime. Promote a version to verified only after the device checklist below. Other iOS 17 releases, 18+, and RootHide need device acceptance.
- For logic changes, run `sh tools/test.sh`. For language, layout, and light/dark mode, use `sh tools/preview-localizations.sh` with an installed iOS Simulator runtime. Preview data comes from fixtures.
- For wider OS support, follow the standalone metadata checks in [Compatibility diagnostics](CONTRIBUTING.md#compatibility-diagnostics). Before widening the gate, verify private API behavior on-device, package install and removal, collector startup, unplug detection, tab switching and chart interaction, and whether native accounting reports usable data over a real charge cycle.
- Battery accounting can arrive after a delay. Preserve the distinction between unavailable readings and a measured zero. Process CPU time is measured separately from battery energy. Keep diagnostic reports and device details out of Git.

## Open work

1. Triage the [RootHide installation report](https://github.com/twomee/ios-extend-battery/issues/23). Obtain the exact installation error and environment before changing package requirements or installation scripts.
2. Validate the [clang-format update](https://github.com/twomee/ios-extend-battery/pull/22). The required checks must pass before merging.
3. Validate additional iOS versions when jailbroken test devices are available. Keep version claims tied to the evidence for each build.
4. If package-manager distribution is needed, choose an APT host, then verify source refresh, dependency resolution, installation, and updates in Sileo and Zebra. Keep a GitHub Release for direct downloads.

## APT repository (Sileo source)
- [`.github/workflows/pages.yml`](.github/workflows/pages.yml) publishes `https://twomee.github.io/ios-extend-battery/` whenever a release is published, edited or deleted, and on manual dispatch.
- It includes only the `com.twomee.unplugged` `.deb` assets of **stable** releases. Pre-releases are excluded so beta builds never become automatic upgrades.
- [`tools/build_apt_repo.py`](tools/build_apt_repo.py) builds `Packages`, `Release` and `debs/`, and fails instead of publishing a foreign, malformed or duplicate package.
