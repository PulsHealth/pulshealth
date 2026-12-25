"""Failure-path checks for release tooling, without cloud or simulator mutations."""

import importlib.util
import json
import subprocess
import tempfile
import unittest
from pathlib import Path
from types import SimpleNamespace
from unittest.mock import patch

from dev_evidence import fingerprint, write_json


def module(name):
    spec = importlib.util.spec_from_file_location(name.replace('-', '_'), Path(__file__).with_name(name + '.py'))
    result = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(result)
    return result


REAL_RUN = subprocess.run


def mock_build_commands(command, **kwargs):
    return REAL_RUN(command, **kwargs) if command[0] == 'git' else None


site = module('site-artifact')
ios = module('test-ios')
task = module('task-status')
release = module('release-record')


class Fixture(unittest.TestCase):
    def setUp(self):
        self.temp = tempfile.TemporaryDirectory()
        self.addCleanup(self.temp.cleanup)
        self.root = Path(self.temp.name)
        subprocess.run(['git', 'init', '-q', '-b', 'main', str(self.root)], check=True)
        subprocess.run(['git', '-C', str(self.root), 'config', 'user.email', 'test@example.invalid'], check=True)
        subprocess.run(['git', '-C', str(self.root), 'config', 'user.name', 'Test'], check=True)
        (self.root / '.gitignore').write_text('site/out/\nsite/.puls-build.json\n')
        (self.root / 'site/out').mkdir(parents=True)
        (self.root / 'site/source.txt').write_text('source')
        (self.root / 'site/out/index.html').write_text('built')
        (self.root / 'site/out/.well-known').mkdir()
        (self.root / 'site/out' / site.APP_LINKS).write_text('{}')
        (self.root / 'site/out' / site.ANDROID_LINKS).write_text('[]')
        subprocess.run(['git', '-C', str(self.root), 'add', '.'], check=True)
        subprocess.run(['git', '-C', str(self.root), 'commit', '-qm', 'fixture'], check=True)

    def manifest(self):
        record = {'schema': 1, 'source_sha': 'fixture', 'inputs_sha256': site.site_fingerprint(self.root), 'files': site.inventory(self.root / 'site/out')}
        write_json(self.root / 'site' / site.MANIFEST, record)
        return record

    def test_stale_source_and_tampered_export_are_rejected(self):
        self.manifest()
        with patch.object(site.subprocess, 'run', side_effect=mock_build_commands):
            site.validate(self.root)
            (self.root / 'site/source.txt').write_text('new source')
            with self.assertRaisesRegex(RuntimeError, 'Stale export'):
                site.validate(self.root)
            self.manifest()
            (self.root / 'site/out/index.html').write_text('old output copied in')
            with self.assertRaisesRegex(RuntimeError, 'Export files changed'):
                site.validate(self.root)

    def test_ai_index_changes_invalidate_export(self):
        (self.root / 'llms.txt').write_text('Original AI index')
        self.manifest()
        (self.root / 'llms.txt').write_text('Changed setup instructions')
        with self.assertRaisesRegex(RuntimeError, 'Stale export'):
            site.validate(self.root)

    def test_committing_identical_build_inputs_invalidates_git_derived_dates(self):
        (self.root / 'site/source.txt').write_text('edited')
        self.manifest()
        subprocess.run(['git', '-C', str(self.root), 'add', '.'], check=True)
        subprocess.run(['git', '-C', str(self.root), 'commit', '-qm', 'Content revision'], check=True)
        with self.assertRaisesRegex(RuntimeError, 'Stale export'):
            site.validate(self.root)

    def test_private_build_overrides_invalidate_export_without_exposing_values(self):
        self.manifest()
        (self.root / "site/.env.local").write_text("NEXT_PUBLIC_FORM_ENDPOINT=https://example.invalid/override")
        with self.assertRaisesRegex(RuntimeError, 'Stale export'):
            site.validate(self.root)
        self.manifest()
        with patch.dict('os.environ', {"NEXT_PUBLIC_FORM_ENDPOINT": "https://example.invalid/another"}):
            with self.assertRaisesRegex(RuntimeError, 'Stale export'):
                site.validate(self.root)

    def test_new_untracked_input_invalidates_export(self):
        self.manifest()
        (self.root / 'site/new.txt').write_text('new')
        with self.assertRaisesRegex(RuntimeError, 'Stale export'):
            site.validate(self.root)

    def test_build_rejects_inputs_changed_while_building(self):
        def concurrent_edit(command, **kwargs):
            if command[0] == 'git':
                return REAL_RUN(command, **kwargs)
            (self.root / 'site/source.txt').write_text('concurrent edit')
        with patch.object(site.subprocess, 'run', side_effect=concurrent_edit):
            with self.assertRaisesRegex(RuntimeError, 'changed during build'):
                site.build(self.root)

    def test_dry_run_never_invalidates_or_writes_receipt(self):
        self.manifest()
        args = SimpleNamespace(skip_build=True, dry_run=True, no_invalidation=False, verify_path=[])
        with patch.object(site.subprocess, 'run', side_effect=mock_build_commands) as run:
            site.deploy(self.root, args)
        commands = [call.args[0] for call in run.call_args_list]
        self.assertTrue(any('--dryrun' in command for command in commands))
        self.assertFalse(any('cloudfront' in command for command in commands))
        self.assertFalse((self.root / '.git/pulshealth/deployments').exists())

    def test_deploy_refuses_a_build_that_would_drop_the_app_links(self):
        args = SimpleNamespace(skip_build=True, dry_run=True, no_invalidation=False, verify_path=[])
        for file, setting in ((site.ANDROID_LINKS, 'ANDROID_CERT_SHA256'), (site.APP_LINKS, 'NEXT_PUBLIC_IOS_APP_ID')):
            (self.root / 'site/out' / file).unlink()
            self.manifest()
            with patch.object(site.subprocess, 'run', side_effect=mock_build_commands):
                with self.assertRaisesRegex(RuntimeError, setting):
                    site.deploy(self.root, args)

    def test_failed_invalidation_never_reports_verified(self):
        record = self.manifest()
        args = SimpleNamespace(skip_build=True, dry_run=False, no_invalidation=False, verify_path=[])
        def run(command, **_kwargs):
            if 'wait' in command:
                raise subprocess.CalledProcessError(255, command)
        with patch.object(site, 'site_fingerprint', return_value=record['inputs_sha256']), patch.object(site, 'validate', return_value=record), patch.object(site, 'git', side_effect=['', 'head']), patch.object(site, 'state_dir', return_value=self.root / '.git/evidence'), patch.object(site.subprocess, 'run', side_effect=run), patch.object(site.subprocess, 'check_output', return_value=b'{"Invalidation":{"Id":"test"}}'), patch.object(site, 'verify_live') as live:
            with self.assertRaises(subprocess.CalledProcessError):
                site.deploy(self.root, args)
        receipt = json.loads(next((self.root / '.git/evidence/deployments').glob('*.json')).read_text())
        self.assertEqual(receipt['status'], 'failed')
        live.assert_not_called()

    def test_live_mismatch_fails(self):
        from io import BytesIO
        class Response(BytesIO):
            status = 200
        with patch.object(site, 'urlopen', return_value=Response(b'stale CDN')):
            with self.assertRaisesRegex(RuntimeError, 'differs'):
                site.verify_live(self.root / 'site/out', 'https://example.invalid', ['index.html'])

    def test_matching_bytes_with_wrong_cache_headers_are_not_verified(self):
        from io import BytesIO
        class Response(BytesIO):
            status = 200
            headers = {"Cache-Control": "public,max-age=31536000,immutable"}
        with patch.object(site, 'urlopen', return_value=Response(b'built')):
            with self.assertRaisesRegex(RuntimeError, 'cache policy'):
                site.verify_live(self.root / 'site/out', 'https://example.invalid', ['index.html'])
        response = Response(b'built')
        response.headers = {"Cache-Control": site.REVALIDATE}
        with patch.object(site, 'urlopen', return_value=response):
            self.assertEqual(site.verify_live(self.root / 'site/out', 'https://example.invalid', ['index.html']), ['index.html'])

    def test_upload_refreshes_unchanged_metadata_and_separates_mutable_assets(self):
        (self.root / 'site/out/_next/static').mkdir(parents=True)
        commands = site.upload_commands(self.root / 'site/out')
        self.assertEqual([cmd[2] for cmd in commands], ['cp', 'cp', 'cp', 'cp', 'sync'])
        self.assertIn('application/json', commands[3])
        self.assertIn(site.IMMUTABLE, commands[0])
        self.assertIn(site.MEDIA_CACHE, commands[1])
        self.assertIn('--size-only', commands[-1])
        self.assertEqual(site.cache_policy('robots.txt'), site.REVALIDATE)
        self.assertEqual(site.cache_policy('_next/static/chunks/abc.css'), site.IMMUTABLE)
        self.assertEqual(site.cache_policy('screenshots/app.webp'), site.MEDIA_CACHE)

    def test_task_status_does_not_change_git_or_claim_ownership(self):
        before = subprocess.check_output(['git', '-C', str(self.root), 'status', '--porcelain'])
        status = task.inspect(self.root)
        self.assertEqual(status['worktrees'][0]['branch'], 'main')
        self.assertEqual(status['worktrees'][0]['ownership']['owner'], 'unknown')
        self.assertEqual(before, subprocess.check_output(['git', '-C', str(self.root), 'status', '--porcelain']))
        self.assertFalse(task.owner_file(self.root).exists())

    def test_archive_replacement_cannot_reuse_acceptance(self):
        record = release.create(self.root, 'ios', 'test', '1')
        archive = self.root / 'fixture.ipa'
        archive.write_bytes(b'first')
        release.attach_archive(record, archive)
        archive.write_bytes(b'other archive')
        with self.assertRaisesRegex(ValueError, 'Archive bytes changed'):
            release.attach_archive(record, archive)

    def test_catalog_changes_invalidate_ios_evidence(self):
        record = release.create(self.root, 'ios', 'test', '1')
        catalog = self.root / 'docs/protocol/catalog.json'
        catalog.parent.mkdir(parents=True)
        catalog.write_text('{}')
        with self.assertRaisesRegex(ValueError, 'inputs changed'):
            release.verify(self.root, record)

    def test_candidate_evidence_reuse_depends_on_component_inputs(self):
        record = release.create(self.root, 'ios', 'test', '1')
        (self.root / 'notes.md').write_text('unrelated prose')
        release.verify(self.root, record)
        (self.root / 'PulsHealth').mkdir()
        (self.root / 'PulsHealth/code.swift').write_text('changed')
        with self.assertRaisesRegex(ValueError, 'inputs changed'):
            release.verify(self.root, record)


