#!/usr/bin/env bash
# Checks a built image against minimum versions of what runs in it (e.g. a release with a
# security fix): the image action, before publishing, and the min-versions action.
#
#   IMAGE_REF=<image:tag> MIN_VERSIONS=<file> min-versions.sh
#
# The file, one per line, with # comments:
#   node 26.15.1   # why: the fix this needs
#   php 8.4.27
# Known names: node, php. Fails if a version is lower, a line can't be read, or the file is
# missing. The result goes to the run's summary.
set -euo pipefail

: "${IMAGE_REF:?} ${MIN_VERSIONS:?}"
[ -f "$MIN_VERSIONS" ] || { echo "$MIN_VERSIONS: no such file" >&2; exit 1; }

# version <name>: that runtime's version in the image.
version() {
  case $1 in
    node) docker run --rm --entrypoint node "$IMAGE_REF" -p process.versions.node ;;
    php) docker run --rm --entrypoint php "$IMAGE_REF" -r 'echo PHP_VERSION;' ;;
    *) echo "$MIN_VERSIONS: unknown name $1 (known: node, php)" >&2; return 1 ;;
  esac
}

failed=0 n=0 report=""
while read -r name min extra; do
  [ -n "$name" ] || continue
  if [ -z "$min" ] || [ -n "$extra" ] || ! [[ $min =~ ^[0-9]+(\.[0-9]+)*$ ]]; then
    echo "$MIN_VERSIONS: can't read the line for \`$name\`: want <name> <version>" >&2
    exit 1
  fi
  have=$(version "$name")
  n=$((n + 1))
  if [[ $have =~ ^[0-9]+(\.[0-9]+)*$ ]] &&
    [ "$(printf '%s\n%s\n' "$min" "$have" | sort -V | head -n1)" = "$min" ]; then
    report+="- $name $have (at least $min)"$'\n'
  else
    report+="- $name $have: LOWER than $min"$'\n'
    failed=1
  fi
done < <(sed 's/#.*//' "$MIN_VERSIONS")

[ "$n" -gt 0 ] || { echo "$MIN_VERSIONS: no versions in it" >&2; exit 1; }
printf '### Minimum versions (%s)\n%s' "$MIN_VERSIONS" "$report" >>"${GITHUB_STEP_SUMMARY:-/dev/stdout}"
[ -z "${GITHUB_STEP_SUMMARY:-}" ] || printf '%s' "$report"
[ "$failed" = 0 ] || { echo "below a minimum version" >&2; exit 1; }
