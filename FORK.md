# Bramble (Windshift fork)

This is a **personal-use fork** of [bramble-sh/bramble](https://github.com/bramble-sh/bramble),
maintained by [Windshift](https://github.com/Windshiftapp) for internal use. It is **not**
affiliated with, endorsed by, or supported by the upstream project or its maintainers. Report
bugs in this fork here, not upstream.

## Why this fork exists

Upstream's iOS app is the one target whose binary cannot be verified: the App Store re-encrypts
every binary, so there is no reproducible build and no update-transparency log for it
(`docs/reproducible-builds.md`, `docs/update-transparency.md`). Using it means trusting whatever
the App Store serves, including on auto-update, with the app holding the vault key.

This fork removes that: we build the iOS app from a pinned commit under our own Apple Developer
team and distribute it to our own TestFlight. We control what is built and when a new build
appears.

Nothing else is changed. The crypto core, vault format, sync, autofill, desktop, extension and
services are upstream.

## Identifiers

| | Upstream | This fork |
|---|---|---|
| Apple Developer team | `BHGR3PP64J` (Webvana Inc.) | `3QGSY282S5` (Windshift) |
| App bundle id | `app.bramble.mobile` | `site.realigned.windshift.bramble` |
| AutoFill extension | `app.bramble.mobile.AutoFillProbe` | `site.realigned.windshift.bramble.AutoFillProbe` |
| App Group | `group.app.bramble.mobile` | `group.site.realigned.windshift.bramble` |
| Keychain access group | `BHGR3PP64J.app.bramble.mobile.shared` | `3QGSY282S5.site.realigned.windshift.bramble.shared` |
| Associated domain | `webcredentials:bramble.sh` | removed (see below) |

## What changed

- `clients/mobile/ios/App/App.xcodeproj/project.pbxproj` — development team and bundle ids.
- `clients/mobile/ios/App/App/BrambleConstants.swift` — App Group and keychain access group.
- `clients/mobile/ios/App/App/App.entitlements`,
  `clients/mobile/ios/App/AutoFillProbe/AutoFillProbe.entitlements` — App Group, keychain group,
  and the associated-domain removal.
- `clients/mobile/ios/App/App/Info.plist` — the otpauth `CFBundleURLName` label.
- `fastlane/Appfile`, `fastlane/Fastfile` — bundle ids and team.
- `clients/mobile/ios/Makefile`, `clients/mobile/ios/Config/TestFlightExportOptions.plist`,
  `clients/mobile/ios/scripts/upload-testflight.sh`,
  `clients/mobile/ios/scripts/next-build-number.py`, `clients/mobile/ios/.env.example` — the
  Windshift TestFlight path (see below).
- `clients/mobile/docs/development.md` — the keychain group references.

The `README.md` fork notice and this file are the only other additions.

## Security-key unlock on iOS is off

Upstream declares `webcredentials:bramble.sh` so a security key (WebAuthn PRF) can unlock the
vault. We do not control `bramble.sh`, so the OS would never associate the domain and the
entitlement would do nothing. It is removed: unlock on iOS is by master password or biometrics.

To restore it, run your own domain with an `apple-app-site-association` file, add
`webcredentials:<domain>` to `App.entitlements`, and change `UNLOCK_RP_ID` in
`packages/core/src/vault/reserved-rp.ts` to match.

## Build and ship to TestFlight

Prerequisites, matched to the versions CI pins:

- **Xcode 26.4 or newer.** 26.3 does not compile the app: it calls
  `ASAuthorizationSecurityKeyPublicKeyCredentialRegistrationRequest.prf`, which only exists in the
  26.4 SDK. Install with `xcodes install 26.4` (or the App Store). The build scripts fall back to
  `/Applications/Xcode.app` via `DEVELOPER_DIR`, so `xcode-select` pointing at the Command Line
  Tools is fine.
- **Node 24 and pnpm 10.33** — pinned in `mise.toml`; `mise install` in the repo provides both.
- **Rust 1.95.0 via rustup**, with the iOS and wasm targets:
  ```sh
  rustup toolchain install 1.95.0 --component rustfmt clippy
  rustup target add --toolchain 1.95.0 aarch64-apple-ios aarch64-apple-ios-sim x86_64-apple-ios wasm32-unknown-unknown
  ```
- **wasm-pack 0.13.1.** On Apple silicon the prebuilt binary is x86_64 only (runs under Rosetta):
  ```sh
  curl -sSfL https://github.com/rustwasm/wasm-pack/releases/download/v0.13.1/wasm-pack-v0.13.1-x86_64-apple-darwin.tar.gz | tar xz
  install -m 0755 wasm-pack-v0.13.1-x86_64-apple-darwin/wasm-pack ~/.cargo/bin/
  ```
- `~/.cargo/bin` must precede Homebrew's rust on `PATH`: rustup's `cargo` honors
  `rust-toolchain.toml` (1.95.0), Homebrew's `rustc` does not. `scripts/upload-testflight.sh`
  prepends it for the build.

The Windshift App Store Connect key goes in `clients/mobile/ios/.env` (copy `.env.example`); the
file is gitignored, as is `*.p8`.

```sh
cd clients/mobile/ios
make testflight                       # auto-number, build pre-chain, archive, upload
make testflight BUILD_NUMBER=1234     # override the build number
make upload-testflight ARCHIVE=/path/to/Bramble.xcarchive
make prepare                          # just the web bundle + native FFI libs + cap sync
make open                             # open the project in Xcode
```

`make testflight` runs the same pre-chain the fastlane lanes do
(`pnpm core:build && pnpm ffi:build:ios && npx cap sync ios`), archives the `App` scheme in
Release with automatic signing (`-allowProvisioningUpdates`), and uploads through
`Config/TestFlightExportOptions.plist`. The first run must register the App Group, keychain
sharing and AutoFill Credential Provider capabilities on the two App IDs under team
`3QGSY282S5`; a signed-in Xcode account or the API key does that.

TestFlight builds expire after 90 days. Uploading a new build resets the clock, so rebuild
roughly every 60 to 75 days and on each upstream security release.

## App icon

Drop the new icon over the existing set at:

```
clients/mobile/ios/App/App/Assets.xcassets/AppIcon.appiconset/
```

`Contents.json` in that folder lists the required sizes. Upstream's other platform icons live
under `icon/`, `clients/mobile/android/.../res/`, the extension `public/` folders and
`clients/desktop/`; this fork only needs the iOS set replaced.

## Keeping up with upstream

```sh
git fetch upstream
git merge upstream/main
```

The iOS identity changes are small and localized; resolve conflicts in the files listed above.

## License

GPL-3.0, with upstream's additional permission for app stores
([APP-STORE-EXCEPTION.md](APP-STORE-EXCEPTION.md)). `services/mailbox` is AGPL-3.0. This fork
keeps both. Because this fork distributes a modified app through TestFlight, its source must stay
available to its users; it does.
