#!/usr/bin/env bash
# Rebuild the Mac App Store screenshots (2880 x 1800, PNG, sRGB, no alpha) from the real
# app: compiles the app's Swift sources (all but FringeMain.swift) with Screenshots.swift
# into a headless harness, which solves each example scene at final quality (or checks a
# puzzle's reference design), renders the app window offscreen at 2x in the shot's light or
# dark appearance (never shown, activated or sent input), and sets it with its headline on
# a page made from its own blurred field image. Writes 01-*.png ... 06-*.png next to this
# script, and the bare window captures to target/appstore-screenshots/raw for review.
#
# usage: appstore/screenshots/build.sh [PREFIX]   (PREFIX, e.g. 03, renders only that shot)
#
# Environment, for tuning:
#   FRINGE_RAW_DIR         where the bare window captures go (default target/appstore-screenshots/raw)
#   FRINGE_SILVER_SCROLL   the silver shot's inspector scroll offset in points (default 250)
#   FRINGE_DEBUG_SCROLL    set to list inspector rows that straddle the toolbar or the bottom edge
set -euo pipefail

root="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
cd "$root"
out="appstore/screenshots"
work="target/appstore-screenshots"
export FRINGE_RAW_DIR="${FRINGE_RAW_DIR:-$work/raw}"
mkdir -p "$work" "$FRINGE_RAW_DIR"

# Always: a stale core library would link against an older FFI header.
cargo build --release --lib

find swift/Sources/Fringe -name '*.swift' ! -name FringeMain.swift | sort > "$work/sources.txt"
# shellcheck disable=SC2046
swiftc -parse-as-library -O -target arm64-apple-macos26.0 \
    -I swift/Sources/CFringeCore/include \
    -L target/release -lfringe_core -lc++ \
    $(cat "$work/sources.txt") "$out/Screenshots.swift" \
    -o "$work/fringe-screenshots"

# Fixed locale, language and accent colour, so the numbers and the accent do not follow
# the build machine's settings. The harness sets each shot's appearance itself.
"$work/fringe-screenshots" "$out" ${1:+"$1"} \
    -AppleLocale en_US -AppleLanguages '(en)' -AppleAccentColor 4

for f in "$out"/0*.png; do
    sips -g pixelWidth -g pixelHeight -g hasAlpha -g space "$f" | tail -n +2 | tr -s ' ' | paste -sd ' ' - | sed "s|^|$(basename "$f"): |"
done
