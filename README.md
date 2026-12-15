# Unplugged

<img src="assets/branding/iebattery-logo.png" alt="Unplugged logo" width="160">

Battery statistics since unplugging, inside Settings → Battery.

## Features

- A **Since Unplugged** tab alongside the standard battery views.
- Native battery and activity charts, with Screen On and Screen Off time.
- Separate app and system-process lists, app icons and process diagnostics.
- Cycle history, comparisons and readable diagnostic exports.
- System-language selection, with English fallback and light/dark appearance.

Requires a rootless jailbreak.

| iOS | Status |
| --- | --- |
| 17.1.1 (21B91) | **Verified** on iPhone 15 Pro |
| 15.x and 16.x | **Experimental**: Apple's firmware matches every hooked method, but no device test yet. [Report results](https://github.com/twomee/ios-extend-battery/issues/new) |
| Other versions | Not supported; the tweak stays inactive |

On any version, each private method is checked before it is hooked; if Apple changed one, that feature stays off instead of crashing Settings.
System accounting can update with a delay; unavailable measurements are shown explicitly.

## Install

**Sileo or Zebra (recommended, gets updates):** add the source `https://twomee.github.io/ios-extend-battery/`, or open [this link](https://twomee.github.io/ios-extend-battery/) on your iPhone and tap **Add to Sileo**. Then search for **Unplugged**.

**Manual:** [download the `.deb`](https://github.com/twomee/ios-extend-battery/releases/latest) and open it in Filza or Sileo.

If you installed the old *IEB Since Unplugged Preview* package from a file, remove it first, then install Unplugged.

**iOS 15 and 16 (experimental):** these builds are published as GitHub **pre-releases** and are not in the Sileo source. Download the `.deb` from the newest [pre-release](https://github.com/twomee/ios-extend-battery/releases) and open it in Sileo or Filza.

## Build

Requires macOS, Xcode and [Theos](https://theos.dev/).

```sh
THEOS="$HOME/theos" make -C producerprobe package FINALPACKAGE=1
```

The installable `.deb` is generated in `producerprobe/packages/`. Install it with your package manager and reload the collector through your jailbreak's userspace restart. Reopen Settings afterward.

## Contributing

See [CONTRIBUTING.md](CONTRIBUTING.md) for setup and local checks.
See the [maintainer guide](MAINTAINERS.md) for the source map, release process and open work.
Help improve or add a language: [translation guide](TRANSLATING.md).

## License

[MIT](LICENSE). See [third-party notices](THIRD_PARTY_NOTICES.md).
