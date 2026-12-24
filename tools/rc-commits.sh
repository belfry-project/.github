#!/usr/bin/env bash
# Is there a release candidate of this final version that was released and
# tested at exactly the commits of the final release, in all four repositories?
#
#   tools/rc-commits.sh 1.3.3 [--sha <repo>=<commit> ...]
#
# A release candidate X.Y.Z-rc.N qualifies when, in belfry-ee, belfry,
# belfry-operator and helm-charts:
#   - the tag X.Y.Z-rc.N points to the same commit as the tag X.Y.Z (or, for a
#     release that is not tagged yet, the commit given with --sha);
#   - its release is a published pre-release;
#   - the newest run of its release workflow (triggered by the release itself)
#     ran on that commit and concluded with success, and in belfry-operator
#     all molecule and upgrade test jobs of that run succeeded.
# The newest qualifying release candidate is used. Everything is read through
# the GitHub API and printed. If anything cannot be determined the answer is
# "not equivalent", which means that all tests run.
#
# Output: a report on stdout; in $GITHUB_OUTPUT (if set) `equivalent=true|false`
# and `rc_tag=<tag>` (empty if not equivalent); the report is also appended to
# $GITHUB_STEP_SUMMARY (if set). Exit status 0, also when not equivalent.
# Needs: gh, jq.

set -uo pipefail

ORG=${ORG:-belfry-project}
REPOS=(belfry-ee belfry belfry-operator helm-charts)
declare -A final_sha=()

version=${1:-}
shift || true
while [ $# -gt 0 ]; do
  case "$1" in
    --sha) final_sha[${2%%=*}]=${2#*=}; shift ;;
    *) echo "unknown argument $1" >&2; exit 2 ;;
  esac
  shift
done

report=""
say() { report+="$*"$'\n'; printf '%s\n' "$*"; }

finish() { # finish <true|false> <rc tag>
  local equivalent=$1 rc=${2:-}
  if [ "$equivalent" = true ]; then
    say "Result: equivalent to ${rc}: the tests of ${rc} are valid for ${version} if the packages in the images are the same too."
  else
    say "Result: no equivalent release candidate: all tests run."
  fi
  if [ -n "${GITHUB_OUTPUT:-}" ]; then
    { echo "equivalent=${equivalent}"; echo "rc_tag=${rc}"; } >> "$GITHUB_OUTPUT"
  fi
  if [ -n "${GITHUB_STEP_SUMMARY:-}" ]; then
    { echo "### Release candidate check for ${version}"; echo '```'; printf '%s' "$report"; echo '```'; } >> "$GITHUB_STEP_SUMMARY"
  fi
  exit 0
}

[[ "$version" =~ ^[0-9]+\.[0-9]+\.[0-9]+$ ]] || { say "${version:-<none>} is not a final release: all tests run."; finish false; }

say "Release ${version}: looking for a release candidate at the same commits in ${REPOS[*]}"

sha_of_tag() { gh api "repos/${ORG}/$1/commits/refs/tags/$2" --jq .sha 2> /dev/null; }

for repo in "${REPOS[@]}"; do
  if [ -z "${final_sha[$repo]:-}" ]; then
    final_sha[$repo]=$(sha_of_tag "$repo" "$version") || final_sha[$repo]=""
  fi
  if [ -z "${final_sha[$repo]}" ]; then
    say "  ${repo}: no tag ${version} and no commit given: cannot compare"
    finish false
  fi
  say "  ${repo}: ${version} is ${final_sha[$repo]:0:12}"
done

rcs=$(gh api "repos/${ORG}/belfry-operator/git/matching-refs/tags/${version}-rc." --jq '.[].ref' 2> /dev/null \
  | sed 's|^refs/tags/||' | grep -E "^${version//./\\.}-rc\.[0-9]+$" | sort -t. -k4 -n -r) || rcs=""
if [ -z "$rcs" ]; then
  say "  no release candidate tags ${version}-rc.N in belfry-operator"
  finish false
fi

# release_run_ok <repo> <rc> <sha>: the release workflow of the rc succeeded on <sha>
release_run_ok() {
  local repo=$1 rc=$2 sha=$3 run
  run=$(gh run list -R "${ORG}/${repo}" --workflow release.yml --event release --limit 50 \
    --json databaseId,headBranch,headSha,conclusion,status,createdAt 2> /dev/null \
    | jq -r --arg rc "$rc" '[.[] | select(.headBranch == $rc)] | sort_by(.createdAt) | reverse | .[0] // empty | "\(.databaseId) \(.headSha) \(.status) \(.conclusion)"') || run=""
  if [ -z "$run" ]; then say "    ${repo}: no release workflow run for ${rc} (started by the release)"; return 1; fi
  read -r id run_sha status conclusion <<< "$run"
  if [ "$status" != completed ] || [ "$conclusion" != success ]; then
    say "    ${repo}: release workflow run ${id} of ${rc}: ${status}/${conclusion:-none}, not success"; return 1
  fi
  if [ "$run_sha" != "$sha" ]; then
    say "    ${repo}: release workflow run ${id} of ${rc} ran on ${run_sha:0:12}, not ${sha:0:12}"; return 1
  fi
  if [ "$repo" = belfry-operator ]; then
    # every test job must have run and succeeded
    local jobs
    jobs=$(gh run view "$id" -R "${ORG}/${repo}" --json jobs --jq '[.jobs[] | select(.name | test("^(molecule|upgrade-test)")) | .conclusion] | "\(length) \(map(select(. == "success")) | length)"' 2> /dev/null) || jobs=""
    read -r total passed <<< "$jobs"
    if [ -z "$total" ] || [ "$total" -lt 3 ] || [ "$total" != "$passed" ]; then
      say "    ${repo}: run ${id} of ${rc}: the test jobs did not all succeed (${passed:-?} of ${total:-?})"; return 1
    fi
    say "    ${repo}: run ${id} of ${rc} on ${sha:0:12}: success, ${total} test jobs succeeded"
  else
    say "    ${repo}: run ${id} of ${rc} on ${sha:0:12}: success"
  fi
}

for rc in $rcs; do
  say "  ${rc}:"
  ok=true
  for repo in "${REPOS[@]}"; do
    rc_sha=$(sha_of_tag "$repo" "$rc") || rc_sha=""
    if [ -z "$rc_sha" ]; then say "    ${repo}: no tag ${rc}"; ok=false; break; fi
    if [ "$rc_sha" != "${final_sha[$repo]}" ]; then
      say "    ${repo}: ${rc} is ${rc_sha:0:12}, ${version} is ${final_sha[$repo]:0:12}: different commit"; ok=false; break
    fi
    pre=$(gh release view "$rc" -R "${ORG}/${repo}" --json isPrerelease,isDraft --jq '"\(.isPrerelease) \(.isDraft)"' 2> /dev/null) || pre=""
    if [ "$pre" != "true false" ]; then say "    ${repo}: the release ${rc} is not a published pre-release"; ok=false; break; fi
    release_run_ok "$repo" "$rc" "$rc_sha" || { ok=false; break; }
  done
  if $ok; then finish true "$rc"; fi
done
finish false
