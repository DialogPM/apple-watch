#!/bin/sh
# Builds the Dialog core for the Apple Watch (core/) as static libraries, one per SDK, into
# lib/: the Xcode project links them. Needs Rust nightly with rust-src, since the watch
# targets have no prebuilt standard library:
#
#   rustup toolchain install nightly --component rust-src
#
# Usage: ./build-core.sh [debug|release]   (debug by default)
#
# Only 64-bit watches for now (Series 9 and later, Ultra 2 and later, SE 3): the TLS library
# (ring) does not build for arm64_32, the chip of the older ones.
set -eu
cd "$(dirname "$0")"
mode="${1:-debug}"
flag=""
# The oldest watchOS the app runs on (project.yml): the C parts of the core are built for it.
export WATCHOS_DEPLOYMENT_TARGET=10.0
[ "$mode" = "release" ] && flag="--release"

build() { # <rust target> <sdk folder>
  (cd core && cargo +nightly build $flag -Zbuild-std=std,panic_abort --target "$1")
  mkdir -p "lib/$2"
  cp "core/target/$1/$mode/libdialog_watch_core.a" "lib/$2/"
}

build aarch64-apple-watchos-sim watchsimulator
build aarch64-apple-watchos watchos
echo "Built: lib/watchsimulator, lib/watchos ($mode)"
