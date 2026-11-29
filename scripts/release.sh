#!/usr/bin/env bash
# Build, sign and notarize a tracta release on this Mac.
#
#   scripts/release.sh 0.3.1
#
# Releases are built here, not in CI, because the Developer ID private key lives in this
# Mac's keychain and the signing and notary keys stay off GitHub (Chirag, 2026-11-29).
# The version must match cmd/tracta/main.go, and the tree must be clean, so the binaries
# are the tagged source.
#
# A raw Mach-O binary cannot carry a stapled ticket, so Gatekeeper checks the two macOS
# binaries online; they are signed and submitted because a signature is what that check
# reads. The submission id goes to dist/notarize.env. If Apple takes longer than the wait,
# poll it with `xcrun notarytool info <id> --keychain-profile <profile>` before publishing.
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
cd "$ROOT"

VERSION="${1:?usage: scripts/release.sh X.Y.Z}"
IDENTITY="${SIGN_IDENTITY:-Developer ID Application: Chirag Patnaik (ZLDMS5J4CF)}"
PROFILE="${NOTARY_PROFILE:-apple-personal-notary}"
WAIT="${NOTARY_WAIT:-60m}"

grep -q "^var version = \"$VERSION\"$" cmd/tracta/main.go || {
	echo "release: cmd/tracta/main.go does not say version $VERSION" >&2; exit 1; }
[ -z "$(git status --porcelain)" ] || { echo "release: the tree has uncommitted changes" >&2; exit 1; }

rm -rf dist
mkdir -p dist
SIGN_IDENTITY="$IDENTITY" sh scripts/build-binaries.sh

ZIP="dist/tracta-$VERSION-notarize.zip"
( cd dist && ditto -c -k --keepParent tracta-darwin-arm64 "$(basename "$ZIP")" \
	&& zip -qg "$(basename "$ZIP")" tracta-darwin-amd64 )

LOG="dist/notarize.log"
set +e
xcrun notarytool submit "$ZIP" --keychain-profile "$PROFILE" --wait --timeout "$WAIT" 2>&1 | tee "$LOG"
CODE=${PIPESTATUS[0]}
set -e
ID="$(awk '/^ *id: /{print $2; exit}' "$LOG")"
STATUS="$(awk -F': ' '/^ *status: /{s=$2} END{print s}' "$LOG")"
[ -n "$ID" ] || { echo "release: Apple returned no submission id; read $LOG" >&2; exit 1; }

# Quoted, because the identity carries the team id in parentheses.
cat > dist/notarize.env <<REC
VERSION='$VERSION'
SUBMISSION_ID='$ID'
STATUS='$STATUS'
IDENTITY='$IDENTITY'
REC
rm -f "$ZIP"

if [ "$CODE" -ne 0 ] || [ "$STATUS" != Accepted ]; then
	echo "release: submission $ID is '$STATUS' (notarytool exit $CODE); publish only after Apple accepts it" >&2
	exit 1
fi
echo "release: tracta $VERSION signed and notarized (submission $ID); publish dist/ with gh release create v$VERSION"
