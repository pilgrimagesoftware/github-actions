#!/usr/bin/env bash
# Print the release version for the commit being tagged.
#
# pull_request: the merged PR's head branch (release/X.Y.Z).
# push: the release/* PR associated with $GITHUB_SHA; if none is found,
#       "from <owner>/release/X.Y.Z" in the merge commit subject. A push
#       that is neither (hotfix, direct push) prints nothing and exits 0,
#       which the caller treats as "skip tagging".
#
# Env: EVENT_NAME, HEAD_REF (pull_request only), REPO, GITHUB_SHA, GH_TOKEN.
# Exits non-zero with a ::error:: annotation when a release ref is found but
# isn't X.Y.Z, or a pull_request head isn't release/*.
set -euo pipefail

SEMVER='^[0-9]+\.[0-9]+\.[0-9]+(-[0-9A-Za-z.-]+)?(\+[0-9A-Za-z.-]+)?$'

version_from_pulls() {
  # The API lists PRs whose merge commit (or head) is this SHA. Keep the
  # first release/* head. A failed lookup warns and falls through to the
  # subject, so a token regression is visible rather than silent.
  local out errf
  errf="$(mktemp)"
  if ! out="$(gh api "repos/${REPO}/commits/${GITHUB_SHA}/pulls" \
    --jq '[.[] | select(.head.ref | startswith("release/"))][0].head.ref // empty' \
    2>"$errf")"; then
    echo "::warning::PR lookup for ${GITHUB_SHA} failed; using the merge subject ($(tr '\n' ' ' <"$errf"))" >&2
    out=""
  fi
  rm -f "$errf"
  echo "$out"
}

version_from_subject() {
  git log -1 --format=%s "$GITHUB_SHA" 2>/dev/null \
    | sed -n -E 's#^Merge pull request \#[0-9]+ from [^/ ]+/(release/[^ ]+).*$#\1#p'
}

case "${EVENT_NAME:-}" in
  pull_request)
    REF="${HEAD_REF:-}"
    ;;
  push)
    REF="$(version_from_pulls)"
    if [ -z "$REF" ]; then
      REF="$(version_from_subject)"
    fi
    if [ -z "$REF" ]; then
      echo "::notice::${GITHUB_SHA} is not a release/* merge; nothing to tag" >&2
      exit 0
    fi
    ;;
  *)
    echo "::error::Unsupported event '${EVENT_NAME:-}'" >&2
    exit 1
    ;;
esac

VERSION="${REF#release/}"
if [ -z "$REF" ] || [ "$VERSION" = "$REF" ] || ! [[ "$VERSION" =~ $SEMVER ]]; then
  echo "::error::No release/X.Y.Z branch found for ${GITHUB_SHA:-HEAD} (got '${REF}')" >&2
  exit 1
fi
echo "$VERSION"
