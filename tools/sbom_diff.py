#!/usr/bin/env python3
"""Compare the package lists (SPDX SBOMs) of a release candidate and a final image.

    sbom_diff.py <rc.spdx.json> <final.spdx.json> --rc <rc version> --final <final version> [--name <image>]

Only the packages are compared (type, name and version, from the purl or the
SPDX id); dates, ids, file lists, licences and the image digest are not. A
version that is the version of the release (``1.3.3-rc.2`` or its PEP 440 form
``1.3.3rc2`` on one side, ``1.3.3`` on the other) counts as the same version,
so packages that carry the release version (awx, awxkit, the collection) do
not count as a difference. Everything else that differs is printed.

Exit status: 0 if the package lists are the same, 1 if they differ, 2 on an
error (a file that cannot be read has no packages to compare).
"""
import argparse
import json
import sys
from collections import Counter


def py_version(version):
    return version.replace('-rc.', 'rc')


def load_packages(path, releases):
    """The packages of an SPDX document as a Counter of (type, name, version)."""
    with open(path) as handle:
        document = json.load(handle)
    packages = document.get('packages')
    if not packages:
        raise ValueError(f'{path} has no packages')
    result = Counter()
    for package in packages:
        spdx_id = package.get('SPDXID', '')
        if 'DocumentRoot' in spdx_id:
            continue  # the image itself: its "version" is the digest
        kind = 'unknown'
        for ref in package.get('externalRefs', []):
            if ref.get('referenceType') == 'purl':
                kind = ref['referenceLocator'].split(':', 1)[-1].split('/', 1)[0]
                break
        else:
            parts = spdx_id.split('-')
            if len(parts) > 2:
                kind = parts[2]
        version = package.get('versionInfo', '')
        if version in releases:
            version = '<release version>'
        result[(kind, package.get('name', ''), version)] += 1
    return result


def compare(rc_path, final_path, rc_version, final_version):
    """Returns (only in the rc, only in the final) as sorted lists of tuples."""
    releases = {rc_version, py_version(rc_version), final_version, py_version(final_version)}
    rc = load_packages(rc_path, releases)
    final = load_packages(final_path, releases)
    return sorted((rc - final).elements()), sorted((final - rc).elements()), sum(final.values())


def main(argv=None):
    parser = argparse.ArgumentParser(description=__doc__.split('\n')[0])
    parser.add_argument('rc_sbom')
    parser.add_argument('final_sbom')
    parser.add_argument('--rc', required=True, help='version of the release candidate, e.g. 1.3.3-rc.2')
    parser.add_argument('--final', required=True, help='version of the final release, e.g. 1.3.3')
    parser.add_argument('--name', default='image')
    args = parser.parse_args(argv)
    try:
        only_rc, only_final, total = compare(args.rc_sbom, args.final_sbom, args.rc, args.final)
    except (OSError, ValueError, KeyError) as error:
        print(f'{args.name}: cannot compare the SBOMs: {error}')
        return 2
    if not only_rc and not only_final:
        print(f'{args.name}: the {total} packages are the same in {args.rc} and {args.final} (apart from the release version)')
        return 0
    print(f'{args.name}: the packages differ between {args.rc} and {args.final} ({len(only_rc)} only in {args.rc}, {len(only_final)} only in {args.final}):')
    for label, packages in ((args.rc, only_rc), (args.final, only_final)):
        for kind, name, version in packages[:100]:
            print(f'  only in {label}: {kind} {name} {version}')
        if len(packages) > 100:
            print(f'  ... and {len(packages) - 100} more only in {label}')
    return 1


if __name__ == '__main__':
    sys.exit(main())
