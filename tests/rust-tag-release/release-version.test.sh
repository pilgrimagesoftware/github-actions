#!/usr/bin/env bash
# Tests for .github/actions/rust-tag-release/release-version.sh.
# Stubs `gh` on PATH and builds a throwaway git repo for merge subjects.
# Run: bash tests/rust-tag-release/release-version.test.sh
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
SCRIPT="$ROOT/.github/actions/rust-tag-release/release-version.sh"
WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT

# gh stub: prints $GH_STUB_REF as a matching head ref (what the real --jq
# filter would yield), nothing when unset, or fails when GH_STUB_FAIL=1.
mkdir -p "$WORK/bin"
cat >"$WORK/bin/gh" <<'STUB'
#!/usr/bin/env bash
[ "${GH_STUB_FAIL:-0}" = 1 ] && { echo "HTTP 403" >&2; exit 1; }
[ -n "${GH_STUB_REF:-}" ] && echo "$GH_STUB_REF"
exit 0
STUB
chmod +x "$WORK/bin/gh"
export PATH="$WORK/bin:$PATH"

git -C "$WORK" init -q repo
cd "$WORK/repo"
commit() { git -c user.name=t -c user.email=t@t -c commit.gpgsign=false commit -q --allow-empty -m "$1"; git rev-parse HEAD; }
SHA_MERGE="$(commit $'Merge pull request #670 from pilgrimagesoftware/release/1.49.0\n\nRelease 1.49.0')"
SHA_PLAIN="$(commit 'chore: unrelated push')"
export REPO=owner/repo

FAILS=0
expect() { # name expected-stdout expected-exit, then env assignments
  local name="$1" want="$2" want_rc="$3" got rc
  shift 3
  set +e
  got="$(env "$@" bash "$SCRIPT" 2>/dev/null)"
  rc=$?
  set -e
  if [ "$got" = "$want" ] && [ "$rc" = "$want_rc" ]; then
    echo "ok   $name"
  else
    echo "FAIL $name: got '$got' rc=$rc, want '$want' rc=$want_rc"
    FAILS=$((FAILS + 1))
  fi
}

expect "pull_request head release/1.49.0" 1.49.0 0 EVENT_NAME=pull_request HEAD_REF=release/1.49.0 GITHUB_SHA="$SHA_PLAIN"
expect "pull_request non-release head" "" 1 EVENT_NAME=pull_request HEAD_REF=feature/x GITHUB_SHA="$SHA_PLAIN"
expect "push: PR head release/1.49.0" 1.49.0 0 EVENT_NAME=push GH_STUB_REF=release/1.49.0 GITHUB_SHA="$SHA_PLAIN"
expect "push: PR head prerelease" 2.0.0-rc.1 0 EVENT_NAME=push GH_STUB_REF=release/2.0.0-rc.1 GITHUB_SHA="$SHA_PLAIN"
expect "push: no PR, merge subject" 1.49.0 0 EVENT_NAME=push GITHUB_SHA="$SHA_MERGE"
expect "push: API error, merge subject" 1.49.0 0 EVENT_NAME=push GH_STUB_FAIL=1 GITHUB_SHA="$SHA_MERGE"
expect "push: neither -> error" "" 1 EVENT_NAME=push GITHUB_SHA="$SHA_PLAIN"
expect "push: release ref not semver" "" 1 EVENT_NAME=push GH_STUB_REF=release/next GITHUB_SHA="$SHA_PLAIN"
expect "unsupported event" "" 1 EVENT_NAME=workflow_dispatch GITHUB_SHA="$SHA_PLAIN"

[ "$FAILS" = 0 ] || { echo "$FAILS failed"; exit 1; }
echo "all passed"
