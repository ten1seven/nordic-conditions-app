#!/usr/bin/env bash
#
# Nordic Conditions release pipeline: the mechanical half. Adapted from the Yield app's.
#
#   preflight → test → version bump → build + sign → zip → notarize → staple → re-zip
#   → verify (Gatekeeper) → Sparkle-sign
#
# It does NOT touch docs/appcast.xml, the git tag or the GitHub release: those need release
# notes, and the /release skill handles them using the edSignature this script prints.
#
# Usage:
#   scripts/release.sh 1.0.1               # full release build
#   scripts/release.sh --dry-run           # build, sign and zip only: no notarize, no git writes
#   scripts/release.sh 1.0.1 --skip-tests
#
set -euo pipefail
cd "$(dirname "$0")/.."

# ---------------------------------------------------------------- config
readonly NOTARY_PROFILE="notarytool-profile"
readonly SPARKLE_ACCOUNT="nordic-conditions"   # keychain account holding this app's EdDSA key
readonly PLIST="Resources/Info.plist"
readonly APP="build/Nordic Conditions.app"
# One file name for every release, so the landing page can link to releases/latest/download/<name>.
readonly ZIP="${PWD}/build/NordicConditions.zip"
readonly SPARKLE_SIGN=".build/artifacts/sparkle/Sparkle/bin/sign_update"
readonly LOG_DIR="build/logs"

step() { printf '\n\033[1;36m▸ %s\033[0m\n' "$*"; }
ok()   { printf '\033[0;32m  ✓ %s\033[0m\n' "$*"; }
die()  { printf '\n\033[0;31m✗ %s\033[0m\n' "$*" >&2; exit 1; }

# Run a command with its output logged; on failure show the log's tail and stop.
run() {
  local name="$1"; shift
  local log="${LOG_DIR}/${name}.log"
  if ! "$@" >"$log" 2>&1; then
    printf '\n\033[0;31m  ── last 30 lines of %s ──\033[0m\n' "$log" >&2
    tail -30 "$log" >&2
    die "${name} failed. Full log: ${log}"
  fi
}

current_version() { /usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' "$PLIST"; }
current_build()   { /usr/libexec/PlistBuddy -c 'Print :CFBundleVersion' "$PLIST"; }

# ------------------------------------------------------------------ args
VERSION=""
DRY_RUN=0
SKIP_TESTS=0
for arg in "$@"; do
  case "$arg" in
    --dry-run)    DRY_RUN=1 ;;
    --skip-tests) SKIP_TESTS=1 ;;
    -h|--help)    sed -n '2,16p' "$0" | sed 's/^# \{0,1\}//'; exit 0 ;;
    -*)           echo "unknown flag: $arg" >&2; exit 2 ;;
    *)            VERSION="$arg" ;;
  esac
done

mkdir -p "$LOG_DIR"

if [[ $DRY_RUN -eq 1 ]]; then
  if [[ -n "$VERSION" && "$VERSION" != "$(current_version)" ]]; then
    die "--dry-run builds the current version ($(current_version)) and never bumps. Drop '${VERSION}'."
  fi
  VERSION="$(current_version)"
  echo "DRY RUN: building ${VERSION}. No git writes, no notarization, no publish."
elif [[ -z "$VERSION" ]]; then
  die "No version given. Usage: scripts/release.sh 1.0.1   (current: $(current_version))"
elif [[ ! "$VERSION" =~ ^[0-9]+\.[0-9]+\.[0-9]+$ ]]; then
  die "Version must look like 1.0.1 (got: ${VERSION})"
fi

# ------------------------------------------------------------- preflight
step "Preflight"
[[ -f Resources/embedded.provisionprofile ]] \
  || die "Resources/embedded.provisionprofile is missing. Without it the build has no WeatherKit. See README."
ok "WeatherKit provisioning profile"

security find-identity -v -p codesigning 2>/dev/null | grep -q "Developer ID Application" \
  || die "No Developer ID Application certificate in the keychain"
ok "Developer ID certificate"

swift package resolve >/dev/null 2>&1 || true
[[ -x "$SPARKLE_SIGN" ]] || die "Sparkle's sign_update not found at ${SPARKLE_SIGN} (run: swift package resolve)"
ok "Sparkle tools"

if [[ $DRY_RUN -eq 0 ]]; then
  xcrun notarytool history --keychain-profile "$NOTARY_PROFILE" >/dev/null 2>&1 \
    || die "notarytool profile '${NOTARY_PROFILE}' missing or rejected.

A 403 'required agreement is missing or has expired' is an account block, not a build problem:
sign in at developer.apple.com/account, accept the pending agreement, wait a few minutes, re-run.

Otherwise store the credential:
  xcrun notarytool store-credentials \"${NOTARY_PROFILE}\" --apple-id EMAIL --team-id TEAM_ID"
  ok "Notary credential accepted"

  git diff --quiet && git diff --cached --quiet || die "Working tree is dirty. Commit or stash before releasing."
  ok "Working tree clean"
fi

