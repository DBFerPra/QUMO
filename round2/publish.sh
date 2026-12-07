#!/bin/bash
# Publishes the replies to the maintainer's review (approved by Diego on 2026-12-07).
# Usage: bash publish.sh           (from this directory)
# Stops at the first problem. Prints every URL it creates.
set -euo pipefail
cd "$(dirname "$0")"
R=ANFAIA/QUMO
HEAD_REF=DBFerPra:fix/qasm-whole-number-angles
EXPECTED_HEAD=8a8e5bf

# same GOT FILE: true if GOT equals FILE, with or without the newline that --jq adds
same() { { cat "$2"; echo; } | cmp -s "$1" - || cmp -s "$1" "$2"; }

echo "== 0. checks"
shasum -a 256 -c SHA256SUMS
gh auth status >/dev/null
reviews=$(gh api "repos/$R/pulls/113/reviews" --jq 'length')
if [ "$reviews" != "0" ]; then echo "STOP: #113 now has $reviews review(s). Do not post; report back."; exit 2; fi
gh api "repos/$R/issues/112" --jq '.body' > live112.md
if ! same live112.md issue112-body-prev.md; then echo "STOP: the #112 body changed since we posted it. Report back."; exit 3; fi
fork_head=$(gh api repos/DBFerPra/QUMO/git/ref/heads/fix/qasm-whole-number-angles --jq '.object.sha')
case "$fork_head" in "$EXPECTED_HEAD"*) ;; *) echo "STOP: fork branch is at $fork_head, expected $EXPECTED_HEAD"; exit 4;; esac
existing=$(gh pr list --repo "$R" --head fix/qasm-whole-number-angles --state all --json number --jq 'length')
if [ "$existing" != "0" ]; then echo "STOP: a PR for this branch already exists"; exit 5; fi

echo "== 1. open the #115 PR"
url=$(gh pr create --repo "$R" --base sota --head "$HEAD_REF" --title "$(cat pr115-title.txt)" --body-file pr115-body.md)
n=${url##*/}
echo "PR115_URL=$url"
case "$n" in ''|*[!0-9]*) echo "STOP: could not read the PR number from $url"; exit 6;; esac

sed "s/#PR115/#$n/g" comment-112.md > out-112.md
sed "s/#PR115/#$n/g" comment-115.md > out-115.md
if grep -q '#PR115' out-112.md out-115.md; then echo "STOP: placeholder left"; exit 7; fi

echo "== 2. edit the #112 body, then comment on #112"
gh issue edit 112 --repo "$R" --body-file issue112-body.md
gh api "repos/$R/issues/112" --jq '.body' > live112b.md
if same live112b.md issue112-body.md; then echo "#112 body verified byte for byte"; else echo "STOP: #112 body differs after the edit"; exit 8; fi
gh issue comment 112 --repo "$R" --body-file out-112.md

echo "== 3. comment on #113"
gh pr comment 113 --repo "$R" --body-file comment-113.md

echo "== 4. comment on #114 and #115"
gh issue comment 114 --repo "$R" --body-file comment-114.md
gh issue comment 115 --repo "$R" --body-file out-115.md

echo "== 5. verify every posted text byte for byte"
verify() { # issue number, file
  gh api "repos/$R/issues/$1/comments?per_page=100" --jq '[.[] | select(.user.login=="DBFerPra")] | last | .body' > "got-$1.md"
  if same "got-$1.md" "$2"; then echo "#$1 comment verified"; else echo "MISMATCH on #$1 comment"; fi
  gh api "repos/$R/issues/$1/comments?per_page=100" --jq '[.[] | select(.user.login=="DBFerPra")] | last | .html_url'
}
verify 112 out-112.md
verify 113 comment-113.md
verify 114 comment-114.md
verify 115 out-115.md
gh api "repos/$R/pulls/$n" --jq '.body' > got-pr.md
if same got-pr.md pr115-body.md; then echo "PR #$n body verified"; else echo "MISMATCH on PR #$n body"; fi
gh api "repos/$R/pulls/$n" --jq '.title, .head.sha, .base.ref, .html_url'
echo "DONE"
