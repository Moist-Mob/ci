#!/usr/bin/env bash
# The smoke test of a freshly built image, before anything is published: does it start?
# Step 3 of the image action, after the build.
#
#   IMAGE_REF=<image:tag> [SMOKE_ARGS=…] [SMOKE_CMD=…] image-smoke.sh
#
# The image must have a HEALTHCHECK. Then, either:
#   - by default, the image runs (with SMOKE_ARGS, e.g. dummy secrets) until its HEALTHCHECK
#     passes, for up to a minute;
#   - with SMOKE_CMD, for an image that can't be healthy without its secrets or the network,
#     the image checks itself instead: SMOKE_CMD (e.g. the app's own --smoke) must run to
#     completion and exit 0.
# SMOKE_ARGS and SMOKE_CMD are word-split into arguments.
set -euo pipefail

: "${IMAGE_REF:?}"
read -ra args <<<"${SMOKE_ARGS:-}"
read -ra cmd <<<"${SMOKE_CMD:-}"

if [ -z "$(docker image inspect -f '{{if .Config.Healthcheck}}ok{{end}}' "$IMAGE_REF")" ]; then
  echo "the image has no HEALTHCHECK" >&2
  exit 1
fi

if [ ${#cmd[@]} -gt 0 ]; then
  docker run --rm "${args[@]}" "$IMAGE_REF" "${cmd[@]}"
  echo "smoke command passed"
  exit
fi

name="smoke-$$"
trap 'docker rm -f "$name" >/dev/null 2>&1 || true' EXIT
docker run -d --name "$name" "${args[@]}" "$IMAGE_REF" >/dev/null
status=starting
for _ in $(seq 60); do
  status=$(docker inspect -f '{{.State.Health.Status}}' "$name")
  case $status in
    healthy) echo "healthy" && exit 0 ;;
    unhealthy) break ;;
  esac
  [ "$(docker inspect -f '{{.State.Running}}' "$name")" = true ] || break
  sleep 1
done
echo "not healthy (status: $status)" >&2
docker logs "$name" >&2
exit 1
