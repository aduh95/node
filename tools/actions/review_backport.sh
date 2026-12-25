#!/bin/sh

BACKPORT_PR=$1

GH_BIN=$(command -v "${GH_BIN-gh}" || true)
[ -x "$GH_BIN" ] || [ -x "$(command -v jq || true)" ] || {
    # shellcheck disable=SC2016
    echo 'Missing required `gh` or `jq` dependency' >&2
    exit 1
}
[ -x "$(command -v curl || true)" ] || {
    # shellcheck disable=SC2016
    echo 'Missing required `curl` dependency' >&2
    exit 1
}
[ -n "$BACKPORT_PR" ] || {
    echo "Usage:" >&2
    echo 'tools/actions/review_backport.sh https://github.com/nodejs/node/pull/<backport-PR-number> | less' >&2
    echo 'DIFF_CMD="codium --wait --diff" tools/actions/review_backport.sh https://github.com/nodejs/node/pull/<backport-PR-number>' >&2

    exit 1
}

SED_CMD=
SED_CMD="${SED_CMD};"'s/^index [a-f0-9]\+..[a-f0-9]\+\( [0-7]\{6\}\)\?$/index eeeeeeeeee..eeeeeeeeee\1/g'
SED_CMD="${SED_CMD};"'s/^From [a-f0-9]\{40\} /From 0000000000000000000000000000000000000000 /'
SED_CMD="${SED_CMD};"'s/^@@ -[0-9]\+,[0-9]\+ +[0-9]\+,[0-9]\+ @@/@@ -111,1 +111,1 @@/'
SED_CMD="${SED_CMD};"'s#^\(Subject: \[PATCH [0-9]\+\)/[0-9]\+]#\1]#'

set -ex

REMOTE=${GIT_REMOTE:-https://github.com/${GH_REPO:-nodejs/node}.git}

BACKPORT_PR_URL=
case "$BACKPORT_PR" in
  (https://github.com/*/pull/[0-9]*[!0-9]*) ;;
  (https://github.com/*/pull/[0-9]*) BACKPORT_PR_URL=$BACKPORT_PR ;;
  (*) ;;
esac
[ -n "$BACKPORT_PR_URL" ] || {
  [ -x "$GH_BIN" ] || {
    # shellcheck disable=SC2016
    echo 'Missing `gh` dependency to resolve PR URL. Please provide a normalized URL or set GH_BIN in your env' >&2
    exit 1
  }
  BACKPORT_PR_URL=$("$GH_BIN" pr view "$BACKPORT_PR" --json url --jq .url)
}

WORKDIR=$(mktemp -d)
trap 'set -x; rm -rf "$WORKDIR"; set +x; trap - EXIT; exit' EXIT INT HUP
ORIGINAL=$WORKDIR/original.patch
BACKPORT=$WORKDIR/backport.patch
BUFFER=$WORKDIR/buffer.patch

curl -fsSLo "$BUFFER" "$BACKPORT_PR_URL.patch?full_index=1"
sed "$SED_CMD" "$BUFFER" > "$BACKPORT"

ORIGINAL_COMMITS=$(
  LAST_FETCHED=
  COMMIT_COUNT=$(git mailsplit -o"$WORKDIR" "$BUFFER")
  i=0
  while [ "$i" -lt "$COMMIT_COUNT" ]; do
    i=$((i + 1))
    MAIL=$WORKDIR/$(printf '%04d' "$i")

    read -r _ COMMIT_SHA _ < "$MAIL"
    V8_COMMIT_URL=$(git interpret-trailers --parse "$MAIL" | sed -n '/^Refs: https:/h;$ {x;s/^Refs: //p;}')
    [ -n "$V8_COMMIT_URL" ] || {
      echo "Missing Refs in commit message for $COMMIT_SHA" >&2
      continue
    }

    curl -fsSLo "$BUFFER" "$V8_COMMIT_URL.patch?full_index=1"
    /Users/duhamean/Documents/nodejs/node/tools/actions/rewrite-backport-commit.py \
      --short-hash 12 --prefix="[PATCH $i] deps: V8: " --suffix="$(printf '\nRefs: %s\n\n' "$V8_COMMIT_URL")" \
      "$BUFFER" \
    | sed "$SED_CMD" >> "$ORIGINAL"
  done
)

# xargs git format-patch --no-signature --stdout --root --no-walk=unsorted > "$BUFFER" <<EOF
# ${ORIGINAL_COMMITS:?Could not find any commit being backported}
# EOF
# sed "$SED_CMD" "$BUFFER" > "$ORIGINAL"
${DIFF_CMD:-diff} "$ORIGINAL" "$BACKPORT" || echo "diff command exited with $?" >&2

set +x

[ ! -x "$GH_BIN" ] || {
  printf "Approve the PR using gh? [y/N] "
  read -r r
  [ "$r" != "y" ] || {
    set -x
    "$GH_BIN" pr review "$BACKPORT_PR_URL" --approve
  }
}