# ----------------------------------------------------------------- tests
if [[ $SKIP_TESTS -eq 0 ]]; then
  step "Tests"
  if swift test >"${LOG_DIR}/test.log" 2>&1; then
    grep -E "Test run with" "${LOG_DIR}/test.log" | tail -1 | sed 's/^[[:space:]]*/  /'
    ok "All tests passed"
  else
    grep -E "error:|recorded an issue|failed" "${LOG_DIR}/test.log" | tail -20 | sed 's/^/  /' >&2 || true
    die "Tests failed. Release stopped. Full log: ${LOG_DIR}/test.log"
  fi
else
  step "Tests SKIPPED (--skip-tests)"
fi

# --------------------------------------------------------- version bump
# Idempotent: re-running after a mid-pipeline failure must not double-bump the build number.
if [[ $DRY_RUN -eq 0 ]]; then
  if [[ "$(current_version)" == "$VERSION" ]]; then
    step "Version already ${VERSION} (build $(current_build)), skipping bump"
  else
    NEXT_BUILD=$(( $(current_build) + 1 ))
    step "Bump to ${VERSION} (build ${NEXT_BUILD})"
    /usr/libexec/PlistBuddy -c "Set :CFBundleShortVersionString ${VERSION}" "$PLIST"
    /usr/libexec/PlistBuddy -c "Set :CFBundleVersion ${NEXT_BUILD}" "$PLIST"
    git add "$PLIST"
    git commit -q -m "Bump version to ${VERSION} (build ${NEXT_BUILD})

Co-Authored-By: Claude Opus 5.5 <noreply@anthropic.com>"
    ok "Committed $(git rev-parse --short HEAD)"
  fi
fi
readonly BUILD_NUM="$(current_build)"

# ---------------------------------------------------------- build & sign
step "Build (universal) and sign"
run build scripts/build-app.sh
grep -q "Signed with Developer ID, WeatherKit and the desktop widget" "${LOG_DIR}/build.log" \
  || die "The build wasn't signed with Developer ID, WeatherKit and the widget. See ${LOG_DIR}/build.log"
run codesign-verify codesign --verify --deep --strict --verbose=2 "$APP"
ok "Signed and verified"

# COPYFILE_DISABLE=1 + --norsrc strip AppleDouble "._" files, which make Gatekeeper reject an
# embedded framework even though notarization passes.
zip_app() {
  rm -f "$ZIP"
  ( cd "$(dirname "$APP")" && COPYFILE_DISABLE=1 ditto -c -k --norsrc --keepParent "$(basename "$APP")" "$ZIP" )
}

step "Zip"
zip_app
ok "$(basename "$ZIP") ($(stat -f%z "$ZIP") bytes)"

# ------------------------------------------------- notarize, staple, verify
if [[ $DRY_RUN -eq 1 ]]; then
  step "DRY RUN: skipping notarize/staple/verify"
else
  step "Notarize (1–3 min)"
  notary_status=0
  xcrun notarytool submit "$ZIP" --keychain-profile "$NOTARY_PROFILE" --wait \
    >"${LOG_DIR}/notarize.log" 2>&1 || notary_status=$?
  sed 's/^/  /' "${LOG_DIR}/notarize.log"
  if [[ $notary_status -ne 0 ]] || ! grep -q "status: Accepted" "${LOG_DIR}/notarize.log"; then
    die "Notarization did not return Accepted. Full log: ${LOG_DIR}/notarize.log
For details: xcrun notarytool log <submission id> --keychain-profile ${NOTARY_PROFILE}"
  fi
  ok "Notarization Accepted"

  step "Staple"
  run staple xcrun stapler staple "$APP"
  ok "Ticket stapled"

  step "Re-zip stapled app"
  zip_app
  ok "$(basename "$ZIP") ($(stat -f%z "$ZIP") bytes)"

  step "Verify (Gatekeeper)"
  run stapler-validate xcrun stapler validate "$APP"
  spctl_out="$(spctl -a -vvv -t exec "$APP" 2>&1 || true)"
  printf '%s\n' "$spctl_out" | sed 's/^/  /'
  grep -q "accepted" <<<"$spctl_out" || die "spctl rejected the app. Do not publish."
  ok "Gatekeeper: accepted, Notarized Developer ID"
fi

# -------------------------------------------------------- sparkle signature
step "Sparkle signature"
SIG_LINE="$("$SPARKLE_SIGN" --account "$SPARKLE_ACCOUNT" "$ZIP")"
ok "Signed for Sparkle"

cat <<SUMMARY

$(printf '\033[1;32m━━ Build ready ━━\033[0m')

  version   ${VERSION}  (build ${BUILD_NUM})
  zip       ${ZIP}
  appcast   ${SIG_LINE}

SUMMARY

if [[ $DRY_RUN -eq 1 ]]; then
  echo "Dry run: nothing committed, notarized or published."
else
  cat <<'NEXT'
Next (the /release skill handles these):
  1. Add an <item> to docs/appcast.xml with the version, build, edSignature and length above
  2. git add docs/appcast.xml && git commit -m "Update appcast for vX.Y.Z"
  3. git tag vX.Y.Z && git push origin vX.Y.Z
  4. gh release create vX.Y.Z build/NordicConditions.zip --title "vX.Y.Z" --notes "..." --verify-tag
  5. git push origin main   (after the release exists, so the appcast never points at a missing zip)
NEXT
fi
