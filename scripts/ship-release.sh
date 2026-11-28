#!/bin/bash
# Turns the current main into a release that installed copies pick up through Check for Updates:
#   scripts/ship-release.sh 0.2.0
# Tags main, builds and signs the DMG with this Mac's identity (scripts/release.sh), publishes the GitHub Release,
# adds the DMG to the appcast (scripts/appcast.sh, signed with the update key in this Mac's login keychain) and
# pushes the appcast to the gh-pages branch that GitHub Pages serves. Run it right after a merge to main.
# Everything that can refuse (the DMG, the signed appcast) happens before the tag and the release exist, so a refusal
# leaves nothing public to take back.
# Log: build/ship.log
# Settings for the GitHub workflow .github/workflows/auto-release.yml, all optional and unset on this Mac:
#   ENSEMBLE_SIGN_IDENTITY, ENSEMBLE_SIGN_CERT_PEM  as in scripts/release.sh: the identity is looked up in the keychain search list,
#                            so a runner's temporary keychain works the same as the login keychain here.
#   SPARKLE_ED_PRIVATE_KEY   the update key's text, read by scripts/appcast.sh instead of the login keychain.
#   ENSEMBLE_EXPECTED_REQUIREMENT  the designated requirement the app inside the DMG must have; anything else refuses
#                            before the tag and the release exist (a different certificate would reset every user's grants).
#   ENSEMBLE_SHIP_DRY_RUN=1  build, sign and check everything, then stop before the tag, the release and the appcast push.
#   ENSEMBLE_BUILD, ENSEMBLE_SKIP_VERSION  the build number (default: commit count) and a version skipped on purpose,
#                            both read by scripts/check-release-version.sh, which refuses before anything is built.
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
cd "$ROOT"
VERSION="${1:?usage: scripts/ship-release.sh <version, e.g. 0.2.0>}"
TAG="v$VERSION"
mkdir -p build
LOG=build/ship.log
log() { echo "[$(date -u +%FT%TZ)] $*" | tee -a "$LOG"; }

# A release signed with an expired local certificate breaks updates, and a new certificate resets every user's Camera
# and Accessibility grants, so the date must never be a surprise (docs/RELEASING.md, "Signing certificate expiry").
# The date is read from the certificate itself, so it cannot go stale. Developer ID certificates are Apple's and not
# checked. ENSEMBLE_SIGN_CERT_PEM points the check at a certificate file instead of the keychain, to try it out.
case "${ENSEMBLE_SIGN_IDENTITY:-}" in
  "Developer ID Application"*) ;;
  *)
    if [ -n "${ENSEMBLE_SIGN_CERT_PEM:-}" ]; then
      CERT="$(cat "$ENSEMBLE_SIGN_CERT_PEM" 2>/dev/null || true)"
    elif [ -n "${ENSEMBLE_SIGN_IDENTITY:-}" ]; then
      CERT="$(security find-certificate -c "$ENSEMBLE_SIGN_IDENTITY" -p 2>/dev/null || true)"
    else
      # The same order scripts/bundle.sh signs with: the default identity, then the app's earlier working name.
      CERT="$(security find-certificate -c "Ensemble Local Signing" -p 2>/dev/null \
        || security find-certificate -c "Clutch Local Signing" -p 2>/dev/null || true)"
    fi
    CERT_END="$(openssl x509 -noout -enddate <<<"$CERT" 2>/dev/null | cut -d= -f2 || true)"
    if [ -z "$CERT_END" ]; then
      log "warning: could not read the signing certificate's expiry date; see docs/RELEASING.md, \"Signing certificate expiry\""
    elif ! openssl x509 -noout -checkend 0 <<<"$CERT" >/dev/null; then
      log "error: the signing certificate expired on $CERT_END; releases signed with it break updates (docs/RELEASING.md, \"Signing certificate expiry\")"
      exit 1
    elif ! openssl x509 -noout -checkend 5184000 <<<"$CERT" >/dev/null; then
      log "warning: the signing certificate expires on $CERT_END, within 60 days; move to Developer ID signing before then (docs/RELEASING.md, \"Signing certificate expiry\")"
    fi
    ;;
esac

