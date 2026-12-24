"""Compare the high and critical npm audit advisories of a pull request with its base.

Usage: npm_audit_diff.py AUDIT_PR.json AUDIT_BASE.json (npm audit --json output).
ALLOWFILE (environment) is a YAML file with a list "advisories" of entries with
id (GHSA id or advisory URL), statement and expired_at. Fails on a new
advisory (advisory + package) that is not allowed, or on an invalid or
expired allow list entry. Writes the new and removed advisories to the job summary.
"""

import datetime
import json
import os
import sys

import yaml

SEVERITIES = {'high', 'critical'}


def advisories(path):
    with open(path) as f:
        report = json.load(f)
    if 'error' in report:
        sys.exit(f'npm audit failed for {path}: {report["error"]}')
    found = {}
    for vuln in (report.get('vulnerabilities') or {}).values():
        for via in vuln.get('via') or []:
            if isinstance(via, dict) and via.get('severity') in SEVERITIES:
                ghsa = (via.get('url') or '').rstrip('/').rsplit('/', 1)[-1] or str(via.get('source'))
                found.setdefault((ghsa, via['name']), via)
    return found


def load_allowlist(path):
    if not path or not os.path.exists(path):
        return set(), []
    with open(path) as f:
        data = yaml.safe_load(f) or {}
    today = datetime.datetime.now(datetime.UTC).date()
    allowed, problems = set(), []
    for entry in data.get('advisories') or []:
        name = str(entry.get('id'))
        if not str(entry.get('statement') or '').strip():
            problems.append(f'{name}: no statement (reason)')
        expires = entry.get('expired_at')
        try:
            expires = datetime.date.fromisoformat(str(expires)[:10])
        except ValueError:
            problems.append(f'{name}: expired_at {expires!r} is missing or not a date')
            continue
        if expires <= today:
            problems.append(f'{name}: expired on {expires}; review it, then remove it or set a new expired_at')
            continue
        allowed.add(name.rstrip('/').rsplit('/', 1)[-1])
    return allowed, problems


def table(found, keys):
    rows = ['| Severity | Advisory | Package | Vulnerable versions | Title |', '| --- | --- | --- | --- | --- |']
    for key in sorted(keys):
        v = found[key]
        rows.append(f'| {v["severity"]} | [{key[0]}]({v.get("url", "")}) | `{key[1]}` | `{v.get("range", "")}` | {v.get("title", "")} |')
    return '\n'.join(rows)


def main():
    pr, base = advisories(sys.argv[1]), advisories(sys.argv[2])
    allowfile = os.environ.get('ALLOWFILE', '')
    allowed, problems = load_allowlist(allowfile)
    added = {k for k in pr.keys() - base.keys() if k[0] not in allowed}
    removed = base.keys() - pr.keys()
    lines = ['## High and critical npm audit advisories compared with the base branch', '']
    lines.append(f'{len(pr)} in this pull request, {len(base)} in the base, by advisory and package.')
    lines.append('')
    if added:
        lines += [f'### New ({len(added)})', '', table(pr, added), '']
        lines.append(f'Update the package. If the advisory is accepted, add it to `{allowfile}` with a `statement` and an `expired_at` review date.')
        lines.append('')
    else:
        lines += ['No new advisories.', '']
    if removed:
        lines += [f'### Removed ({len(removed)})', '', table(base, removed), '']
    if problems:
        lines += [f'### Allow list `{allowfile}`', '', *[f'- {p}' for p in problems], '']
    text = '\n'.join(lines) + '\n'
    print(text)
    if os.environ.get('GITHUB_STEP_SUMMARY'):
        with open(os.environ['GITHUB_STEP_SUMMARY'], 'a') as f:
            f.write(text)
    for p in problems:
        print(f'::error::{allowfile}: {p}')
    if added:
        print(f'::error::{len(added)} high/critical npm audit advisories that the base does not have (see the job summary)')
    if added or problems:
        sys.exit(1)


if __name__ == '__main__':
    main()
