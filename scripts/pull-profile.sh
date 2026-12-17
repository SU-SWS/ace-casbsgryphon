#!/usr/bin/env bash
#
# Pull a stanford_profile release tag into the git subtree at
# docroot/profiles/custom/stanford_profile.
#
# Usage: scripts/pull-profile.sh <tag>        e.g. scripts/pull-profile.sh 13.1.0
#        composer pull-profile <tag>
#
# Environment:
#   PROFILE_REPO  Upstream URL (default: public HTTPS URL, so no SSH key needed).
#
# See docs/upstream_updates.md, "Path A". For a major update or stale subtree
# metadata, the script stops and points you to Path B.

set -euo pipefail

PREFIX=docroot/profiles/custom/stanford_profile
REPO=${PROFILE_REPO:-https://github.com/SU-SWS/stanford_profile.git}

# CASBS overrides re-applied to the profile composer.json after every pull.
# Format: "<package> <constraint>". Everything else must match upstream.
COMPOSER_PINS=(
  "drupal/jsonapi_views ~1.1.0"
)

die() { echo "pull-profile: $*" >&2; exit 1; }
info() { echo "==> $*"; }

TAG=${1:-}
[[ -n "$TAG" ]] || die "usage: $0 <stanford_profile tag>   (e.g. 13.1.0)"
[[ "$TAG" =~ ^[0-9]+\.[0-9]+\.[0-9]+$ ]] || die "'$TAG' is not a release tag (X.Y.Z). Never pull a branch."

cd "$(git rev-parse --show-toplevel)"

# --- Preflight -------------------------------------------------------------

git rev-parse -q --verify MERGE_HEAD >/dev/null \
  && die "a merge is already in progress. Finish or abort it first."
git diff --quiet && git diff --cached --quiet \
  || die "tracked files have uncommitted changes. Commit them or 'git stash push -- <paths>' (don't use --include-untracked/--all)."

CUR=$(git log -1 --grep="^git-subtree-dir: $PREFIX/*\$" --format=%B \
  | sed -n 's/^git-subtree-split: *//p')
[[ -n "$CUR" ]] || die "no git-subtree-split metadata found for $PREFIX. Use Path B."

info "Resolving tag $TAG on $REPO"
# Last line is the peeled commit for annotated tags, the commit itself otherwise.
SHA=$(git ls-remote "$REPO" "refs/tags/$TAG" "refs/tags/$TAG^{}" | tail -n1 | cut -f1)
[[ -n "$SHA" ]] || die "tag $TAG not found on $REPO."

if [[ "$CUR" == "$SHA" ]]; then
  info "Subtree is already at $TAG ($SHA). Nothing to do."
  exit 0
fi

info "Fetching $TAG"
git fetch --quiet --no-tags "$REPO" "refs/tags/$TAG"

git cat-file -e "$CUR^{commit}" 2>/dev/null \
  || git fetch --quiet --no-tags "$REPO" "$CUR" 2>/dev/null \
  || die "can't fetch the recorded split commit $CUR. Use Path B."

git merge-base --is-ancestor "$CUR" "$SHA" \
  || die "$TAG is not a descendant of the recorded split $CUR (downgrade or branch jump). Use Path B."

# Stale-metadata check: the version in our info.yml must equal the version at
# the recorded split. A GitHub squash-merge of an earlier update breaks this.
version_of() { sed -n 's/^version: *//p' | tr -d "\"' "; }
HAVE=$(version_of < "$PREFIX/stanford_profile.info.yml")
RECORDED=$(git show "$CUR:stanford_profile.info.yml" | version_of)
[[ "$HAVE" == "$RECORDED" ]] \
  || die "subtree metadata is stale: files say $HAVE, history says $RECORDED ($CUR). Use Path B."

info "Pulling $RECORDED -> $TAG"

# --- Pull ------------------------------------------------------------------

PULL_OK=1
git subtree pull --prefix="$PREFIX" --squash \
  -m "Merge stanford_profile $TAG into $PREFIX" "$REPO" "refs/tags/$TAG" \
  || PULL_OK=0

if [[ $PULL_OK -eq 0 ]] && ! git rev-parse -q --verify MERGE_HEAD >/dev/null; then
  die "git subtree pull failed without starting a merge (see output above)."
fi

# Verify the new squash commit records the tag's sha.
NEW_SPLIT=$(git log -1 --grep="^git-subtree-dir: $PREFIX/*\$" --format=%B \
  $( [[ $PULL_OK -eq 0 ]] && echo MERGE_HEAD || echo HEAD ) \
  | sed -n 's/^git-subtree-split: *//p')
[[ "$NEW_SPLIT" == "$SHA" ]] \
  || die "new git-subtree-split is '$NEW_SPLIT', expected $SHA. Investigate before committing."

# --- Profile composer.json / info.yml: upstream + CASBS pins ---------------

git show "$SHA:stanford_profile.info.yml" > "$PREFIX/stanford_profile.info.yml"
git show "$SHA:composer.json" > "$PREFIX/composer.json"
for pin in "${COMPOSER_PINS[@]}"; do
  pkg=${pin%% *}; constraint=${pin#* }
  grep -q "\"$pkg\":" "$PREFIX/composer.json" \
    || die "upstream $TAG composer.json no longer requires $pkg. Review COMPOSER_PINS in $0."
  sed -i -E "s|(\"$pkg\": *)\"[^\"]*\"|\1\"$constraint\"|" "$PREFIX/composer.json"
done
git add "$PREFIX/composer.json" "$PREFIX/stanford_profile.info.yml"

# --- Report ----------------------------------------------------------------

echo
info "Profile composer.json vs upstream $TAG (expect only the CASBS pins):"
git show "$SHA:composer.json" | diff - "$PREFIX/composer.json" || true

if [[ $PULL_OK -eq 1 ]]; then
  if ! git diff --cached --quiet; then
    git commit --quiet -m "Re-apply CASBS pins to stanford_profile $TAG composer.json"
    info "Merged cleanly; committed the pin re-apply on top."
  else
    info "Merged cleanly."
  fi
  exit 0
fi

CONFLICTS=$(git diff --name-only --diff-filter=U)
echo
if [[ -n "$CONFLICTS" ]]; then
  info "Resolve these conflicts (see the drift appendix in docs/upstream_updates.md):"
  echo "$CONFLICTS" | sed 's/^/    /'
  echo "    then: git add <files> && git commit --no-edit"
  exit 1
fi
info "All conflicts were in composer.json/info.yml and are resolved. Finish with: git commit --no-edit"
