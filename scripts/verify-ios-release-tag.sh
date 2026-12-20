#!/usr/bin/env bash
set -euo pipefail

mode=${1:-}
tag=${2:-}
expected=${3:-}
if [[ ( "$mode" != check && "$mode" != ensure ) || -z "$tag" || ! "$expected" =~ ^[0-9a-f]{40}$ ]]; then
  echo 'Usage: verify-ios-release-tag.sh check|ensure TAG COMMIT_SHA' >&2
  exit 1
fi
ref="refs/tags/$tag"
git check-ref-format "$ref"
if [[ "$(git rev-parse HEAD)" != "$expected" ]]; then
  echo 'The checked-out commit does not match the release build commit.' >&2
  exit 1
fi

remote_tag_commit() {
  local refs
  refs=$(git ls-remote --tags origin "$ref" "${ref}^{}") || return 1
  # Annotated tags have both a tag object and a peeled target. Prefer the
  # peeled object and compare it with the exact commit (not a branch name).
  awk -v ref="$ref" '$2 == ref { raw = $1 } $2 == ref "^{}" { peeled = $1 }
    END { if (peeled != "") print peeled; else if (raw != "") print raw }' <<< "$refs"
}

actual=$(remote_tag_commit)
if [[ "$mode" == ensure && -z "$actual" ]]; then
  # Never force-update a tag. A concurrent writer may have created it;
  # only continue if the remote resolves to the intended commit.
  if ! git push origin "$expected:$ref"; then
    echo 'Could not create release tag; checking the remote tag before proceeding.' >&2
  fi
  actual=$(remote_tag_commit)
fi

if [[ -z "$actual" && "$mode" == check ]]; then
  exit 0
fi
if [[ "$actual" != "$expected" ]]; then
  printf 'Release tag %s resolves to %s, expected %s.\n' "$tag" "${actual:-<missing>}" "$expected" >&2
  exit 1
fi
