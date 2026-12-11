#!/usr/bin/env bash
# The image's name and the tags this run publishes, if any. Step 1 of the image action.
#
#   main   → <YYYYMMDD>-<sha7>, then stable
#   dev    → dev-<sha7>, then dev (DEV_BRANCH names another branch to publish as dev instead)
#   others → branch-<name>, only with PUBLISH_BRANCHES=true (test images)
#   pull requests, git tags, `act` → nothing
#
# The first tag is immutable: pushed and signed before the rest move (image-publish.sh).
# Decided on the full ref, so that a git tag named "main" publishes nothing.
#
# Inputs (environment): OWNER, REPO_NAME, EVENT (the event's name), IMAGE_NAME (default:
# the repository's name), DEV_BRANCH (default: dev), PUBLISH_BRANCHES, and Actions'
# GITHUB_REF, GITHUB_SHA, ACT.
# Output: image=… and tags=… to GITHUB_OUTPUT (stdout when unset).
set -euo pipefail

: "${OWNER:?} ${REPO_NAME:?} ${EVENT:?} ${GITHUB_REF:?} ${GITHUB_SHA:?}"
name=${IMAGE_NAME:-$REPO_NAME}
image="ghcr.io/${OWNER,,}/${name,,}"
sha=${GITHUB_SHA::7}
dev_branch=${DEV_BRANCH:-dev}
if [ "$dev_branch" = main ]; then
  echo "DEV_BRANCH can't be main" >&2
  exit 1
fi

tags=""
if [ "$EVENT" != pull_request ] && [ -z "${ACT:-}" ]; then
  case "$GITHUB_REF" in
    refs/heads/main) tags="$(date -u +%Y%m%d)-$sha stable" ;;
    "refs/heads/$dev_branch") tags="dev-$sha dev" ;;
    refs/heads/*)
      if [ "${PUBLISH_BRANCHES:-false}" = true ]; then
        tags="branch-$(printf %s "${GITHUB_REF#refs/heads/}" | tr -c 'A-Za-z0-9_.-' -)"
      fi
      ;;
  esac
fi

{
  echo "image=$image"
  echo "tags=$tags"
} >>"${GITHUB_OUTPUT:-/dev/stdout}"
echo "image $image, tags: ${tags:-(none, not publishing)}" >&2
