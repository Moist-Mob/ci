#!/usr/bin/env bash
# Pushes and signs the image the smoke test passed. The last step of the image action.
#
#   IMAGE=ghcr.io/<owner>/<name> TAGS="<immutable> [<floating>…]" GH_TOKEN=… image-publish.sh
#
# The image built as $IMAGE:ci gets the first (immutable) tag, is pushed, and is signed with
# cosign: keyless, the workflow's own identity (it needs `id-token: write`). Only then do the
# floating tags (stable, dev) move, so they
# never point at an unsigned image. The digest and tags go to the run's summary.
set -euo pipefail

: "${IMAGE:?} ${TAGS:?} ${GH_TOKEN:?} ${GITHUB_ACTOR:?}"
read -r first rest <<<"$TAGS"

printf %s "$GH_TOKEN" | docker login ghcr.io -u "$GITHUB_ACTOR" --password-stdin

docker tag "$IMAGE:ci" "$IMAGE:$first"
docker push -q "$IMAGE:$first"
digest=$(docker image inspect -f '{{range .RepoDigests}}{{println .}}{{end}}' "$IMAGE:ci" | grep -m1 "^$IMAGE@")
cosign sign --yes "$digest"

# Only now, signed, does the floating tag move.
for tag in $rest; do
  docker tag "$IMAGE:ci" "$IMAGE:$tag"
  docker push -q "$IMAGE:$tag"
done

{
  echo "### Published"
  echo "\`$digest\`"
  for tag in $TAGS; do echo "- \`$IMAGE:$tag\`"; done
} >>"${GITHUB_STEP_SUMMARY:-/dev/stdout}"
