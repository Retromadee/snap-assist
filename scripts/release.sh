#!/bin/bash
# Build a distributable Snap Assist release and the matching Homebrew cask.
#
#   ./scripts/release.sh                 # build dist/SnapAssist-<version>.zip + cask
#   ./scripts/release.sh 1.3.5           # bump the version first, then build
#   ./scripts/release.sh 1.3.5 --publish # also create the GitHub release and
#                                        # push the cask to the Homebrew tap
#
# Environment overrides:
#   GITHUB_REPO  repository hosting the releases   (default: from git remote origin)
#   TAP_REPO     Homebrew tap repository           (default: <owner>/homebrew-tap)
#   NOTES_FILE   Markdown file used as the GitHub release notes
#
# The app is universal (Apple Silicon + Intel). It is signed with the local
# identity from scripts/setup-signing.sh when present (recommended: the
# signature then stays the same across releases, so users keep their
# Accessibility / Screen Recording permissions after `brew upgrade`),
# otherwise ad-hoc.
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$ROOT"

PLIST="$ROOT/Resources/Info.plist"
NEW_VERSION=""
PUBLISH=0
for arg in "$@"; do
    case "$arg" in
        --publish) PUBLISH=1 ;;
        -h|--help) sed -n '2,17p' "$0"; exit 0 ;;
        *) NEW_VERSION="$arg" ;;
    esac
done

if [ -n "$NEW_VERSION" ]; then
    if ! [[ "$NEW_VERSION" =~ ^[0-9]+(\.[0-9]+){1,2}$ ]]; then
        echo "✗ Invalid version: $NEW_VERSION (expected e.g. 1.3.5)" >&2
        exit 1
    fi
    build_number="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleVersion' "$PLIST")"
    /usr/libexec/PlistBuddy -c "Set :CFBundleShortVersionString $NEW_VERSION" "$PLIST"
    /usr/libexec/PlistBuddy -c "Set :CFBundleVersion $((build_number + 1))" "$PLIST"
    echo "▸ Version set to $NEW_VERSION (build $((build_number + 1)))"
fi

VERSION="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' "$PLIST")"
BUNDLE_ID="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleIdentifier' "$PLIST")"

if [ -z "${GITHUB_REPO:-}" ]; then
    remote="$(git config --get remote.origin.url)"
    GITHUB_REPO="$(echo "$remote" | sed -E 's#(git@github.com:|https://github.com/)##; s#\.git$##')"
fi
OWNER="${GITHUB_REPO%%/*}"
TAP_REPO="${TAP_REPO:-$OWNER/homebrew-tap}"

echo "▸ Snap Assist $VERSION — $GITHUB_REPO"
UNIVERSAL=1 "$ROOT/scripts/build-app.sh" release

ZIP="$ROOT/dist/SnapAssist-$VERSION.zip"
DMG="$ROOT/dist/SnapAssist-$VERSION.dmg"
rm -f "$ZIP"
ditto -c -k --sequesterRsrc --keepParent "$ROOT/dist/SnapAssist.app" "$ZIP"
cp "$ROOT/dist/SnapAssist.dmg" "$DMG"
SHA256="$(shasum -a 256 "$ZIP" | awk '{print $1}')"
echo "✓ $ZIP"
echo "  sha256 $SHA256"

CASK_DIR="$ROOT/packaging/homebrew/Casks"
CASK="$CASK_DIR/snap-assist.rb"
mkdir -p "$CASK_DIR"
sed \
    -e "s|@VERSION@|$VERSION|g" \
    -e "s|@SHA256@|$SHA256|g" \
    -e "s|@GITHUB_REPO@|$GITHUB_REPO|g" \
    -e "s|@BUNDLE_ID@|$BUNDLE_ID|g" \
    "$ROOT/packaging/homebrew/snap-assist.rb.in" > "$CASK"
echo "✓ $CASK"

if [ "$PUBLISH" = "0" ]; then
    echo ""
    echo "Not published. To publish this build run:"
    echo "  ./scripts/release.sh --publish"
    exit 0
fi

# ── Publish ────────────────────────────────────────────────────────────────
command -v gh >/dev/null || { echo "✗ GitHub CLI (gh) is required to publish" >&2; exit 1; }

TAG="v$VERSION"
if gh release view "$TAG" --repo "$GITHUB_REPO" >/dev/null 2>&1; then
    echo "▸ Release $TAG exists: replacing its assets"
    gh release upload "$TAG" "$ZIP" "$DMG" --clobber --repo "$GITHUB_REPO"
else
    echo "▸ Creating release $TAG"
    NOTES_ARGS=()
    if [ -n "${NOTES_FILE:-}" ]; then
        NOTES_ARGS=(--notes-file "$NOTES_FILE")
    else
        NOTES_ARGS=(--notes "Install with Homebrew:

\`\`\`
brew trust ${TAP_REPO%%/*}/${TAP_REPO#*/homebrew-}
brew install --cask ${TAP_REPO%%/*}/${TAP_REPO#*/homebrew-}/snap-assist
\`\`\`

Or download \`SnapAssist-$VERSION.dmg\` and drag the app to Applications.")
    fi
    gh release create "$TAG" "$ZIP" "$DMG" \
        --repo "$GITHUB_REPO" \
        --title "Snap Assist $VERSION" \
        "${NOTES_ARGS[@]}"
fi

if ! gh repo view "$TAP_REPO" >/dev/null 2>&1; then
    echo "▸ Creating tap repository $TAP_REPO"
    gh repo create "$TAP_REPO" --public --description "Homebrew tap for Snap Assist"
fi

TAP_DIR="$(mktemp -d "${TMPDIR:-/tmp}/snapassist-tap.XXXXXX")"
trap 'rm -rf "$TAP_DIR"' EXIT
gh repo clone "$TAP_REPO" "$TAP_DIR" -- --quiet
mkdir -p "$TAP_DIR/Casks"
cp "$CASK" "$TAP_DIR/Casks/snap-assist.rb"
git -C "$TAP_DIR" add Casks/snap-assist.rb
if git -C "$TAP_DIR" diff --cached --quiet; then
    echo "✓ Tap already up to date"
else
    git -C "$TAP_DIR" commit --quiet -m "snap-assist $VERSION"
    git -C "$TAP_DIR" push --quiet origin HEAD
    echo "✓ Tap updated: $TAP_REPO"
fi

echo ""
echo "Users can now install with:"
echo "  brew trust ${TAP_REPO%%/*}/${TAP_REPO#*/homebrew-} && brew install --cask ${TAP_REPO%%/*}/${TAP_REPO#*/homebrew-}/snap-assist"
