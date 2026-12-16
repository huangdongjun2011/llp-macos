import hashlib
import json
import os
from pathlib import Path
import shutil
import subprocess
import tempfile
import unittest


SCRIPT = Path(__file__).resolve().parents[1] / 'publish-verified-release.sh'
PACKAGE = 'LLP-1.2.3.dmg'
COMMIT = 'a' * 40
URL = 'https://github.com/owner/llp/releases/tag/v1.2.3'


@unittest.skipUnless(shutil.which('jq') and shutil.which('sha256sum'), 'requires jq and sha256sum')
class PublishTests(unittest.TestCase):
    def setUp(self):
        temporary = tempfile.TemporaryDirectory()
        self.addCleanup(temporary.cleanup)
        self.root = Path(temporary.name)
        self.env = dict(os.environ, PATH=f'{self.root}:{os.environ["PATH"]}', RUNNER_TEMP=str(self.root),
                        GITHUB_OUTPUT=str(self.root / 'output'), GITHUB_STEP_SUMMARY=str(self.root / 'summary'),
                        GH_REPO='owner/llp', TASK_ID='LLP_task', VERSION='1.2.3', COMMIT_SHA=COMMIT,
                        PACKAGE_RUN_ID='10', RELEASE_RUN_ID='20', VERIFY_RELEASE_RUN_ID='30')
        installer = b'verified installer'
        digest = hashlib.sha256(installer).hexdigest()
        checksum = f'{digest}  {PACKAGE}\n'.encode()
        (self.root / 'asset-101').write_bytes(installer)
        (self.root / 'asset-102').write_bytes(checksum)
        assets = [
            {'id': 101, 'name': PACKAGE, 'size': len(installer)},
            {'id': 102, 'name': PACKAGE + '.sha256', 'size': len(checksum)},
        ]
        self.release = dict(id=77, tag_name='v1.2.3', draft=True, html_url=URL, published_at=None,
                            assets=[dict(asset, state='uploaded') for asset in assets])
        self.receipt = dict(repository='owner/llp', task_id='LLP_task', version='1.2.3', tag='v1.2.3',
                            commit_sha=COMMIT, package_run_id='10', release_run_id='20',
                            verify_release_run_id='30', run_attempt='2', release_id=77, assets=assets,
                            package_sha256=digest, sidecar_sha256=hashlib.sha256(checksum).hexdigest())
        self.write_executable('git', """#!/usr/bin/env bash
if [[ "$*" == *'rev-parse'* ]]; then echo "${TAG_COMMIT:-$COMMIT_SHA}"; fi
""")
        self.write_executable('gh', """#!/usr/bin/env python3
import json, os, pathlib, shutil, sys
root = pathlib.Path(os.environ['RUNNER_TEMP'])
args = sys.argv[1:]
release_file = root / 'release.json'
release = json.loads(release_file.read_text())
if args[:2] == ['run', 'download']:
    assert args[2:5] == ['30', '--name', 'llp-verified-release-2'], args
    shutil.copyfile(root / 'receipt.json', pathlib.Path(args[6]) / 'verified-release.json')
elif args[:3] == ['api', '--method', 'PATCH']:
    assert args[3:] == ['repos/owner/llp/releases/77', '-F', 'draft=false'], args
    (root / 'patch').touch()
    release.update(draft=False, published_at='2026-12-16T00:00:00Z')
    release_file.write_text(json.dumps(release))
elif args[0] == 'api':
    endpoint = args[3] if args[1:3] == ['--paginate', '--slurp'] else args[1]
    assert endpoint.startswith('repos/owner/llp/'), args
    if '/actions/runs/' in endpoint:
        verify = endpoint.endswith('/30')
        workflow = 'verify-release' if verify else 'release'
        print(json.dumps(dict(status='completed', path=f'.github/workflows/{workflow}.yml',
                              event='workflow_dispatch', run_attempt=2,
                              conclusion=os.environ.get('VERIFY_RESULT', 'success') if verify else 'success')))
    elif '/releases/assets/' in endpoint:
        sys.stdout.buffer.write((root / ('asset-' + endpoint.rsplit('/', 1)[-1])).read_bytes())
    elif endpoint.endswith('/releases?per_page=100'):
        print(json.dumps([[release]] if release else [[]]))
    elif endpoint.endswith('/releases/77'):
        print(json.dumps(release))
    else:
        raise SystemExit(f'unexpected request {args}')
else:
    raise SystemExit(f'unexpected request {args}')
""")

    def write_executable(self, name, content):
        path = self.root / name
        path.write_text(content)
        path.chmod(0o755)

    def run_publish(self):
        (self.root / 'release.json').write_text(json.dumps(self.release))
        (self.root / 'receipt.json').write_text(json.dumps(self.receipt))
        return subprocess.run(['bash', SCRIPT], env=self.env, capture_output=True, text=True)

    def assert_rejected(self, message):
        result = self.run_publish()
        self.assertNotEqual(result.returncode, 0, result.stdout)
        self.assertIn(message, result.stderr)
        self.assertFalse((self.root / 'patch').exists())

    def test_publishes_verified_draft(self):
        result = self.run_publish()
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertTrue((self.root / 'patch').exists())
        self.assertEqual((self.root / 'output').read_text(), f'release_url={URL}\n')

    def test_already_published_is_success_without_patch(self):
        self.release.update(draft=False, published_at='2026-12-16T00:00:00Z')
        result = self.run_publish()
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertFalse((self.root / 'patch').exists())

    def test_failed_verification_is_rejected(self):
        self.env['VERIFY_RESULT'] = 'failure'
        self.assert_rejected('verify-release run 30 is missing or did not succeed')

    def test_missing_release_is_rejected(self):
        self.release = {}
        self.assert_rejected('Release for v1.2.3 was not found')

    def test_wrong_release_id_is_rejected(self):
        self.receipt['release_id'] = 78
        self.assert_rejected('Release ID, tag or draft state differs')

    def test_wrong_version_is_rejected(self):
        self.receipt['version'] = '9.0.0'
        self.assert_rejected('Verification record does not match')

    def test_replaced_asset_is_rejected(self):
        self.release['assets'][0]['id'] = 999
        self.assert_rejected('Release assets differ')

    def test_changed_asset_bytes_are_rejected(self):
        (self.root / 'asset-101').write_bytes(b'changed installer!')
        self.assert_rejected('SHA-256 differs from verify-release')

    def test_moved_tag_is_rejected(self):
        self.env['TAG_COMMIT'] = 'b' * 40
        self.assert_rejected('Tag v1.2.3 points to')


if __name__ == '__main__':
    unittest.main()
