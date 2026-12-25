#!/usr/bin/env bash
# Tests for tools/release.sh (run_stage, resume hints) and tools/rc-commits.sh
# with a fake `gh`. Run: tools/tests/test_release.sh
# shellcheck disable=SC2319 # check "..." $? deliberately reports the status of the test before it
set -uo pipefail
tests_dir=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
tools=$(dirname "$tests_dir")
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
pass=0; failed=0
check() { # check <description> <condition exit status>
  if [ "$2" -eq 0 ]; then pass=$((pass + 1)); echo "ok   $1"; else failed=$((failed + 1)); echo "FAIL $1"; fi
}

# ---- run_stage: parallel start, failure handling, resume hint -----------------
# shellcheck source=../release.sh
source "$tools/release.sh"
set +e +u
# shellcheck disable=SC2034
POLL_INTERVAL=0.1
# shellcheck disable=SC2034
version=1.3.3; dry_run=false

release_repo() { # fake: records start/end times; behaviour from $work/behave.<repo>
  echo "start $1 $(date +%s.%N)" >> "$work/events"
  local sleep_for=0 result=0
  # shellcheck disable=SC1090
  [ -f "$work/behave.$1" ] && source "$work/behave.$1"
  sleep "$sleep_for"
  echo "end $1 $(date +%s.%N) $result" >> "$work/events"
  echo "doing $1"
  return "$result"
}

: > "$work/events"; echo 'sleep_for=1' > "$work/behave.belfry-ee"; echo 'sleep_for=1' > "$work/behave.belfry"
start=$(date +%s.%N)
out=$(run_stage belfry-ee belfry 2>&1); rc=$?
elapsed=$(awk -v a="$start" -v b="$(date +%s.%N)" 'BEGIN {print b - a}')
check "both succeed, status 0" "$rc"
check "run at the same time (about 1 s, not 2)" "$(awk -v e="$elapsed" 'BEGIN {print e < 1.8 ? 0 : 1}')"
echo "$out" | grep -q '^\[belfry-ee\] doing belfry-ee' ; check "output is prefixed with the repository" $?
echo "$out" | grep -q '^\[belfry   \] doing belfry'; check "prefixes are aligned" $?

: > "$work/events"; echo 'result=1' > "$work/behave.belfry-ee"; echo 'sleep_for=5' > "$work/behave.belfry"
out=$(run_stage belfry-ee belfry 2>&1); rc=$?
[ "$rc" -ne 0 ]; check "a failure returns non-zero" $?
echo "$out" | grep -q 'tools/release.sh 1.3.3 --from belfry-ee'; check "tells how to resume with --from" $?
echo "$out" | grep -q 'belfry was still running'; check "says the other workflow is not cancelled" $?
grep -q '^end belfry ' "$work/events"; check "the other repository is no longer watched" $((1 - $?))

dry_run=true
out=$(run_stage belfry-ee belfry 2>&1)
echo "$out" | grep -q 'tools/release.sh --dry-run --from belfry-ee'; check "dry run resume hint" $?
# shellcheck disable=SC2034
dry_run=false