# Only a clean main that matches GitHub ships: the release must be exactly what was merged.
# Explicit refspecs: a clone made for one branch (the production Mac's job service clone) has no fetch refspec, so a
# plain fetch would leave origin/gh-pages and the remote tags missing.
git fetch --quiet --tags origin +refs/heads/main:refs/remotes/origin/main +refs/heads/gh-pages:refs/remotes/origin/gh-pages
[ "$(git rev-parse HEAD)" = "$(git rev-parse origin/main)" ] || { log "error: HEAD is not origin/main; check out main and pull first"; exit 1; }
[ -z "$(git status --porcelain --untracked-files=no)" ] || { log "error: uncommitted changes; this must be a clean main"; exit 1; }
git rev-parse -q --verify "refs/tags/$TAG" >/dev/null && { log "error: $TAG already exists; versions are never reused"; exit 1; }

REPO="$(gh repo view --json nameWithOwner --jq .nameWithOwner)"
# App tags only: a library tag (core-v*) in between would start the notes and the delta from the wrong release.
PREV="$(git describe --tags --abbrev=0 --match 'v[0-9]*' 2>/dev/null || true)"
log "shipping $TAG from $(git rev-parse --short HEAD) of $REPO (previous: ${PREV:-none})"

# Every release carries its "What's new" summary; refused before anything is built or tagged without a valid one.
WHATS_NEW="docs/whats-new/$VERSION.txt"
bash scripts/whats-new.sh check "$WHATS_NEW" || { log "error: $TAG has no valid release summary; write $WHATS_NEW (docs/RELEASING.md)"; exit 1; }

# Checked against the published appcast before anything is built, with the build number release.sh will stamp.
BUILD="${ENSEMBLE_BUILD:-$(git rev-list --count HEAD)}"
bash scripts/check-release-version.sh <(git show origin/gh-pages:appcast.xml 2>/dev/null || true) "$VERSION" "$BUILD" 2>&1 | tee -a "$LOG"
ENSEMBLE_VERSION="$VERSION" ENSEMBLE_BUILD="$BUILD" scripts/release.sh 2>&1 | tee -a "$LOG"
DMG="build/Ensemble-$VERSION.dmg"
[ -f "$DMG" ] || { log "error: $DMG was not built"; exit 1; }

# scripts/appcast.sh embeds the notes only from a file ending in .md, .html or .txt, and macOS mktemp adds no suffix.
NOTES_DIR="$(mktemp -d)"
NOTES="$NOTES_DIR/notes.md"
PAGES="$(mktemp -d)"
# The gh-pages checkout is a git worktree: remove it on every exit, or a failed run leaves it registered.
MNT=""
PREV_DIR="$(mktemp -d)"
cleanup() { [ -z "$MNT" ] || hdiutil detach -quiet -force "$MNT" 2>/dev/null || true; rm -rf "$NOTES_DIR"; git worktree remove --force "$PAGES" 2>/dev/null || true; rm -rf "$PAGES" "$PREV_DIR"; }
trap cleanup EXIT
# The notes are the change-note files added since the previous tag plus the subject of any change without one (scripts/release-notes.sh).
bash scripts/release-notes.sh "$PREV" > "$NOTES"

# The appcast lives on gh-pages; extend the published one so older items stay listed. It is built and checked now
# (scripts/appcast.sh refuses an unsigned item), before anything public exists; the download address is known
# from the tag alone.
git worktree add --quiet "$PAGES" origin/gh-pages --detach
rm -rf build/appcast
mkdir -p build/appcast
[ ! -f "$PAGES/appcast.xml" ] || cp "$PAGES/appcast.xml" build/appcast/appcast.xml
# The previous release's DMG lets the appcast carry a small delta for copies one release behind. A pre-release is
# not in the appcast, so no copy updates from it. Without the DMG the release ships with full downloads only.
PREV_DMG=""
if [ -n "$PREV" ] && [ "$PREV" = "${PREV%%-*}" ] \
  && gh release download "$PREV" --pattern "Ensemble-${PREV#v}.dmg" --dir "$PREV_DIR" 2>&1 | tee -a "$LOG" \
  && [ -f "$PREV_DIR/Ensemble-${PREV#v}.dmg" ]; then
  PREV_DMG="$PREV_DIR/Ensemble-${PREV#v}.dmg"
else
  log "no previous release DMG; shipping without a delta"
fi
ENSEMBLE_PREVIOUS_DMG="$PREV_DMG" ENSEMBLE_DOWNLOAD_PREFIX="https://github.com/$REPO/releases/download/$TAG/" ENSEMBLE_RELEASE_NOTES="$NOTES" ENSEMBLE_WHATS_NEW="$WHATS_NEW" \
  scripts/appcast.sh "$DMG" build/appcast 2>&1 | tee -a "$LOG"
