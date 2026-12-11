#!/usr/bin/env bash
# Tests of the actions' scripts (scripts/): which runs publish what (image-tags.sh), and the
# smoke test against real images (image-smoke.sh). prune-images.sh and image-publish.sh need
# GHCR, and aren't tested here.
#
#   tests/scripts.sh
set -euo pipefail

here=$(dirname "$(readlink -f "$0")")
scripts=$(dirname "$here")/scripts
pass=0
ok() { pass=$((pass + 1)); printf 'ok %d - %s\n' "$pass" "$*"; }
fail() { printf 'FAIL - %s\n' "$*" >&2; exit 1; }

# --- image-tags.sh: tags <event> <ref> [PUBLISH_BRANCHES] [ACT]  (DEV_BRANCH from the caller)
tags() {
  env -i PATH="$PATH" OWNER=Moist-Mob REPO_NAME=Some-App EVENT="$1" GITHUB_REF="$2" \
    GITHUB_SHA=0123456789abcdef PUBLISH_BRANCHES="${3:-false}" ${4:+ACT=true} \
    ${DEV_BRANCH:+DEV_BRANCH="$DEV_BRANCH"} \
    "$scripts/image-tags.sh" 2>/dev/null
}
today=$(date -u +%Y%m%d)
expect_tags() { # expect_tags <want> <event> <ref> [PUBLISH_BRANCHES] [ACT]
  local want=$1 out
  shift
  out=$(tags "$@") || fail "image-tags.sh $*"
  grep -qx "image=ghcr.io/moist-mob/some-app" <<<"$out" || fail "image name for $*: $out"
  grep -qx "tags=$want" <<<"$out" || fail "tags for $*: got $(grep '^tags=' <<<"$out"), want $want"
}
expect_tags "$today-0123456 stable" push refs/heads/main
expect_tags "$today-0123456 stable" schedule refs/heads/main
expect_tags "dev-0123456 dev" push refs/heads/dev
expect_tags "" push refs/heads/feature
expect_tags "branch-feature-x-y" push refs/heads/feature/x+y true
expect_tags "" pull_request refs/pull/1/merge true
expect_tags "" push refs/tags/main
expect_tags "" push refs/heads/main false act
ok "image-tags.sh: main and dev publish, branches only when asked, never PRs, git tags or act"
DEV_BRANCH=sound-requests expect_tags "dev-0123456 dev" push refs/heads/sound-requests
DEV_BRANCH=sound-requests expect_tags "" push refs/heads/dev
DEV_BRANCH=sound-requests expect_tags "$today-0123456 stable" push refs/heads/main
if DEV_BRANCH=main tags push refs/heads/main >/dev/null; then fail "DEV_BRANCH=main accepted"; fi
ok "image-tags.sh: DEV_BRANCH publishes another branch as dev, and can't be main"
out=$(env -i PATH="$PATH" OWNER=Moist-Mob REPO_NAME=x IMAGE_NAME=Nginx EVENT=push \
  GITHUB_REF=refs/heads/main GITHUB_SHA=0123456 "$scripts/image-tags.sh" 2>/dev/null)
grep -qx "image=ghcr.io/moist-mob/nginx" <<<"$out" || fail "IMAGE_NAME: $out"
ok "image-tags.sh: IMAGE_NAME, lowercased"

# --- image-smoke.sh, against the fixture image
img=ci-smoke-test
cleanup() { docker image rm -f "$img:healthy" "$img:broken" "$img:nocheck" >/dev/null 2>&1 || true; }
trap cleanup EXIT
docker build -q -t "$img:healthy" "$here/fixture" >/dev/null
docker build -q -t "$img:broken" --build-arg HEALTHY=0 "$here/fixture" >/dev/null
printf 'FROM busybox:stable\nCMD ["sleep", "60"]\n' | docker build -q -t "$img:nocheck" - >/dev/null
smoke() { IMAGE_REF="$img:$1" SMOKE_ARGS="${2:-}" SMOKE_CMD="${3:-}" "$scripts/image-smoke.sh" >/dev/null 2>&1; }

smoke healthy "--tmpfs /data" || fail "a healthy image failed"
ok "image-smoke.sh: a healthy image passes"
if smoke broken "--tmpfs /data"; then fail "an unhealthy image passed"; fi
ok "image-smoke.sh: an image that never gets healthy fails"
if smoke nocheck; then fail "an image without a HEALTHCHECK passed"; fi
ok "image-smoke.sh: an image without a HEALTHCHECK fails"
smoke broken "" "true" || fail "SMOKE_CMD exiting 0 failed"
if smoke healthy "" "false"; then fail "SMOKE_CMD exiting 1 passed"; fi
ok "image-smoke.sh: SMOKE_CMD runs to completion instead, and must exit 0"
[ -z "$(docker ps -aq --filter "ancestor=$img:healthy" --filter "ancestor=$img:broken")" ] ||
  fail "smoke containers left behind"
ok "image-smoke.sh: leaves no containers behind"

echo "all $pass passed"
