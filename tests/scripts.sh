#!/usr/bin/env bash
# Tests of the actions' scripts (scripts/): which runs publish what (image-tags.sh), and the
# smoke test against real images (image-smoke.sh), min-versions.sh against an image with stand-in
# node and php, and prune-images.sh against stand-ins for
# gh and curl. image-publish.sh needs GHCR, and isn't tested here.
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

# --- prune-images.sh, with gh and curl stubbed: keep 1 release; stable (a, whose index lists e)
# and dev (f) stay; b (an older release) and c (untagged) go.
stub=$(mktemp -d)
mkdir "$stub/bin" "$stub/manifests"
cat >"$stub/bin/gh" <<'EOF'
#!/usr/bin/env bash
# gh api --paginate <url>, or gh api -X DELETE <url>/<id>
[ "$2" = --paginate ] && exec cat "$STUB/versions"
id=${4##*/}
echo "$id" >>"$STUB/deleted"
case " $GONE " in *" $id "*) echo "gh: Package version not found. (HTTP 404)" >&2; exit 1 ;; esac
case " $BROKEN " in *" $id "*) echo "gh: Server Error (HTTP 500)" >&2; exit 1 ;; esac
EOF
cat >"$stub/bin/curl" <<'EOF'
#!/usr/bin/env bash
# the token request, or a manifest (-o <file> -w '%{http_code}'): 404 unless in $STUB/manifests
url=${*: -1}
out=/dev/null
while [ $# -gt 0 ]; do [ "$1" = -o ] && out=$2; shift; done
case $url in
  *ghcr.io/token*) echo '{"token":"t"}' ;;
  */manifests/*) f="$STUB/manifests/${url##*/}"
    if [ -f "$f" ]; then cp "$f" "$out"; printf 200; else printf '%s' "${MANIFEST_MISSING:-404}"; fi ;;
esac
EOF
chmod +x "$stub/bin/gh" "$stub/bin/curl"
old=2026-01-01T00:00:00Z
cat >"$stub/versions" <<EOF
[{"id":1,"name":"sha256:a","created_at":"$old","metadata":{"container":{"tags":["stable","20260102-aaaaaaa"]}}},
 {"id":2,"name":"sha256:b","created_at":"2025-12-01T00:00:00Z","metadata":{"container":{"tags":["20260101-bbbbbbb"]}}},
 {"id":3,"name":"sha256:c","created_at":"$old","metadata":{"container":{"tags":[]}}},
 {"id":5,"name":"sha256:f","created_at":"$old","metadata":{"container":{"tags":["dev"]}}},
 {"id":6,"name":"sha256:e","created_at":"$old","metadata":{"container":{"tags":[]}}}]
EOF
echo '{"manifests":[{"digest":"sha256:e"}]}' >"$stub/manifests/sha256:a"
prune() { # prune [VAR=value...]: runs prune-images.sh; what it deleted is in $stub/deleted
  : >"$stub/deleted"
  env -i PATH="$stub/bin:$PATH" STUB="$stub" IMAGE=ghcr.io/moist-mob/some-app PRUNE_KEEP=1 \
    GH_TOKEN=x GITHUB_STEP_SUMMARY="$stub/summary" "$@" "$scripts/prune-images.sh" >/dev/null 2>&1
}
prune || fail "prune-images.sh failed"
[ "$(sort "$stub/deleted" | xargs)" = "2 3" ] || fail "prune deleted: $(xargs <"$stub/deleted"), want 2 3"
ok "prune-images.sh: keeps stable, dev, the newest releases and their parts; deletes the rest"
prune GONE=3 || fail "a version already deleted failed the prune"
[ "$(sort "$stub/deleted" | xargs)" = "2 3" ] || fail "prune with GONE=3 deleted: $(xargs <"$stub/deleted")"
ok "prune-images.sh: a version another run deleted first is skipped (dev's manifest, f, is gone too)"
if prune BROKEN=2; then fail "a failed delete passed"; fi
if prune MANIFEST_MISSING=500; then fail "an unreadable manifest passed"; fi
ok "prune-images.sh: other errors still fail it"
rm -rf "$stub"

# --- image-smoke.sh and min-versions.sh, against test images
img=ci-smoke-test
cleanup() {
  docker image rm -f "$img:healthy" "$img:broken" "$img:nocheck" "$img:versions" >/dev/null 2>&1 || true
}
trap cleanup EXIT
docker build -q -t "$img:healthy" "$here/fixture" >/dev/null
docker build -q -t "$img:broken" --build-arg HEALTHY=0 "$here/fixture" >/dev/null
printf 'FROM busybox:stable\nCMD ["sleep", "60"]\n' | docker build -q -t "$img:nocheck" - >/dev/null
printf '%s\n' 'FROM busybox:stable' \
  "RUN printf '#!/bin/sh\\necho 26.15.1\\n' >/bin/node && printf '#!/bin/sh\\necho -n 8.4.9\\n' >/bin/php \\" \
  '  && chmod +x /bin/node /bin/php' | docker build -q -t "$img:versions" - >/dev/null
minv() { # minv <file contents>: min-versions.sh on the test image (node 26.15.1, php 8.4.9)
  printf '%s\n' "$1" >"$tmp/min-versions"
  env -i PATH="$PATH" IMAGE_REF="$img:versions" MIN_VERSIONS="$tmp/min-versions" \
    "$scripts/min-versions.sh" >/dev/null 2>&1
}
tmp=$(mktemp -d)
minv $'# why\nnode 26.15.1  # the fix\n\nphp 8.4.9' || fail "equal versions failed"
minv $'node 26.9.10\nphp 8.3.30' || fail "higher versions failed"
minv 'node 25' || fail "a major version alone failed"
ok "min-versions.sh: versions at or above the minimum pass; comments and blank lines are skipped"
for bad in 'node 26.15.2' 'node 27.0.0' 'php 8.4.10' $'node 26.15.1\nphp 8.5'; do
  if minv "$bad"; then fail "below a minimum passed: $bad"; fi
done
ok "min-versions.sh: a lower version fails (compared by number, not as text)"
for bad in 'ruby 3.4' 'node' 'node 26.x' 'node 26.15.1 26.16' '# nothing' ''; do
  if minv "$bad"; then fail "an unreadable file passed: $bad"; fi
done
if env -i PATH="$PATH" IMAGE_REF="$img:versions" MIN_VERSIONS="$tmp/none" "$scripts/min-versions.sh" >/dev/null 2>&1; then
  fail "a missing file passed"
fi
rm -rf "$tmp"
ok "min-versions.sh: unknown names, unreadable lines, an empty or missing file fail"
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
