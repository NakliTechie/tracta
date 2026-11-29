#!/bin/sh
# Build static tracta binaries for macOS, Linux and Windows into dist/ (no cgo, stripped).
# With SIGN_IDENTITY set (scripts/release.sh sets it), the two macOS binaries are signed with
# that Developer ID before the checksums are taken; without it they stay unsigned, which is
# what a development build wants.
set -eu
SIGN_IDENTITY=${SIGN_IDENTITY:-}
HERE=$(cd "$(dirname "$0")/.." && pwd)
cd "$HERE"
for target in darwin/arm64 darwin/amd64 linux/amd64 linux/arm64 windows/amd64; do
  os=${target%/*}; arch=${target#*/}; ext=""; [ "$os" = windows ] && ext=".exe"
  CGO_ENABLED=0 GOOS=$os GOARCH=$arch go build -trimpath -ldflags "-s -w" -o "dist/tracta-$os-$arch$ext" ./cmd/tracta
  if [ -n "$SIGN_IDENTITY" ] && [ "$os" = darwin ]; then
    codesign --force --timestamp --options runtime --sign "$SIGN_IDENTITY" "dist/tracta-$os-$arch"
    codesign --verify --strict --verbose=2 "dist/tracta-$os-$arch"
  fi
done
(cd dist && shasum -a 256 tracta-* > SHA256SUMS)
ls -la dist/tracta-* && cat dist/SHA256SUMS
