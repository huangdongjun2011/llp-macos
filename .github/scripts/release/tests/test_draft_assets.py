import hashlib
import json
import os
from pathlib import Path
import shutil
import subprocess
import tempfile
import unittest


SCRIPT = Path(__file__).resolve().parents[1] / 'create-or-safely-resume-draft-release.sh'
DMG = 'LLP-0.0.1.dmg'
ZIP = 'LLP-0.0.1-macos.zip'
DIGEST = hashlib.sha256(b'dmg').hexdigest()


@unittest.skipUnless(shutil.which('jq') and shutil.which('shasum'), 'requires jq and shasum')
class DraftAssetsTests(unittest.TestCase):
    def setUp(self):
        directory = tempfile.TemporaryDirectory()
        self.addCleanup(directory.cleanup)
        self.root = Path(directory.name)
        self.package = self.root / DMG
        self.checksum = self.root / (DMG + '.sha256')
        self.package.write_bytes(b'dmg')
        self.checksum.write_text(f'{DIGEST}  {DMG}\n')
        self.release = dict(id=77, draft=True, tag_name='v0.0.1', assets=[],
                            html_url='https://example.test/release', upload_url='https://example.test/assets{?name}')
        self.add_asset(ZIP, b'old zip')
        self.add_asset(ZIP + '.sha256', b'old checksum')
        self.env = dict(os.environ, PATH=f'{self.root}:{os.environ["PATH"]}', RUNNER_TEMP=str(self.root),
                        GITHUB_OUTPUT=str(self.root / 'output'), GH_REPO='owner/llp', GH_TAG='v0.0.1',
                        VERSION='0.0.1', COMMIT_SHA='a' * 40, PACKAGE_ROOT=str(self.root),
                        PACKAGE_FILE=str(self.package), PACKAGE_SHA=DIGEST)
        gh = self.root / 'gh'
        gh.write_text("""#!/usr/bin/env python3
import json, os, pathlib, sys
from urllib.parse import parse_qs, urlsplit

root = pathlib.Path(os.environ['RUNNER_TEMP'])
state = root / 'release.json'
release = json.loads(state.read_text())
args = sys.argv[1:]
if args[:3] == ['api', '--paginate', '--slurp']:
    print(json.dumps([[release]]))
elif args == ['api', 'repos/owner/llp/releases/77']:
    print(json.dumps(release))
elif args[0] == 'api' and args[1].startswith('repos/owner/llp/releases/assets/'):
    asset_id = args[1].rsplit('/', 1)[-1]
    sys.stdout.buffer.write((root / ('asset-' + asset_id)).read_bytes())
else:
    assert args[0:2] == ['api', '--method']
    method, endpoint = args[2:4]
    assert release['draft'], 'mutation on a public release'
    if method == 'POST':
        name = parse_qs(urlsplit(endpoint).query)['name'][0]
        if name == os.environ.get('FAIL_UPLOAD'):
            raise SystemExit('simulated upload failure')
        assert all(asset['name'] != name for asset in release['assets'])
        data = pathlib.Path(args[5]).read_bytes()
        asset_id = 1 + max((asset['id'] for asset in release['assets']), default=0)
        (root / f'asset-{asset_id}').write_bytes(data)
        release['assets'].append(dict(id=asset_id, name=name, state='uploaded', size=len(data)))
    elif method == 'DELETE':
        asset_id = int(endpoint.rsplit('/', 1)[-1])
        asset = next(asset for asset in release['assets'] if asset['id'] == asset_id)
        name = asset['name']
        release['assets'].remove(asset)
    else:
        raise SystemExit(f'Unexpected API call: {args}')
    state.write_text(json.dumps(release))
    with (root / 'mutations').open('a') as log:
        log.write(f'{method} {name}\\n')
""")
        gh.chmod(0o755)

    def add_asset(self, name, data):
        asset_id = len(self.release['assets']) + 1
        self.release['assets'].append(dict(id=asset_id, name=name, state='uploaded', size=len(data)))
        (self.root / f'asset-{asset_id}').write_bytes(data)

    def run_release(self):
        (self.root / 'release.json').write_text(json.dumps(self.release))
        return subprocess.run(['bash', SCRIPT], env=self.env, capture_output=True, text=True)

    def mutations(self):
        path = self.root / 'mutations'
        return path.read_text().splitlines() if path.exists() else []

    def test_draft_migrates_after_both_dmg_assets_are_uploaded(self):
        result = self.run_release()
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertEqual(self.mutations(), [f'POST {DMG}', f'POST {DMG}.sha256',
                                           f'DELETE {ZIP}', f'DELETE {ZIP}.sha256'])

    def test_upload_failure_preserves_old_assets_and_retry_reuses_the_uploaded_dmg(self):
        self.env['FAIL_UPLOAD'] = DMG + '.sha256'
        result = self.run_release()
        self.assertNotEqual(result.returncode, 0)
        self.assertEqual(self.mutations(), [f'POST {DMG}'])
        self.release = json.loads((self.root / 'release.json').read_text())
        del self.env['FAIL_UPLOAD']
        result = self.run_release()
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertEqual(self.mutations(), [f'POST {DMG}', f'POST {DMG}.sha256',
                                           f'DELETE {ZIP}', f'DELETE {ZIP}.sha256'])

    def test_published_zip_assets_are_preserved(self):
        self.release['draft'] = False
        result = self.run_release()
        self.assertNotEqual(result.returncode, 0)
        self.assertIn('assets cannot be replaced', result.stderr)
        self.assertEqual(self.mutations(), [])

    def test_published_matching_dmg_is_a_read_only_success(self):
        self.release.update(draft=False, assets=[])
        self.add_asset(DMG, self.package.read_bytes())
        self.add_asset(DMG + '.sha256', self.checksum.read_bytes())
        result = self.run_release()
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertEqual(self.mutations(), [])

    def test_draft_replaces_different_content_with_the_same_asset_name(self):
        self.add_asset(DMG, b'stale dmg')
        result = self.run_release()
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertEqual(self.mutations(), [f'DELETE {DMG}', f'POST {DMG}', f'POST {DMG}.sha256',
                                           f'DELETE {ZIP}', f'DELETE {ZIP}.sha256'])
