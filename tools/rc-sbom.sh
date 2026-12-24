#!/usr/bin/env bash
# Compare the packages in the images of a final release with those of its
# release candidate (the SBOMs attached to the releases), for belfry-ee, belfry
# and belfry-operator, and decide whether the tests of the candidate still
# apply.
#
#   tools/rc-sbom.sh 1.3.3 1.3.3-rc.2 belfry-operator-final.spdx.json
#
# The SBOM of the final belfry-operator image is a file (the operator release is
# still running); those of belfry-ee and belfry are downloaded from their final
# releases. The difference is printed (see sbom_diff.py). Anything but "the
# same packages" (a difference, a missing SBOM, an error) means that the tests
# have to run.
#
# Output: in $GITHUB_OUTPUT (if set) `skip_tests=true|false`; the report is
# appended to $GITHUB_STEP_SUMMARY (if set). Exit status 0 in both cases.
# Needs: gh, python3.

set -uo pipefail

ORG=${ORG:-belfry-project}
here=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
version=${1:?usage: rc-sbom.sh <version> <rc tag> <operator SBOM of the final image>}
rc=${2:?usage: rc-sbom.sh <version> <rc tag> <operator SBOM of the final image>}
operator_final=${3:?usage: rc-sbom.sh <version> <rc tag> <operator SBOM of the final image>}

dir=$(mktemp -d)
trap 'rm -rf "$dir"' EXIT
report=""
same=true

for image in belfry-ee belfry belfry-operator; do
  if [ "$image" = belfry-operator ]; then
    final_file=$operator_final
  else
    final_file="${dir}/${image}-final.spdx.json"
    if ! gh release download "$version" -R "${ORG}/${image}" -p "${image}-${version}.spdx.json" -O "$final_file" --clobber 2> /dev/null; then
      line="${image}: no SBOM in release ${version}"; echo "$line"; report+="$line"$'\n'; same=false; continue
    fi
  fi
  rc_file="${dir}/${image}-rc.spdx.json"
  if ! gh release download "$rc" -R "${ORG}/${image}" -p "${image}-${rc}.spdx.json" -O "$rc_file" --clobber 2> /dev/null; then
    line="${image}: no SBOM in release ${rc}"; echo "$line"; report+="$line"$'\n'; same=false; continue
  fi
  out=$(python3 -I "${here}/sbom_diff.py" "$rc_file" "$final_file" --rc "$rc" --final "$version" --name "$image")
  status=$?
  echo "$out"; report+="$out"$'\n'
  [ "$status" -eq 0 ] || same=false
done

if $same; then
  line="Result: the packages in all three images are the same as in ${rc} except for the version: the tests of ${rc} apply, molecule and the upgrade test are skipped."
  skip=true
else
  line="Result: the packages differ from ${rc} (or could not be compared): all tests run."
  skip=false
fi
echo "$line"; report+="$line"$'\n'
[ -z "${GITHUB_OUTPUT:-}" ] || echo "skip_tests=${skip}" >> "$GITHUB_OUTPUT"
if [ -n "${GITHUB_STEP_SUMMARY:-}" ]; then
  { echo "### Packages in the images of ${version} compared with ${rc}"; echo '```'; printf '%s' "$report"; echo '```'; } >> "$GITHUB_STEP_SUMMARY"
fi
exit 0