class SimulatorTests(unittest.TestCase):
    def test_empty_or_skipped_focused_results_are_not_acceptance(self):
        with self.assertRaises(RuntimeError):
            ios.require_executed_tests({'passedTests': 0, 'skippedTests': 1}, focused=True)
        with self.assertRaises(RuntimeError):
            ios.require_executed_tests({'passedTests': 1, 'skippedTests': 1}, focused=True)
        ios.require_executed_tests({'passedTests': 4, 'skippedTests': 0}, focused=True)

    def test_selects_available_pinned_runtime(self):
        runtimes = [{'identifier': 'old', 'version': '26.5', 'isAvailable': False}, {'identifier': 'new', 'version': '27.0', 'isAvailable': True}]
        self.assertIsNone(ios.available_runtime(runtimes, '26.5'))
        self.assertEqual(ios.available_runtime(runtimes, '27.0'), 'new')

    def test_skips_a_runtime_that_cannot_run_the_test_device(self):
        # GitHub's xcode-27 image lists these two in either order.
        def runtime(identifier, device):
            return {'identifier': identifier, 'version': '27.2', 'isAvailable': True,
                    'supportedDeviceTypes': [{'identifier': device}]}
        usable = runtime(ios.runtime_id('27.2'), ios.DEVICE_TYPE)
        special = runtime(ios.runtime_id('27.2') + '-iPhone19-4', 'com.apple.CoreSimulator.SimDeviceType.other')
        self.assertEqual(ios.available_runtime([special, usable], '27.2'), usable['identifier'])
        self.assertEqual(ios.available_runtime([usable, special], '27.2'), usable['identifier'])
        self.assertIsNone(ios.available_runtime([special], '27.2'))
        # The ordinary one wins even where the list does not say what each supports.
        for item in (usable, special):
            del item['supportedDeviceTypes']
        self.assertEqual(ios.available_runtime([special, usable], '27.2'), usable['identifier'])

    def test_boot_retry_only_removes_owned_devices(self):
        runner = ios.Runner(Path('.'), Path('.'))
        with patch.object(ios.subprocess, 'check_output', side_effect=['own-1', 'own-2']), patch.object(ios.subprocess, 'run', return_value=SimpleNamespace(returncode=0)) as cleanup, patch.object(runner, 'command', side_effect=[RuntimeError('boot unavailable'), None, None]):
            runner.prepare('pinned-runtime')
        self.assertEqual(runner.device, 'own-2')
        self.assertEqual([c.args[0] for c in cleanup.call_args_list], [['xcrun', 'simctl', 'shutdown', 'own-1'], ['xcrun', 'simctl', 'delete', 'own-1']])

    def test_cleanup_timeout_does_not_block_setup_retry(self):
        runner = ios.Runner(Path('.'), Path('.'))
        cleanup_results = [subprocess.TimeoutExpired('shutdown', 30),
                           SimpleNamespace(returncode=1),
                           SimpleNamespace(returncode=0), SimpleNamespace(returncode=0)]
        with patch.object(ios.subprocess, 'check_output', side_effect=['own-1', 'own-2']), patch.object(ios.subprocess, 'run', side_effect=cleanup_results) as cleanup, patch.object(runner, 'command', side_effect=[RuntimeError('boot timed out'), None, None]):
            runner.prepare('pinned-runtime')
            self.assertEqual(runner.device, 'own-2')
            runner.remove_device()
        self.assertEqual(runner.setup_errors, ['boot timed out'])
        self.assertEqual(len(runner.cleanup_errors), 2)
        self.assertEqual(runner.owned_devices, {'own-1'})
        self.assertEqual([c.args[0][-1] for c in cleanup.call_args_list], ['own-1', 'own-1', 'own-2', 'own-2'])
        self.assertTrue(all(c.kwargs['timeout'] == 120 for c in cleanup.call_args_list))

    def test_final_boot_error_is_not_masked_by_cleanup_failure(self):
        runner = ios.Runner(Path('.'), Path('.'))
        with patch.object(ios.subprocess, 'check_output', side_effect=['own-1', 'own-2']), patch.object(ios.subprocess, 'run', side_effect=subprocess.TimeoutExpired('cleanup', 30)), patch.object(runner, 'command', side_effect=[RuntimeError('first boot failed'), RuntimeError('final boot failed')]):
            with self.assertRaisesRegex(RuntimeError, 'final boot failed'):
                runner.prepare('pinned-runtime')
        self.assertEqual(runner.setup_errors, ['first boot failed', 'final boot failed'])
        self.assertEqual(runner.owned_devices, {'own-1', 'own-2'})
        self.assertIsNone(runner.device)

    def test_project_is_regenerated_and_built_without_a_simulator(self):
        runner = ios.Runner(Path('.'), Path('.'))
        with patch.object(runner, 'command') as command:
            runner.build('app')
        generate, build = [call.args[0] for call in command.call_args_list]
        self.assertEqual(generate, ['xcodegen', 'generate'])
        self.assertEqual(build[:2], ['xcodebuild', 'build-for-testing'])
        self.assertIn('generic/platform=iOS Simulator', build)

    def test_test_failure_is_not_retried(self):
        runner = ios.Runner(Path('.'), Path('.'))
        runner.device = 'owned'
        with patch.object(runner, 'command', side_effect=RuntimeError('assertion failed')) as command:
            with self.assertRaisesRegex(RuntimeError, 'assertion failed'):
                runner.test('app')
        self.assertEqual(command.call_count, 1)
        self.assertEqual(command.call_args.args[0][1], 'test-without-building')

    def test_a_failed_step_prints_the_end_of_its_log(self):
        temp = tempfile.TemporaryDirectory()
        self.addCleanup(temp.cleanup)
        runner = ios.Runner(Path(temp.name), Path(temp.name))
        start = 'echo first; echo "T.swift:7: error: -[T testIt] : failed"; seq 100; echo lost the simulator; '
        for script, timeout, error in [(start + 'exit 70', 30, RuntimeError),
                                       (start + 'exec sleep 30', 1, subprocess.TimeoutExpired)]:
            with patch('builtins.print') as printed, self.assertRaises(error):
                runner.command(['sh', '-c', script], 'app-tests', timeout=timeout)
            shown = printed.call_args.args
            self.assertIn('app-tests.log', shown[0])
            self.assertIn('T.swift:7: error: -[T testIt] : failed', shown)
            self.assertIn('lost the simulator', shown)
            self.assertNotIn('first', shown)

    def test_every_suite_is_built_before_the_simulator_boots(self):
        steps = []
        temp = tempfile.TemporaryDirectory()
        self.addCleanup(temp.cleanup)
        artifacts = Path(temp.name) / 'artifacts'
        with patch.object(ios.sys, 'argv', ['test-ios.py', '--artifacts', str(artifacts)]), \
                patch.object(ios.subprocess, 'check_output', return_value='{"runtimes": [{"version": "27.0", "isAvailable": true, "identifier": "r"}]}'), \
                patch.object(ios, 'fingerprint', return_value='same'), patch.object(ios, 'git', return_value='sha'), \
                patch.object(ios.Runner, 'command'), \
                patch.object(ios.Runner, 'build', side_effect=lambda suite, signed: steps.append('build ' + suite)), \
                patch.object(ios.Runner, 'prepare', side_effect=lambda runtime: steps.append('boot')), \
                patch.object(ios.Runner, 'test', side_effect=lambda suite, signed, only: steps.append('test ' + suite)):
            self.assertEqual(ios.main(), 0)
        self.assertEqual(steps, ['build package', 'build app', 'build share', 'boot',
                                 'test package', 'test app', 'test share'])

    def test_every_screen_test_is_found(self):
        root = Path(__file__).resolve().parents[1]
        written = sum(path.read_text().count('func test') for path in (root / 'PulsHealth/UITests').glob('*.swift'))
        tests = ios.screen_tests(root)
        self.assertGreater(written, 0)
        self.assertEqual((len(tests), len(set(tests))), (written, written))

    def shared(self, count, outcome):
        runners = [ios.Runner(Path('.'), Path('.'), f'simulator-{n}-' if n else '') for n in range(count)]
        ran = []

        def test(runner, suite, signed, only=None, part=None):
            ran.append((runner.label, suite, part))
            return outcome(suite, part)
        with patch.object(ios, 'screen_tests', return_value=['a', 'b', 'c', 'd', 'e']), \
                patch.object(ios.Runner, 'prepare'), patch.object(ios.Runner, 'test', test):
            try:
                return ran, ios.run_shared(runners, 'r', ['package', 'app'], True)
            except RuntimeError as error:
                return ran, error

    @staticmethod
    def passed(count):
        return {'passedTests': count, 'failedTests': 0, 'skippedTests': 0, 'totalTestCount': count}

    def test_simulators_share_every_screen_test_once(self):
        ran, results = self.shared(3, lambda suite, part: self.passed(
            len(part[1]) if part and part[0] != 'hosted' else 10))
        self.assertEqual(sorted(test for _, _, part in ran if part and part[0] != 'hosted' for test in part[1]),
                         ['a', 'b', 'c', 'd', 'e'])
        self.assertEqual([suite for label, suite, part in ran if not part or part[0] == 'hosted'], ['package', 'app'])
        self.assertEqual((results['package']['passedTests'], results['app']['passedTests']), (10, 15))

    def test_a_failure_on_one_simulator_does_not_hide_another(self):
        def outcome(suite, part):
            if part and part[0].startswith('screens'):
                raise RuntimeError(part[0] + ' failed')
            return self.passed(1)
        _, error = self.shared(2, outcome)
        self.assertEqual(str(error), 'screens-1 failed; screens-2 failed')

    def test_a_screen_test_that_did_not_run_is_not_a_pass(self):
        _, error = self.shared(2, lambda suite, part: self.passed(1))
        self.assertIn('of 3 screen tests ran', str(error))


if __name__ == '__main__':
    unittest.main()