[ -s build/appcast/appcast.xml ] || { log "error: no appcast was produced; nothing was tagged or published"; exit 1; }
# What the DMG really holds: the signing authority and the designated requirement of the app inside it. Anything but
# the expected requirement refuses here, while nothing is public.
if [ -n "${ENSEMBLE_EXPECTED_REQUIREMENT:-}" ] || [ "${ENSEMBLE_SHIP_DRY_RUN:-}" = "1" ]; then
  MNT="$(mktemp -d)"
  hdiutil attach -nobrowse -readonly -noverify -mountpoint "$MNT" "$DMG" >/dev/null || { log "error: could not open $DMG to check its signature"; exit 1; }
  AUTH="$(codesign -dvv "$MNT/Ensemble.app" 2>&1 | sed -n 's/^Authority=//p' | head -1)"
  REQ="$(codesign -d -r- "$MNT/Ensemble.app" 2>&1 | sed -n 's/^designated => //p')"
  codesign --verify --strict "$MNT/Ensemble.app" 2>&1 | tee -a "$LOG"
  hdiutil detach -quiet -force "$MNT" && MNT=""
  log "the app in $DMG: authority \"$AUTH\"; designated requirement: $REQ"
  if [ -n "${ENSEMBLE_EXPECTED_REQUIREMENT:-}" ]; then
    if [ "$(printf '%s' "$REQ" | tr 'A-F' 'a-f')" = "$(printf '%s' "$ENSEMBLE_EXPECTED_REQUIREMENT" | tr 'A-F' 'a-f')" ]; then
      log "designated requirement equals the expected one"
    else
      log "error: designated requirement differs from the expected one ($ENSEMBLE_EXPECTED_REQUIREMENT); nothing was tagged or published"; exit 1
    fi
  fi
fi
if [ "${ENSEMBLE_SHIP_DRY_RUN:-}" = "1" ]; then
  log "dry run: $DMG is signed and the appcast item is signed; nothing was tagged or published"; exit 0
fi
# The sha of the gh-pages copy the new appcast was built from. It is never replaced by a newer one: that would
# overwrite a change made to the published appcast in the meantime, such as a critical mark.
PAGES_SHA="$(git rev-parse -q --verify origin/gh-pages:appcast.xml || true)"
NEW_SHA="$(git hash-object build/appcast/appcast.xml)"

# The tag and the appcast go through GitHub's API, not git push: the production Mac's job service lets a job push
# only its own branch, and a release touches neither main nor any branch's history except gh-pages' appcast file.
# Ensemble.dmg, the same file under a fixed name, is what the website's Download buttons fetch directly:
# https://github.com/<repo>/releases/latest/download/Ensemble.dmg always resolves to the newest release.
cp "$DMG" build/Ensemble.dmg
# The appcast points the delta, and the previous version's item, at this release, so both files are attached to it.
ASSETS=("$DMG" "$DMG.sha256" build/Ensemble.dmg)
for DELTA in build/appcast/*.delta; do
  [ ! -f "$DELTA" ] || ASSETS+=("$DELTA")
done
[ -z "$PREV_DMG" ] || ASSETS+=("$PREV_DMG")
gh release create "$TAG" "${ASSETS[@]}" --target "$(git rev-parse HEAD)" \
  --title "Ensemble $VERSION" --notes-file "$NOTES" | tee -a "$LOG"

# The release is public by now, so only this push is tried again. A push can land while its reply is lost: a
# published appcast that already holds the new file counts as done.
for TRY in 1 2 3; do
  if gh api -X PUT "repos/$REPO/contents/appcast.xml" -f branch=gh-pages -f message="Appcast: Ensemble $VERSION" \
    -f content="$(base64 < build/appcast/appcast.xml | tr -d '\n')" ${PAGES_SHA:+-f sha="$PAGES_SHA"} --jq .commit.sha 2>&1 | tee -a "$LOG"; then
    break
  fi
  [ "$(gh api "repos/$REPO/contents/appcast.xml?ref=gh-pages" --jq .sha 2>/dev/null || true)" != "$NEW_SHA" ] || { log "the published appcast already holds $TAG"; break; }
  [ "$TRY" -lt 3 ] || { log "error: the appcast push failed 3 times; $TAG is released but installed copies do not see it (docs/RELEASING.md)"; exit 1; }
  log "the appcast push failed (attempt $TRY of 3); trying again in 10 seconds"
  sleep 10
done
log "done: $TAG released; installed copies see it within their next update check"