# ---- rc-commits.sh with a fake gh ---------------------------------------------
mkdir -p "$work/bin" "$work/fx"
cat > "$work/bin/gh" <<'GH'
#!/usr/bin/env bash
# fake gh: answers from files in $FX; applies --jq with jq
fx=$FX
jqarg=""; args=("$@")
for ((i = 0; i < ${#args[@]}; i++)); do [ "${args[$i]}" = --jq ] && jqarg=${args[$((i + 1))]}; done
emit() { if [ -n "$jqarg" ]; then jq -r "$jqarg" <<< "$1"; else echo "$1"; fi; }
case "$1 $2" in
  "api repos/"*)
    path=$2
    case "$path" in
      */commits/refs/tags/*) f="$fx/sha.$(echo "$path" | sed -E 's|repos/[^/]+/([^/]+)/commits/refs/tags/(.*)|\1.\2|')"
        [ -f "$f" ] || exit 1; sha=$(cat "$f"); emit "{\"sha\":\"$sha\"}" ;;
      */git/matching-refs/*) emit "$(jq -Rn '[inputs | {ref: .}]' < "$fx/rcrefs")" ;;
      *) exit 1 ;;
    esac ;;
  "release view")
    f="$fx/release.$(echo "${args[*]}" | sed -E 's|release view ([^ ]+) -R [^/]+/([^ ]+).*|\2.\1|')"
    [ -f "$f" ] || exit 1; emit "$(cat "$f")" ;;
  "run list")
    repo=$(echo "${args[*]}" | sed -E 's|.* -R [^/]+/([^ ]+).*|\1|'); f="$fx/runs.$repo"
    [ -f "$f" ] || { echo '[]'; exit 0; }
    emit "$(cat "$f")" ;;
  "run view")
    emit "$(cat "$fx/jobs")" ;;
  *) echo "fake gh: unexpected $*" >&2; exit 1 ;;
esac
GH
chmod +x "$work/bin/gh"
fx=$work/fx
setup_good() { # setup_good <rc tag>: everything matches
  rm -rf "${fx:?}"/*
  local rc=$1 repo
  printf 'refs/tags/%s\n' 1.3.3-rc.1 "$rc" > "$fx/rcrefs"
  for repo in belfry-ee belfry belfry-operator helm-charts; do
    echo "sha-$repo" > "$fx/sha.$repo.1.3.3"; echo "sha-$repo" > "$fx/sha.$repo.$rc"
    echo '{"isPrerelease":true,"isDraft":false}' > "$fx/release.$repo.$rc"
    echo "[{\"databaseId\":7,\"headBranch\":\"$rc\",\"headSha\":\"sha-$repo\",\"conclusion\":\"success\",\"status\":\"completed\",\"createdAt\":\"2026-01-01T00:00:00Z\"}]" > "$fx/runs.$repo"
  done
  echo '{"jobs":[{"name":"molecule a","conclusion":"success"},{"name":"molecule b","conclusion":"success"},{"name":"upgrade-test / upgrade (x)","conclusion":"success"},{"name":"upgrade-test / upgrade (y)","conclusion":"success"},{"name":"publish","conclusion":"success"}]}' > "$fx/jobs"
}
run_rc() { # run_rc [args]: prints the outputs
  : > "$work/out"
  PATH="$work/bin:$PATH" FX="$fx" GITHUB_OUTPUT="$work/out" "$tools/rc-commits.sh" 1.3.3 "$@" > "$work/report" 2>&1
}
setup_good 1.3.3-rc.2; run_rc
grep -qx 'equivalent=true' "$work/out" && grep -qx 'rc_tag=1.3.3-rc.2' "$work/out"; check "same commits, successful runs: equivalent, newest rc" $?

setup_good 1.3.3-rc.2; echo other > "$fx/sha.belfry.1.3.3-rc.2"; run_rc
grep -qx 'equivalent=false' "$work/out"; check "one repo at another commit: not equivalent" $?
grep -q 'different commit' "$work/report"; check "the report names the difference" $?

setup_good 1.3.3-rc.2; sed -i 's/success"/failure"/' "$fx/runs.helm-charts"; run_rc
grep -qx 'equivalent=false' "$work/out"; check "a failed release workflow: not equivalent" $?

setup_good 1.3.3-rc.2; sed -i 's/"conclusion":"success"},{"name":"upgrade-test \/ upgrade (y)"/"conclusion":"skipped"},{"name":"upgrade-test \/ upgrade (y)"/' "$fx/jobs"; run_rc
grep -qx 'equivalent=false' "$work/out"; check "a test job that did not succeed: not equivalent" $?

setup_good 1.3.3-rc.2; rm "$fx/sha.helm-charts.1.3.3"; run_rc
grep -qx 'equivalent=false' "$work/out"; check "final tag missing and no commit given: not equivalent" $?
run_rc --sha helm-charts=sha-helm-charts
grep -qx 'equivalent=true' "$work/out"; check "final tag missing but --sha equal to the rc commit: equivalent" $?
run_rc --sha helm-charts=moved
grep -qx 'equivalent=false' "$work/out"; check "--sha at another commit: not equivalent" $?

setup_good 1.3.3-rc.2; echo '{"isPrerelease":false,"isDraft":false}' > "$fx/release.belfry-ee.1.3.3-rc.2"
printf 'refs/tags/1.3.3-rc.2\n' > "$fx/rcrefs"; run_rc
grep -qx 'equivalent=false' "$work/out"; check "release is not a pre-release: not equivalent" $?

setup_good 1.3.3-rc.2; : > "$fx/rcrefs"; run_rc
grep -qx 'equivalent=false' "$work/out"; check "no release candidate: not equivalent" $?

: > "$work/out"; PATH="$work/bin:$PATH" FX="$fx" GITHUB_OUTPUT="$work/out" "$tools/rc-commits.sh" 1.3.3-rc.3 > /dev/null
grep -qx 'equivalent=false' "$work/out"; check "a release candidate never skips tests" $?

# older rc with matching commits is used when the newest does not match
setup_good 1.3.3-rc.1; printf 'refs/tags/1.3.3-rc.1\nrefs/tags/1.3.3-rc.2\n' > "$fx/rcrefs"; echo moved > "$fx/sha.belfry.1.3.3-rc.2"
for repo in belfry-ee belfry belfry-operator helm-charts; do echo '{"isPrerelease":true,"isDraft":false}' > "$fx/release.$repo.1.3.3-rc.2"; done
run_rc
grep -qx 'rc_tag=1.3.3-rc.1' "$work/out"; check "falls back to an older matching rc" $?


# ---- poll_conclusion: a call that never returns, errors, progress, limit ----------
mkdir -p "$work/pbin"
cat > "$work/pbin/gh" <<'GH'
#!/usr/bin/env bash
n=$(cat "$FX/n" 2> /dev/null || echo 0); echo $((n + 1)) > "$FX/n"
case $(sed -n "$((n + 1))p" "$FX/script") in
  hang) sleep 60 ;;
  error) echo "network error" >&2; exit 1 ;;
  running) echo "in_progress " ;;
  done) echo "completed success" ;;
  *) echo "in_progress " ;;
esac
GH
chmod +x "$work/pbin/gh"
fx=$work/pfx; mkdir -p "$fx"
poll() { rm -f "$fx/n"; printf '%s\n' "$@" > "$fx/script"; PATH="$work/pbin:$PATH" FX="$fx" poll_conclusion belfry-ee 7 2> "$work/poll.err"; }
export CALL_TIMEOUT=1 WATCH_INTERVAL=0.1 PROGRESS_INTERVAL=1 RUN_TIMEOUT=30
start=$SECONDS
res=$(poll hang error running "done")
[ "$res" = success ]; check "a call that never returns is cut off, errors retried, success reported" $?
[ $((SECONDS - start)) -lt 10 ]; check "...within seconds, not hanging" $?
res=$(poll running running running running running "done"); 
[ "$res" = success ]; check "polls until completed" $?
export RUN_TIMEOUT=2
poll running running running running running running running running running running running running running running running running running running running running running running running running running > /dev/null; rc=$?
[ "$rc" -eq 1 ]; check "gives up after RUN_TIMEOUT" $?
grep -q 'run 7 is in_progress after' "$work/poll.err"; check "prints progress lines" $?

# ---- verify_attested_asset: download an asset and check its attestation ---------
mkdir -p "$work/vbin" "$work/vfx"
cat > "$work/vbin/gh" <<'GH'
#!/usr/bin/env bash
# fake gh: "release download" writes the asset, "attestation verify" succeeds when FAKE_ATTEST=ok
case "$1 $2" in
  "release download")
    for ((i = 1; i <= $#; i++)); do
      case "${!i}" in -D) j=$((i + 1)); dir=${!j} ;; -p) j=$((i + 1)); pat=${!j} ;; esac
    done
    [ "${FAKE_DOWNLOAD:-ok}" = ok ] || exit 1
    echo data > "$dir/$pat" ;;
  "attestation verify") echo "$*" > "$FX/verify.args"; [ "${FAKE_ATTEST:-}" = ok ] ;;
  *) echo "fake gh: unexpected $*" >&2; exit 1 ;;
esac
GH
chmod +x "$work/vbin/gh"
vfx=$work/vfx
out=$(PATH="$work/vbin:$PATH" FX="$vfx" FAKE_ATTEST=ok verify_attested_asset belfry-operator belfry-operator.yaml 2>&1)
echo "$out" | grep -q 'belfry-operator.yaml has a valid build provenance attestation'; check "an attested asset is reported ok" $?
grep -q -- '--repo belfry-project/belfry-operator --source-ref refs/tags/1.3.3' "$vfx/verify.args"; check "it is checked against the repository and the tag of the release" $?
grep -q '/belfry-operator.yaml ' "$vfx/verify.args"; check "the downloaded file is the one verified" $?
out=$(PATH="$work/vbin:$PATH" FX="$vfx" FAKE_ATTEST=no verify_attested_asset belfry-operator belfry-operator.yaml 2>&1)
echo "$out" | grep -q 'FAIL.*belfry-operator.yaml has no valid attestation'; check "an asset without a valid attestation fails" $?
out=$(PATH="$work/vbin:$PATH" FX="$vfx" FAKE_ATTEST=ok FAKE_DOWNLOAD=fail verify_attested_asset helm-charts belfry-operator-1.3.3.tgz 2>&1)
echo "$out" | grep -q 'FAIL'; check "an asset that cannot be downloaded fails" $?

# ---- sbom_diff.py ----------------------------------------------------------------
python3 -I "$tests_dir/test_sbom_diff.py" > "$work/py.out" 2>&1; check "sbom_diff unit tests" $?
[ -s "$work/py.out" ] && tail -3 "$work/py.out"

echo; echo "${pass} passed, ${failed} failed"
[ "$failed" -eq 0 ]
