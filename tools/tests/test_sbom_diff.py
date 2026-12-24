import json
import os
import sys
import tempfile
import unittest

sys.path.insert(0, os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
import sbom_diff  # noqa: E402


def sbom(*packages):
    pkgs = [{'SPDXID': 'SPDXRef-DocumentRoot-Image-x', 'name': 'ghcr.io/x', 'versionInfo': 'sha256:abc'}]
    for kind, name, version in packages:
        pkgs.append({'SPDXID': f'SPDXRef-Package-{kind}-{name}-1', 'name': name, 'versionInfo': version,
                     'externalRefs': [{'referenceType': 'purl', 'referenceLocator': f'pkg:{kind}/{name}@{version}'}]})
    return {'packages': pkgs}


class Compare(unittest.TestCase):
    def run_compare(self, rc, final):
        with tempfile.TemporaryDirectory() as tmp:
            paths = []
            for name, doc in (('rc', rc), ('final', final)):
                path = os.path.join(tmp, name + '.json')
                with open(path, 'w') as handle:
                    json.dump(doc, handle)
                paths.append(path)
            return sbom_diff.compare(*paths, '1.3.3-rc.2', '1.3.3')

    def test_release_version_is_not_a_difference(self):
        rc = sbom(('pypi', 'awx', '1.3.3rc2'), ('collection', 'awx.awx', '1.3.3-rc.2'), ('rpm', 'bash', '5.1'))
        final = sbom(('pypi', 'awx', '1.3.3'), ('collection', 'awx.awx', '1.3.3'), ('rpm', 'bash', '5.1'))
        only_rc, only_final, _ = self.run_compare(rc, final)
        self.assertEqual((only_rc, only_final), ([], []))

    def test_changed_package_is_a_difference(self):
        rc = sbom(('rpm', 'bash', '5.1'), ('pypi', 'awx', '1.3.3rc2'))
        final = sbom(('rpm', 'bash', '5.2'), ('pypi', 'awx', '1.3.3'))
        only_rc, only_final, _ = self.run_compare(rc, final)
        self.assertEqual(only_rc, [('rpm', 'bash', '5.1')])
        self.assertEqual(only_final, [('rpm', 'bash', '5.2')])

    def test_added_and_removed_packages(self):
        only_rc, only_final, _ = self.run_compare(sbom(('rpm', 'a', '1')), sbom(('rpm', 'a', '1'), ('rpm', 'b', '1')))
        self.assertEqual((only_rc, only_final), ([], [('rpm', 'b', '1')]))

    def test_duplicates_count(self):
        only_rc, only_final, _ = self.run_compare(sbom(('rpm', 'a', '1')), sbom(('rpm', 'a', '1'), ('rpm', 'a', '1')))
        self.assertEqual(only_final, [('rpm', 'a', '1')])

    def test_image_digest_is_ignored(self):
        rc, final = sbom(('rpm', 'a', '1')), sbom(('rpm', 'a', '1'))
        final['packages'][0]['versionInfo'] = 'sha256:other'
        self.assertEqual(self.run_compare(rc, final)[:2], ([], []))

    def test_empty_sbom_is_an_error(self):
        with self.assertRaises(ValueError):
            self.run_compare({'packages': []}, sbom(('rpm', 'a', '1')))


if __name__ == '__main__':
    unittest.main()
