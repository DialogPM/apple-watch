# Dialog for Apple Watch

A native watchOS app (SwiftUI) on the same Rust core as the other apps (`crates/chat-core`).
The watch is a linked device of the account, with its own keys.

State: a proof. The app starts the core, shows a linking code (QR) and, once a device of the
account has scanned and approved it, shows the linked account. Messages and calls are not
there yet.

## Layout

- `crates/chat-core/`: the client core, the same code the other Dialog apps run on.
- `core/`: chat-core behind a small C interface (`core/include/dialog_core.h`): commands and
  events as JSON, the same contract as the desktop and mobile apps. A Cargo workspace of its
  own, built with nightly Rust.
- `DialogWatch/`: the app.
- `project.yml`: the Xcode project, written by `xcodegen generate` (not kept in git).
- `build-core.sh`: builds the core's static libraries into `lib/`.

## Build

    rustup toolchain install nightly --component rust-src   # once
    ./build-core.sh            # or: ./build-core.sh release
    xcodegen generate
    open DialogWatch.xcodeproj

Xcode needs the watchOS platform (Settings > Components).

## Known limits

- 64-bit watches only (Series 9 and later, Ultra 2 and later, SE 3). The TLS library (`ring`)
  does not build for arm64_32, the chip of older watches.
- Rust has no prebuilt standard library for watchOS: the core is built with nightly Rust and
  `-Zbuild-std`.
- On watchOS SQLCipher takes its ciphers from CommonCrypto instead of OpenSSL, which has no
  watchOS build (`crates/chat-core/Cargo.toml`).
- The app is a watch app of its own (`WKWatchOnly`); to ship with the iPhone app it becomes a
  target of the iPhone app's project.

## Contributing

See [CONTRIBUTING.md](CONTRIBUTING.md); a first pull request asks you to sign the [CLA](CLA.md).

## License

AGPL-3.0-only, see `LICENSE`.
