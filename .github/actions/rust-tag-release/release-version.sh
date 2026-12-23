#!/usr/bin/env bash
# Print the release version for the commit being tagged.
#
# pull_request: the merged PR's head branch (release/X.Y.Z).
# push: the release/* PR associated with $GITHUB_SHA; if none is found,
#       "from <owner>/release/X.Y.Z" in the merge commit subject.
#
# Env: EVENT_NAME, HEAD_REF (pull_request only), REPO, GITHUB_SHA, GH_TOKEN.
# Exits non-zero with a ::error:: annotation when no valid version is found.
set -euo pipefail

SEMVER='^[0-9]+\.[0-9]+\.[0-9]+(-[0-9A-Za-z.-]+)?(\+[0-9A-Za-z.-]+)?$'

version_from_pulls() {
  # The API lists PRs whose merge commit (or head) is this SHA. Keep the
  # first release/* head; a failed lookup falls through to the subject.
  gh api "repos/${REPO}/commits/${GITHUB_SHA}/pulls" \
    --jq '[.[] | select(.head.ref | startswith("release/"))][0].head.ref // empty' \
    2>/dev/null || true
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
