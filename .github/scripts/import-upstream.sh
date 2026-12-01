#!/usr/bin/env bash
# Imports into the index the upstream commits that are old enough, as one change.
#
# The fork does not merge upstream: it applies the upstream diff since the commit recorded in
# .github/upstream-commit, without anything under .github/. Upstream can therefore never add or
# change a workflow of this repository, and the default token is enough to push the result.
#
# Only commits at least MIN_AGE_HOURS old are taken, so that a bad upstream commit has time to be
# noticed and reverted before it reaches a published image.
#
# Leaves the change staged and the commit message in $MESSAGE_FILE. Exits 0 when there is
# nothing to import (imported=false), 1 on a conflict or a rewritten upstream history.
set -euo pipefail

UPSTREAM_URL=${UPSTREAM_URL:-https://github.com/rustdesk/rustdesk-server.git}
UPSTREAM_BRANCH=${UPSTREAM_BRANCH:-master}
MIN_AGE_HOURS=${MIN_AGE_HOURS:-72}
RECORD=.github/upstream-commit
SUBMODULE=libs/hbb_common
MESSAGE_FILE=${MESSAGE_FILE:-$(git rev-parse --git-dir)/IMPORT_MESSAGE}
SUMMARY=${GITHUB_STEP_SUMMARY:-/dev/stdout}
OUTPUT=${GITHUB_OUTPUT:-/dev/null}

last=$(tr -d '[:space:]' < "$RECORD")
git fetch --quiet --no-tags --recurse-submodules=no "$UPSTREAM_URL" "$UPSTREAM_BRANCH"
if ! git merge-base --is-ancestor "$last" FETCH_HEAD; then
  echo "::error::Upstream ${UPSTREAM_BRANCH} no longer contains ${last:0:7}: its history was rewritten, import by hand"
  exit 1
fi

# The newest upstream commit such that it and every commit before it are old enough.
cutoff=$(($(date +%s) - MIN_AGE_HOURS * 3600))
target=$last
while read -r commit committed; do
  ((committed <= cutoff)) || break
  target=$commit
done < <(git rev-list --first-parent --reverse --no-commit-header --format='%H %ct' "$last..FETCH_HEAD")

if [[ $target == "$last" ]]; then
  echo "Nothing to import: no upstream commit older than ${MIN_AGE_HOURS} hours after ${last:0:7}." >> "$SUMMARY"
  echo "imported=false" >> "$OUTPUT"
  exit 0
fi

patch=$(mktemp)
trap 'rm -f "$patch"' EXIT
git diff --binary --full-index "$last" "$target" -- . ':(exclude).github' ":(exclude)$SUBMODULE" > "$patch"
if [[ -s $patch ]] && ! git apply --3way --index "$patch"; then
  {
    echo "### Conflict with upstream ${target:0:7}, nothing was pushed or published"
    echo
    git diff --name-only --diff-filter=U | sed 's/^/- /'
    echo
    echo "Apply upstream ${last:0:7}..${target:0:7} by hand (see FORK.md), push, then run this workflow again."
  } >> "$SUMMARY"
  echo "::error::Conflict between the fork and upstream ${target:0:7}, see the job summary"
  exit 1
fi

# The submodule pointer is not a text change: move it explicitly. The fork never changes it.
old_pointer=$(git rev-parse "$last:$SUBMODULE")
new_pointer=$(git rev-parse "$target:$SUBMODULE")
if [[ $old_pointer != "$new_pointer" ]]; then
  if [[ $(git rev-parse ":$SUBMODULE") != "$old_pointer" ]]; then
    echo "::error::${SUBMODULE} differs from upstream ${last:0:7} in the fork, import by hand"
    exit 1
  fi
  git update-index --cacheinfo "160000,${new_pointer},${SUBMODULE}"
fi

printf '%s\n' "$target" > "$RECORD"
git add "$RECORD"

count=$(git rev-list --count "$last..$target")
{
  echo "Import rustdesk/rustdesk-server ${target:0:7} (${count} commits)"
  echo
  echo "Upstream ${last:0:7}..${target:0:7}, each at least ${MIN_AGE_HOURS} hours old, without .github/:"
  echo
  # No @ and no #: a commit message must not notify upstream authors or link upstream numbers here.
  git log --reverse --format='- %h %s' "$last..$target" | tr -d '@#'
} > "$MESSAGE_FILE"

{
  echo "Imported upstream ${last:0:7}..${target:0:7} (${count} commits)."
  echo
  sed -n '5,$p' "$MESSAGE_FILE"
} >> "$SUMMARY"
{
  echo "imported=true"
  echo "message_file=${MESSAGE_FILE}"
} >> "$OUTPUT"
