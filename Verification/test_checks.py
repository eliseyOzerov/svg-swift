"""Mutation checks for the verifier itself. These do not count as SVG tests."""
import unittest
from pathlib import Path
import tempfile
from collections import Counter
from xml.etree import ElementTree
import checks
from event_controls import check_events, lifecycle
import bitmaps
import mobile_controls as phone
import controls
import svg_diagnostics as diagnostics
import repeat
import runtime
import variants
from PIL import Image
import numpy as np
from behavior import make_probes
from visual import pairs,shots


class VerificationTests(unittest.TestCase):
    def test_event_steps_reject_wrong_input_even_with_the_right_paint(self):
        case = dict(name='inert', steps=[dict(click=10, target='button', time=1)])
        browser = [dict(kind=k, trusted=True, time=1, target='button') for k in ('mousedown', 'mouseup', 'click')]
        native = [dict(kind=k, time=1, target='button') for k in ('pointerDown', 'pointerUp', 'click')]
        check_events(case, native, browser)
        for wrong in [native[1:], native + [native[-1]], native[::-1],
                      [dict(native[0], target='box'), *native[1:]], [*native[:2], dict(native[2], time=1.5)]]:
            with self.assertRaises(ValueError):
                check_events(case, wrong, browser)
        for wrong in [browser[1:], [dict(browser[0], trusted=False), *browser[1:]]]:
            with self.assertRaises(ValueError):
                check_events(case, native, wrong)

    def test_animation_callbacks_require_id_target_order_time_and_iteration(self):
        self.assertEqual(len(lifecycle()), 15)
        self.assertEqual(sum(map(len, lifecycle().values())), 35)
        case = dict(name='chain', steps=[dict(click=10, target='button', time=1)])
        browser = [dict(kind=k, trusted=True, time=1, target='button') for k in ('mousedown', 'mouseup', 'click')]
        native = [dict(kind=k, time=1, target='button') for k in ('pointerDown', 'pointerUp', 'click')]
        signals = [
            dict(kind='animationBegin', animation='go', time=1.25, target='box'),
            dict(kind='animationRepeat', animation='go', time=2.25, target='box', iteration=1),
            dict(kind='animationEnd', animation='go', time=3.25, target='box'),
            dict(kind='animationBegin', animation='after', time=3.25, target='box'),
            dict(kind='animationEnd', animation='after', time=4.25, target='box'),
        ]
        check_events(case, native + signals, browser)
        for edit in [dict(iteration=2), dict(time=2.5), dict(target='button'), dict(animation='after')]:
            with self.assertRaises(ValueError):
                check_events(case, native + [signals[0], dict(signals[1], **edit), *signals[2:]], browser)
        for wrong in [signals[:-1], signals + [signals[-1]], signals[:2] + signals[2:4][::-1] + signals[4:]]:
            with self.assertRaises(ValueError):
                check_events(case, native + wrong, browser)

    def test_source_pins_include_mobile_harness_resources_and_regressions(self):
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            (root/'Verification').mkdir()
            for name in ['Package.swift', 'Sources/SwiftSVG/Resources/Chromium/broken_image.png',
                         'Tests/SwiftSVGTests/Sample.swift', 'Tests/SwiftSVGTests/VisualFixtures/abc.golden.txt',
                         'Verification/Native.swift', 'Verification/check', 'Verification/iOS/MobileCapture.swift',
                         'Verification/iOS/check']:
                file = root/name
                file.parent.mkdir(parents=True, exist_ok=True)
                file.write_bytes(b'original')
                first = repeat.sources(root/'Verification')
                file.write_bytes(b'update')
                second = repeat.sources(root/'Verification')
                self.assertNotEqual(first, second, name)
                self.assertEqual(len([k for k in first if first[k] != second[k]]), 1)

    def test_bitmap_plan_has_independent_visible_and_empty_controls(self):
        import base64
        import io
        plan = bitmaps.shots()
        self.assertEqual(len(plan), 60)
        self.assertEqual(sum(r['name'].startswith('bitmap-none-') for r in plan), 4)
        counts = Counter()
        for row in plan:
            root = ElementTree.fromstring(row['svg'])
            self.assertGreater(len(root), 0)
            for element in root:
                self.assertEqual(element.tag, '{http://www.w3.org/2000/svg}image')
                href = element.get('href')
                self.assertTrue(href == '#absent' or href.startswith('data:image/png;base64,'))
            counts['missing' if root[0].get('href') == '#absent' else 'embedded'] += 1
        self.assertEqual(counts, {'missing': 36, 'embedded': 24})
        for vertical in [True, False]:
            encoded = bitmaps.stripe(7, 0, vertical).split(',')[1]
            with Image.open(io.BytesIO(base64.b64decode(encoded))) as image:
                self.assertEqual(image.size, (16, 7) if vertical else (7, 16))
                for i, pixel in enumerate([(255,0,0), (0,255,0), (0,0,255), (0,0,0)]):
                    self.assertEqual(image.getpixel((0,i) if vertical else (i,0)), pixel)

    def test_bitmap_driver_launches_local_capture_in_reverse_order_on_repeat(self):
        from unittest.mock import Mock
        driver = Mock()
        driver.frames.return_value = []  # This test inspects the two launches only.
        order = []

        def snapshot(v, executable, folder, requests):
            folder.mkdir()
            order.append(requests)

        with tempfile.TemporaryDirectory() as tmp:
            a, b = Path(tmp)/'first', Path(tmp)/'second'
            bitmaps.capture(driver, a, b, {}, None, snapshot, None)
            self.assertEqual(order, [bitmaps.shots(), list(reversed(bitmaps.shots()))])
            script = Path(__file__).with_name('origin.cjs')
            self.assertTrue(script.is_file())
            commands = [call.args[0] for call in driver.run.call_args_list]
            self.assertEqual(commands, [['node', script, d/'requests.json', d/'chromium'] for d in (a, b)])

    def test_bitmap_audit_rederives_counts_from_the_pngs(self):
        import json
        from unittest.mock import patch
        plan = [dict(name='bitmap-ink', w=1, h=1, t=0.6, svg='<svg/>')]
        with tempfile.TemporaryDirectory() as tmp, patch.object(bitmaps, 'shots', return_value=plan):
            root = Path(tmp)
            dest = root/'bitmaps'
            for folder in ('swift', 'chromium'):
                (dest/folder).mkdir(parents=True)
                for scale in (1, 2):
                    Image.new('RGBA', (scale,scale), (1,2,3,255)).save(dest/folder/f'bitmap-ink@{scale}x.png')
            stats = dict(browser={}, bitmaps=dict(frames=2, failed=[]), bitmap_frames=2)
            observed = [dict(file=f'bitmap-ink@{s}x.png',changed=0,max=0,over16=0) for s in (1,2)]
            (dest/'shots.json').write_text(json.dumps(plan))
            (dest/'requests.json').write_text(json.dumps(bitmaps.specification(plan, {})))
            (dest/'comparison.json').write_text(json.dumps(observed))
            repeat.verify_bitmaps(root, stats)
            image = Image.new('RGBA', (2,2), (1,2,3,255))
            image.putpixel((1,1), (2,2,3,255))
            image.save(dest/'swift/bitmap-ink@2x.png')
            with self.assertRaisesRegex(ValueError, 'Bitmap observation mismatch'):
                repeat.verify_bitmaps(root, stats)
            (dest/'requests.json').write_text(json.dumps(dict(bitmaps.specification(plan, {}), fresh=False)))
            with self.assertRaisesRegex(ValueError, 'Bitmap browser inputs changed'):
                repeat.verify_bitmaps(root, stats)

    def test_phone_accessibility_requires_the_observed_native_field(self):
        self.assertEqual(len(phone.ACCESS), 49)
        a = dict(visible='true', toggle='true', selected='false', value='Off')
        b = dict(visible='true', toggle='true', selected='true', value='On')
        self.assertTrue(phone.accessibility('aria-pressed', [a, b])['passed'])
        for wrong in [dict(b, visible='false'), dict(b, selected='false'), dict(b, toggle='false'), a]:
            self.assertFalse(phone.accessibility('aria-pressed', [a, wrong])['passed'])
        first = {'visible': 'true', 'rotor.Controls': 'first'}
        second = {'visible': 'true', 'rotor.Controls': 'second'}
        result = phone.accessibility('aria-controls', [first, second])
        self.assertTrue(result['passed'])
        self.assertEqual(result['kind'], 'rotor')
        self.assertFalse(phone.accessibility('aria-controls', [first, first])['passed'])
        labels = [dict(visible='true', label=s) for s in ['Off', 'Inline and list']]
        self.assertFalse(phone.accessibility('aria-autocomplete', labels)['passed'])
        for item in labels:
            item['detail.Autocomplete'] = item['label']
        result = phone.accessibility('aria-autocomplete', labels)
        self.assertTrue(result['passed'])
        self.assertEqual(result['kind'], 'detail')

    def test_phone_link_actions_require_taps_and_reject_unexpected_urls(self):
        probes = [dict(id=92, name='download', kind='link')]
        web = {'92': [dict(center=['#one'], outside=[], policy=f) for f in ['a.txt', 'b.txt']]}
        def check(pair):
            return phone.actions(probes, {'92': pair}, web)['92']['passed']
        a, b = [dict(center=['#one'], edge=[], access={}, intents=['export '+f], languages=[''], defaultURLs=[])
                for f in ['a.txt', 'b.txt']]
        self.assertTrue(check([a, b]))
        for wrong in [a, dict(b, center=[]), dict(b, edge=['#one']), dict(b, languages=['en']),
                      dict(b, intents=[]), dict(b, intents=b['intents']*2)]:
            self.assertFalse(check([a, wrong]))
        with self.assertRaisesRegex(ValueError, 'Unexpected URL action'):
            check([a, dict(b, defaultURLs=['#one'])])
        with self.assertRaisesRegex(ValueError, 'Incomplete phone actions'):
            phone.actions(probes, {}, web)
        with self.assertRaisesRegex(ValueError, 'Incomplete browser link pair'):
            phone.actions(probes, {'92': [a, b]}, {'92': web['92'][:1]})

    def test_phone_script_checks_require_the_correct_target_and_unchanged_color(self):
        probes = [dict(id=1, name='onclick', kind='event')]
        red = '255,0,0,255'
        a = dict(center=[], edge=[], access={}, intents=[], languages=[], defaultURLs=[],
                 before=red, after=red, taps=['target'])
        def check(b):
            return phone.actions(probes, {'1': [a, b]}, {})['1']['passed']
        self.assertTrue(check(a))
        for wrong in [dict(a, after='0,255,0,255'), dict(a, taps=[]), dict(a, taps=['wrong']),
                      dict(a, taps=['target']*2), dict(a, intents=['new context']), dict(a, center=['#one'])]:
            self.assertFalse(check(wrong))

    def test_phone_pointer_style_changes_only_inside_the_target(self):
        probes = [dict(id=80, name='cursor', kind='cursor')]
        default = dict(cursor='system', outsideCursor='system')
        custom = dict(cursor='custom', outsideCursor='system')
        def check(a, b):
            pair = [dict(access=item, defaultURLs=[]) for item in (a, b)]
            return phone.actions(probes, {'80': pair}, {})['80']['passed']
        self.assertTrue(check(default, custom))
        for a, b in [(custom, default), (default, default), (default, dict(custom, outsideCursor='custom')),
                     (default, {}), ({}, custom)]:
            self.assertFalse(check(a, b))

    def test_phone_metadata_requires_both_frozen_sources(self):
        shots = [dict(name=f'row-{i:03d}-{side}', svg=side) for i in phone.METADATA for side in 'ab']
        plan = phone.metadata_probes(shots)
        self.assertEqual({86, 176, 202, 392}, {s['id'] for s in plan})
        with self.assertRaises(KeyError):
            phone.metadata_probes(shots[1:])
        pair = [dict(defaultURLs=[], access={}, metadata=[s]) for s in ['en', 'fr']]
        lang = [p for p in plan if p['name']=='lang']
        self.assertTrue(phone.actions(lang, {'176': pair}, {})['176']['passed'])
        self.assertFalse(phone.actions(lang, {'176': pair[::-1]}, {})['176']['passed'])

    def test_phone_visual_response_rejects_reversals_ties_and_disjoint_changes(self):
        a = np.zeros((8, 8, 4), dtype=np.uint8)
        a[:, :, 3] = 255
        b = a.copy()
        b[:, :4, 0] = 250
        shifted = a.copy()
        shifted[:, 4:, 0] = 250
        for scale in (1, 2):
            def response(x, y):
                return phone.visual_response([a, b], [x, y], scale)
            self.assertTrue(response(a, b)['observed'])
            for x, y in [(b, a), (a, a), (a, shifted), (b, b)]:
                self.assertFalse(response(x, y)['observed'])
        brighter = b.copy()
        brighter[:, :4, 0] += 1
        view = response(a, brighter)
        self.assertTrue(view['observed'])
        self.assertEqual(view['matched'], [0, 32])
        self.assertEqual(view['swapped'], [8032, 8000])
        self.assertGreater(phone.visual_response([a, b], [a, brighter], 1)['interior']['different'], 0)

    def test_phone_index_requires_one_assignment_and_both_scales_for_every_id(self):
        cases = [dict(id=i, name=str(i), status='FAIL') for i in range(1, 426)]
        controls = {str(i): dict(kind='link', passed=True) for i in range(1, 425)}
        frames = [dict(case=425, scale=s, chromium={'changed': 1}) for s in (1, 2)]
        placed = [dict(case=425, scale=s, changed=0) for s in (1, 2)]
        def checked(pairs=controls, images=frames, crops=placed):
            return phone.index(cases, pairs, [], images, crops)
        result = checked()
        self.assertEqual(len(result), 425)
        self.assertEqual(result[-1]['strict'], 'FAIL')
        self.assertEqual(result[-1]['isolated'], [1, 1])
        self.assertEqual(result[-1]['positioned'], [0, 0])
        with self.assertRaisesRegex(ValueError, 'Missing iPhone scale'):
            checked(images=frames[:1])
        with self.assertRaisesRegex(ValueError, 'Missing iPhone positions'):
            checked(crops=[])
        with self.assertRaisesRegex(ValueError, 'Overlapping iPhone checks'):
            checked(pairs={**controls, '425': controls['1']})
        with self.assertRaisesRegex(ValueError, 'Incomplete iPhone index'):
            checked(pairs={})

    def test_scale_test_requires_both_arguments_and_a_passing_result(self):
        scale = 'Test case passing 1 argument scale → {} to example(scale:) started.\n'
        one, two = scale.format(1), scale.format(2)
        done = 'Test example(scale:) with 2 test cases passed after 0.1 seconds.'
        self.assertEqual(runtime.scale_tests(two + one + done), {'example': [1, 2]})
        for log in (one + done, two + done, one + one + done, done, one + two,
                    one + two + done.replace('passed', 'failed')):
            self.assertEqual(runtime.scale_tests(log), {})

    def test_runtime_requires_one_named_assertion_per_semantic_case(self):
        rows, inputs = runtime.plan()
        tests = {row['test'] for row in rows}
        self.assertEqual(len(inputs), 48)
        self.assertEqual(len({s['name'] for s in inputs}), 48)
        for s in inputs:
            ElementTree.fromstring(s['svg'])
        runtime.validate(rows, tests, runtime.IDS)
        with self.assertRaisesRegex(ValueError, 'Missing runtime assertion'):
            runtime.validate(rows, tests - {rows[0]['test']}, runtime.IDS)
        with self.assertRaisesRegex(ValueError, 'Incorrect runtime assignment'):
            runtime.validate(rows, tests, runtime.IDS[:-1])

    def test_runtime_rejects_missing_ink_false_contrast_and_control_drift(self):
        red, blue, green = [np.array([[[*color, 255]]]) for color in
                            [(255, 0, 0), (0, 0, 255), (0, 255, 0)]]
        inert = [red, red, red, blue]
        equivalent = [red, blue, red, blue]
        curved = [red, blue, green, green]
        for mode, browser, native in [('alternative', inert, inert), ('inert', inert, inert),
                                      ('equivalent', inert, equivalent),
                                      ('geometry', [red, red, green, green], curved)]:
            def passes(b, n):
                return runtime.observe(mode, b, n)['passed']
            self.assertTrue(passes(browser, native))
            self.assertFalse(passes(equivalent, native))
            self.assertFalse(passes(browser, [*native[:3], red]))
            self.assertFalse(passes(browser, [np.zeros_like(red), *native[1:]]))
            self.assertFalse(passes(browser, [red] * 4))
        self.assertFalse(runtime.observe('geometry', [red, red, green, green],
                                         [red, red, green, green])['passed'])
        self.assertFalse(runtime.observe('inert', [green, green, red, blue],
                                         [green, green, red, blue])['passed'])

    def test_runtime_distinguishes_native_contrast_from_cross_platform_rasterization(self):
        def ink(level):
            return np.array([[[0, 0, 0, level]]], dtype=np.uint8)
        web = [ink(99), ink(99), ink(99), ink(200)]
        phone = [ink(100), ink(100), ink(100), ink(201)]
        result = runtime.observe('alternative', web, phone)
        self.assertTrue(result['response'])
        self.assertFalse(result['passed'])
        for index in range(4):
            blank = phone.copy()
            blank[index] = ink(0)
            self.assertFalse(runtime.observe('alternative', web, blank)['response'])
        self.assertFalse(runtime.observe('alternative', web, [ink(100)] * 4)['response'])
        self.assertFalse(runtime.observe('geometry', [ink(99)] * 4, phone[::-1])['response'])

    def test_runtime_one_pixel_at_second_scale_fails_both_scales_gate(self):
        rows = {r['id']: r for r in runtime.plan()[0]}
        def frame(engine, name, scale):
            i = int(name.split('-')[1])
            letter = name.split('@')[0][-1]
            kind = rows[i]['kind']
            values = [1, 1, 1, 2]
            if kind == 'geometry':
                values = [1, 1, 3, 3]
            if kind in ('geometry', 'equivalent') and engine == 'swift':
                values[1] = 2
            if i == 171 and name.endswith('-y@2x.png') and engine == 'swift':
                values[3] = 3
            return np.array([[[values['abxy'.index(letter)], 0, 0, 255]]])
        observed, stats = runtime.score(frame)
        self.assertEqual(stats, dict(frames=96, total=12, passed=11, failed=[171], response_failed=[171]))
        row = next(r for r in observed if r['id'] == 171)
        self.assertTrue(row['1x']['passed'])
        self.assertFalse(row['2x']['passed'])
        self.assertFalse(row['passed'])

    def test_blur_probe_includes_two_original_positions_per_scale(self):
        from blur import plan, v
        frozen = v.inputs()
        requests, batches, anchors = plan(frozen)
        self.assertEqual(len(requests), 288)
        self.assertEqual(len(batches), 6)
        self.assertEqual(len({s['name'] for s in requests}), 288)
        self.assertEqual(anchors, {'blur-0-21': 'fe-gaussian-blur-0000', 'blur-1-32': 'filter-element-0000'})
        changed = [dict(s, svg=s['svg'] + ' ') if s['fixture'] == 'filter-element' else s for s in frozen]
        with self.assertRaisesRegex(ValueError, "Missing frozen blur inputs"):
            plan(changed)

    def test_blur_scoring_keeps_native_differences_and_rejects_replaced_anchors(self):
        from blur import measure
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            web, native, ref = [root/name for name in ('web', 'native', 'reference')]
            for folder in (web, native, ref):
                folder.mkdir()
            requests = [dict(name='sample', w=5, h=3)]
            anchors = {'sample': 'frozen'}
            for scale in (1, 2):
                size = 5*scale, 3*scale
                sample = Image.new('RGBA', size, 'red')
                sample.putpixel((0, 0), (0, 0, 0, 255))
                name = f'sample@{scale}x.png'
                sample.save(web/name)
                sample.save(ref/f'frozen@{scale}x.png')
                if scale == 2:
                    sample.putpixel((9, 5), (254, 0, 0, 255))
                sample.save(native/name)
            rows = measure(requests, anchors, web, native, ref)
            self.assertEqual([r['changed'] for r in rows], [0, 1])
            self.assertEqual([r['frozen'] for r in rows], ['frozen', 'frozen'])
            sample.save(web/'sample@2x.png')
            with self.assertRaisesRegex(ValueError, 'Pixels changed'):
                measure(requests, anchors, web, native, ref)
            Image.new('RGBA', (9, 6), 'red').save(native/'sample@2x.png')
            with self.assertRaisesRegex(ValueError, 'Unexpected dimensions'):
                measure(requests, {}, web, native, ref)
            for folder in (web, native):
                Image.new('RGBA', (10, 6)).save(folder/'sample@2x.png')
            with self.assertRaisesRegex(ValueError, 'Blank blur'):
                measure(requests, {}, web, native, ref)

    def test_inspector_keeps_malformed_or_stale_sheets_out(self):
        from report import sheet_index
        from tiled import statistics
        root = Path('run-sample')
        summary = dict(reference='example', verifier_files={'a': 'source'}, swift='revision')
        batches = [[dict(name='row-002-a', x=120, y=100)]]
        frames = [dict(name='row-002-a', case=2, scale=s, changed=s-1, equivalent=None,
                       absolute=s-1, max=s-1) for s in (1, 2)]
        stats = statistics(frames)
        diagnostic = dict(summary, source=root.name, requests=1, repeat_frames=2,
                          views=dict(public=2, canvas=2, identical=2), visual=stats, with_equivalents=stats)
        points, counts = sheet_index(root, summary, diagnostic, batches, frames)
        self.assertEqual(points['row-002-a'], [120, 100])
        self.assertEqual(counts[('row-002-a', 2)], 1)
        for edited in [dict(source='run-other'), dict(swift='another'), dict(reference='other'),
                       dict(verifier_files={}), dict(views=dict(public=2, canvas=2, identical=1)),
                       dict(with_equivalents=dict(stats, exact=1))]:
            with self.assertRaises(ValueError):
                sheet_index(root, summary, dict(diagnostic, **edited), batches, frames)
        for incomplete in [frames[:1], frames*2, frames[:1]*2, [frames[0], dict(frames[1], changed=0)]]:
            with self.assertRaises(ValueError):
                sheet_index(root, summary, diagnostic, batches, incomplete)

    def test_tiled_batches_keep_original_positions_before_filtering(self):
        from tiled import sheets, check_positions
        shots = [dict(name=f'row-{i:03d}-{side}', fixture='', t=.5, w=100, h=100)
                 for i in range(50) for side in 'ab']
        layout = list(sheets(shots))
        self.assertEqual(list(map(len, layout)), [48, 2, 48, 2])
        for batch in layout[::2]:
            self.assertEqual((batch[47]['x'], batch[47]['y']), (840, 500))
        self.assertEqual(layout[1][0]['x'], 0)
        self.assertEqual(layout[3][0]['y'], 0)
        flat = [dict(s) for batch in layout for s in batch]
        check_positions(layout, flat)
        flat[-1]['x'] += 1
        with self.assertRaises(ValueError):
            check_positions(layout, flat)

    def test_tiled_animation_zero_shares_the_animation_group(self):
        from tiled import sheets
        requests = [dict(name=f'{name}-{time}', t=time, fixture=name) for name, time in
                    [('a', 0), ('b', 0), ('c', 0), ('a', 1), ('c', 1), ('d', 0)]]
        self.assertEqual([[s['name'] for s in group] for group in sheets(requests)],
                         [['a-0', 'c-0'], ['b-0', 'd-0'], ['a-1', 'c-1']])

    def test_sheet_snapshots_require_two_public_and_two_canvas_captures(self):
        from tiled import compare_views
        with tempfile.TemporaryDirectory() as name:
            first, second = [Path(name) / kind for kind in ('first', 'second')]
            for parent in (first, second):
                for kind in ('swift', 'canvas'):
                    (parent / kind).mkdir(parents=True)
                    Image.new('RGBA', (2, 1)).save(parent / kind / 'one.png')
            sizes = {'one.png': (2, 1)}
            self.assertEqual(compare_views(first, second, sizes),
                             dict(public=1, canvas=1, identical=1))
            for parent in (first, second):
                Image.new('RGBA', (2, 1), (0, 0, 1, 0)).save(parent / 'canvas/one.png')
                with self.assertRaisesRegex(ValueError, 'Pixels changed'):
                    compare_views(first, second, sizes)
            (second / 'swift/one.png').unlink()
            with self.assertRaisesRegex(ValueError, 'Incomplete tiled snapshot'):
                compare_views(first, second, sizes)

    def test_tiled_statistics_require_every_scale_and_side(self):
        from tiled import statistics
        rows = [dict(case=i, changed=n, absolute=n, max=n) for i, n in [(2, 0), (3, 0), (2, 1)]]
        result = statistics(rows)
        self.assertEqual(result['affected'], [2])
        self.assertEqual(result['exact'], 1)
        self.assertEqual(result['frames'], 3)

    def test_origin_diagnostic_does_not_replace_original(self):
        from origin import statistics
        def measurement(count):
            return dict(changed=count, absolute=count * 2, max=2 if count else 0)
        def row(i, old, new, position):
            return dict(case=i, name='fixture', original=measurement(old),
                        isolated=measurement(new), position=measurement(position))
        result = statistics([row(4, 5, 0, 5), row(4, 0, 0, 0), row(5, 0, 3, 3)])
        self.assertEqual(result['original']['affected'], [4])
        self.assertEqual(result['isolated']['affected'], [5])
        self.assertEqual(result['position']['absolute'], 16)
        self.assertEqual(result['position']['exact'], 0)
        self.assertEqual(result['original']['exact'], 1)
        self.assertEqual(statistics([row(None, 0, 0, 0)])['original']['exact'], 1)

    def test_origin_cache_rejects_missing_or_injected_frames(self):
        from origin import fingerprints
        with tempfile.TemporaryDirectory() as d:
            folder = Path(d)
            plan = [{'key': 'probe'}]
            one, two = (folder / f'probe@{s}x.png' for s in (1, 2))
            one.write_bytes(b'one')
            with self.assertRaises(ValueError):
                fingerprints(folder, plan)
            two.write_bytes(b'two')
            original = fingerprints(folder, plan)
            two.write_bytes(b'changed')
            self.assertNotEqual(original, fingerprints(folder, plan))
            (folder / 'new.png').write_bytes(b'extra')
            with self.assertRaises(ValueError):
                fingerprints(folder, plan)

    def test_reference_conflicts_only_group_identical_requests(self):
        def shot(i, t=0.5, width=100):
            return dict(name=f'row-{i:03d}-a', t=t, w=width, h=100, svg='<svg/>')
        def read(path):
            result=np.zeros((1,2,4),dtype=np.int16)
            if path.name=='row-002-a@2x.png': result[0,0,3]=1
            return result
        data=diagnostics.conflicts([shot(1),shot(2),shot(3),shot(4,t=0.6),shot(5,width=99)],'.',read)
        self.assertEqual(data['repeated'],2)
        self.assertEqual(data['minimum'],1)
        self.assertEqual(len(data['groups']),1)
        group=data['groups'][0]
        self.assertEqual((group['scale'],group['changingPixels'],group['outputs']),(2,1,2))
        self.assertEqual(len(group['names']),3)

    def test_disabled_script_guard_is_independent_of_delivery(self):
        probes={7:dict(kind='event'),8:dict(kind='script'),9:dict(kind='focus')}
        def side():
            return dict(before='red',color='red',activation=[],outside=[],delivery='unsupported input')
        for field,value in [('before','lime'),('color','lime'),('activation',['#run']),('outside',['#run'])]:
            observations={str(i):[side(),side()] for i in probes}
            self.assertEqual(diagnostics.scripts(probes,observations),[7,8])
            observations['7'][1][field]=value
            with self.assertRaises(ValueError): diagnostics.scripts(probes,observations)

    def verdict(self, route, evidence=None, browser=None, native=None, name='onclick'):
        item = checks.Check(dict(id='1',name=name,tests='namedTest'),route,evidence,
                            dict(name=name,expected='test',values=['0','1']),browser,native)
        result = item.run()
        self.assertFalse(result.errors)
        if result.wasSuccessful(): return 'PASS'
        return item.category if item.category!='PASS' else 'WRONG RESPONSE'

    def test_one_verdict_per_id(self):
        rows={i:dict(id=str(i),name='role',role='Attribute',proof='REVIEW',visual='Different')
              for i in range(1,426)}
        frozen={i:dict(contrast=[1,1],changed=[i%2,0,0,0],peak=i%2,effect='Identical change',
                       nativeContrast=[1,1],browserReference=[],nativeReference=[],description='test',
                       interiors=[dict(sampled=1,different=0)]*2) for i in rows}
        with tempfile.TemporaryDirectory() as d:
            stats=checks.evaluate(Path(d),rows,set(),frozen,{},{},{},{},frozen)
        self.assertEqual(stats['failed'],213)
        self.assertEqual(stats['status'],{'PASS':212,'PIXEL DIFFERENCE':213})
        self.assertEqual(stats['visual_effects'],{'Identical change':425})

    def test_strict_gate_includes_independent_pair(self):
        primary=dict(contrast=[1,1],changed=[0]*4,peak=0)
        control=dict(primary,changed=[0,0,0,1],nativeContrast=[1,1],nativeReference=[0]*4,
                     browserReference=[0]*4)
        item=checks.Check(dict(id='1',name='x'),'frozen',primary,control=control)
        self.assertEqual(checks.control_result(control),'Equivalent in both renderers')
        self.assertFalse(item.run().wasSuccessful())
        self.assertEqual((item.selected,item.category),('control','PIXEL DIFFERENCE'))
        control['browserReference'][0]=1
        self.assertEqual(checks.control_result(control),'Invalid reference')
        control['nativeReference'].pop()
        with self.assertRaises(ValueError):
            checks.control_result(control)

    def test_interior_selection_uses_the_browser_only(self):
        a=np.zeros((9,9,4),dtype=np.int16)
        b=a.copy()
        b[1:8,1:8,3]=255
        for s,n in [(1,25),(2,9)]:
            pair=[a.copy(),b.copy()]
            pair[1][1,1,3]=0
            self.assertEqual(checks.interiors([a,b],pair,s),dict(sampled=n,different=0))
            pair[1][4,4,3]-=1
            self.assertEqual(checks.interiors([a,b],pair,s),dict(sampled=n,different=1))
            pair[0][4,5,3]+=1
            self.assertEqual(checks.interiors([a,b],pair,s),dict(sampled=n,different=2))
        self.assertEqual(checks.interiors([a,a],[a,b],1),dict(sampled=0,different=0))

    def test_flat_square_mask_matches_naive_windows(self):
        rng=np.random.default_rng(42)
        a=np.zeros((13,17,4),dtype=np.int16)
        b=a.copy()
        b[:,:,3]=255
        for im in [a,b]:
            im[rng.integers(13,size=4),rng.integers(17,size=4),3]=42
        for s in [1,2]:
            n=0
            for y in range(s,13-s):
                for x in range(s,17-s):
                    if all(np.all(im[y-s:y+s+1,x-s:x+s+1]==im[y,x]) for im in (a,b)) and np.any(a[y,x]!=b[y,x]):
                        n+=1
            self.assertEqual(checks.interiors([a,b],[b,a],s),dict(sampled=n,different=n))

    def test_focused_controls_are_aligned(self):
        examples=controls.examples()
        self.assertEqual(len(examples),268)
        variants=controls.shots(examples)
        groups={s:[v['name'][:-1] for v in variants if v['name'].endswith(s)] for s in 'abxy'}
        self.assertEqual(groups['a'],groups['b'])
        self.assertEqual(groups['x'],groups['y'])
        self.assertEqual(groups['a'][:len(groups['x'])],groups['x'])
        self.assertTrue(all(v['t']>=0 and v['w']==v['h']==100 for v in variants))

    def test_independent_inputs_for_distinct_roles(self):
        examples=controls.examples()
        self.assertEqual(len({entry.variants[:2] for entry in examples.values()}),len(examples))
        markers=examples[184].variants
        self.assertTrue(all('marker-mid="url(#m)"' in side for side in markers[:2]))
        self.assertNotIn('<marker ',markers[0])
        self.assertIn('<marker ',markers[1])
        self.assertTrue(all('fill="black"' in side for side in examples[369].variants[:2]))
        anchor,href=make_probes({1:dict(name='<a>'),157:dict(name='href')})
        self.assertNotIn('<a ',anchor['a'])
        self.assertTrue(all('<a ' in side for side in (anchor['b'],href['a'],href['b'])))

    def test_follow_up_rounds_remain_fixed(self):
        examples=variants.examples()
        primary=controls.examples()
        self.assertEqual(Counter(k//1000 for k in examples),{1:23,2:21,3:12,4:8,5:3})
        self.assertEqual(len(controls.shots(examples)),262)
        self.assertTrue(all(k%1000 in primary for k in examples))
        pairs=[c.variants[:2] for c in [*examples.values(),*primary.values()]]
        self.assertEqual(len(pairs),len(set(pairs)))
        self.assertEqual({k%1000 for k in examples if k//1000==5},{290,291,395})

    def test_late_mismatch_cannot_be_hidden_by_earlier_passes(self):
        d=dict(contrast=[1,1],changed=[0]*4,peak=0,nativeContrast=[1,1],
               browserReference=[],nativeReference=[],description='baseline')
        later=dict(d,changed=[0,0,1,0],peak=1)
        item=checks.Check(dict(id='395',name='transform'),'frozen',d,control=d,
                          variants={'variant1':d,'variant2':later,'variant3':d})
        self.assertFalse(item.run().wasSuccessful())
        self.assertEqual((item.selected,item.category),('variant2','PIXEL DIFFERENCE'))
        item=checks.Check(dict(id='395',name='transform'),'frozen',d,control=d,
                          variants={'variant1':dict(d,contrast=[1,0])})
        self.assertFalse(item.run().wasSuccessful())
        self.assertEqual(item.category,'NO SIGNAL')

    def test_anchor_requires_inert_baseline(self):
        web=[dict(center=[],outside=[]),dict(center=['#one'],outside=[])]
        native=[dict(delivery='mouse down/up',activation=v,outside=[]) for v in [[],['one']]]
        def verify():
            return self.verdict('link',browser=web,native=native,name='<a>')
        self.assertEqual(verify(),'PASS')
        native[0]['activation']=['one']
        self.assertEqual(verify(),'WRONG RESPONSE')
        native[0]['activation']=[]
        native[1]['activation']=[]
        self.assertEqual(verify(),'NO ACTIVATION')
        web[0]['center']=['#one']
        self.assertEqual(verify(),'NO SIGNAL')

    def test_clip_applies_to_the_positioned_root(self):
        # A nested SVG reports a computed clip even when nothing is clipped.
        for group,prefix in [(shots(),'extra'),(controls.shots(controls.examples()),'test')]:
            variants=[ElementTree.fromstring(s['svg']) for s in group
                      if s['name'].startswith(prefix+'-070-')]
            self.assertEqual(len(variants),2)
            a,b=variants
            self.assertNotEqual(a.attrib.pop('clip'),b.attrib.pop('clip'))
            self.assertEqual(ElementTree.tostring(a),ElementTree.tostring(b))
            self.assertIn(a.get('style'),('position:absolute','position:fixed'))
            self.assertTrue(a[0].tag.endswith('}rect'))

    def test_signed_changes_partition_pixels(self):
        zero=np.zeros((1,5,4),dtype=np.uint8)
        a,b,c,d=[zero.copy() for _ in range(4)]
        # A change of -255 must never wrap to +1.
        a[0,0,0]=255
        d[0,0,0]=1
        b[0,1,3]=d[0,1,3]=7
        b[0,2,1]=1
        d[0,3,2]=1
        self.assertEqual(checks.compare_effects((a,b),(c,d)),
                         dict(browserOnly=1,swiftOnly=1,differing=1,matching=1))
        with self.assertRaises(ValueError):
            checks.compare_effects((a,b),(c,d[:,:4]))

    def test_visual_diagnosis_keeps_both_scales(self):
        data=dict(contrast=[1,1],nativeContrast=[1,1],
                  effects=[dict(browserOnly=1,swiftOnly=1,matching=0,differing=0)]*2)
        self.assertEqual(checks.classify_effect(data),'Disjoint changes')
        data['nativeContrast']=[1,0]
        self.assertEqual(checks.classify_effect(data),'One scale only')
        data['nativeContrast']=[0,0]
        self.assertEqual(checks.classify_effect(data),'No SwiftSVG change')
        data['contrast']=[0,1]
        self.assertEqual(checks.classify_effect(data),'No browser contrast')

    def test_pixel_pair_needs_both_scales(self):
        for contrast in [[1,0],[0,20],[0,0]]:
            self.assertEqual(self.verdict('frozen',dict(contrast=contrast,changed=[0]*4,peak=0)),'NO SIGNAL')

    def test_language_selection_and_pixels_are_distinct(self):
        primary=dict(contrast=[1,1],changed=[0,0,0,1],peak=1)
        pair=[dict(model='0'),dict(model='1')]
        def verify():
            return self.verdict('supplemental',primary,native=pair,name='systemLanguage')
        self.assertEqual(verify(),'PIXEL DIFFERENCE')
        pair[1]['model']='0'
        self.assertEqual(verify(),'WRONG RESPONSE')
        primary['changed']=[0]*4
        self.assertEqual(verify(),'WRONG RESPONSE')
        pair[1]['model']='1'
        self.assertEqual(verify(),'PASS')

    def test_one_pixel_fails(self):
        for i in range(4):
            changed = [0]*4
            changed[i] = 1
            self.assertEqual(self.verdict('supplemental',dict(contrast=[1,1],changed=changed,peak=1)),'PIXEL DIFFERENCE')

    def test_metadata_requires_actual_named_test(self):
        self.assertEqual(self.verdict('metadata',{'other'}),'MISSING TEST')
        self.assertEqual(self.verdict('metadata',{'namedTest'}),'PASS')

    def test_hit_testing_needs_ordered_activations(self):
        expected = [dict(center=[s],outside=['#back']) for s in ('#back','#front')]
        pair=[dict(activation=[s],delivery='mouse down/up',outside=['back']) for s in ('back','front')]
        self.assertEqual(self.verdict('hit',browser=expected,native=pair),'PASS')
        self.assertEqual(self.verdict('hit',browser=[expected[0]]*2,native=pair),'NO SIGNAL')
        pair[1]['outside']=['front']
        self.assertEqual(self.verdict('hit',browser=expected,native=pair),'WRONG RESPONSE')
        pair[1]['outside']=['back']
        pair[0]['activation']=[]
        self.assertEqual(self.verdict('hit',browser=expected,native=pair),'NO ACTIVATION')
        pair[0]['delivery']='no hit'
        self.assertEqual(self.verdict('hit',browser=expected,native=pair),'NO HIT')

    def test_no_dom_event_cannot_pass_even_with_color_change(self):
        observations = [dict(color='red',before='red',delivery='mouse down/up'),
                        dict(color='lime',before='red',delivery='unsupported input')]
        browser = ['rgb(255, 0, 0)','rgb(0, 255, 0)']
        self.assertEqual(self.verdict('event',native=observations,browser=browser),'UNSUPPORTED')
        observations[1]['delivery']='mouse down/up'
        self.assertEqual(self.verdict('event',native=observations,browser=browser),'PASS')
        self.assertEqual(self.verdict('event',native=observations,browser=browser,name='onwheel'),'UNSUPPORTED')
        observations[1]['before']='lime'
        self.assertEqual(self.verdict('event',native=observations,browser=browser),'INVALID BASELINE')
        observations[1]['delivery']='no keyboard target'
        self.assertEqual(self.verdict('event',native=observations,browser=browser,name='onkeydown'),'UNSUPPORTED')
        observations[0]['delivery']='no keyboard target'
        self.assertEqual(self.verdict('event',native=observations,browser=browser,name='onkeydown'),'NO KEYBOARD TARGET')

    def test_real_resize_fixture_targets_root(self):
        p=make_probes({1:dict(name='onresize')})[0]
        self.assertIn('onresize=',p['b'].split('>')[0])
        self.assertNotIn('onresize=',p['a'])

    def test_drag_source_gesture_cannot_prove_session_or_drop(self):
        pair=[dict(before='red',color=color,delivery='drag gesture only') for color in ('red','lime')]
        browser=['rgb(255, 0, 0)','rgb(0, 255, 0)']
        for name in ['ondrag','ondragstart','ondragend','ondrop']:
            self.assertEqual(self.verdict('event',name=name,browser=browser,native=pair),'UNSUPPORTED')
        for x in pair: x['delivery']='no drop target'
        self.assertEqual(self.verdict('event',name='ondrop',browser=browser,native=pair),'NO DROP TARGET')

    def test_animation_must_move_and_fire(self):
        row=dict(id='212',name='onbegin')
        probe=make_probes({212:row})[0]
        pair=[dict(before='red',color='red',edges=[20,30],delivery='animation clock') for _ in range(2)]
        def verify():
            return checks.Check(row,'event',None,probe,['rgb(255, 0, 0)','rgb(0, 255, 0)'],pair).run()
        self.assertEqual(verify().failures[0][0].category,'NO RESPONSE')
        pair[1]['color']='lime'
        self.assertTrue(verify().wasSuccessful())
        pair[1]['edges']=[20,20]
        self.assertEqual(verify().failures[0][0].category,'WRONG TIMELINE')

    def test_fragment_requires_a_visible_change(self):
        pair=[dict(before='red',color='red',delivery='mouse down/up',activation=['detail']) for _ in range(2)]
        web=[dict(before='rgb(255, 0, 0)',color=c,fragment='#detail') for c in ('rgb(255, 0, 0)','rgb(0, 255, 0)')]
        self.assertEqual(self.verdict('view',browser=web,native=pair),'NO RESPONSE')
        pair[1]['color']='lime'
        self.assertEqual(self.verdict('view',browser=web,native=pair),'PASS')

    def test_tap_control_is_not_a_mouse_down(self):
        row=dict(id='217',name='onclick')
        probe=make_probes({217:row})[0]
        probe['gestureCalibration']=False
        pair=[dict(before='red',color=c,delivery='mouse down/up') for c in ['red','lime']]
        result=checks.Check(row,'event',None,probe,['rgb(255, 0, 0)','rgb(0, 255, 0)'],pair).run()
        self.assertEqual(result.failures[0][0].category,'NO TAP CONTROL')
        self.assertEqual(checks.group('NO TAP CONTROL',''),'gap')

    def test_hover_callback_is_not_a_tracking_area(self):
        row=dict(id='251',name='onmousemove')
        probe=make_probes({251:row})[0]
        probe['gestureCalibration']=False
        pair=[dict(before='red',color=c,delivery='mouseMoved',tracking=True) for c in ['red','lime']]
        browser=['rgb(255, 0, 0)','rgb(0, 255, 0)']
        result=checks.Check(row,'event',None,probe,browser,pair).run()
        self.assertEqual(result.failures[0][0].category,'NO HOVER CONTROL')
        self.assertEqual(checks.group('NO HOVER CONTROL',''),'gap')
        probe['gestureCalibration']=True
        self.assertTrue(checks.Check(row,'event',None,probe,browser,pair).run().wasSuccessful())

    def test_swiftui_controls_are_independent(self):
        data=dict(axControls=[dict(accessible=x) for x in
                              [['AXButton First'],['AXButton Second'],['AXCheckBox Target'],[]]],
                  focusControls=[dict(focus=x) for x in [False,True]],
                  dropControls=[dict(delivery=x) for x in ['drop','no drop target']],
                  tapControl=[dict(delivery='mouse down/up',taps=1),dict(delivery='double click',taps=0)],
                  hoverControls=[dict(delivery=k,tracking=True,hover=v) for k,v in
                                [('mouseEntered',['enter']),('mouseExited',['leave']),('mouseMoved',[])]])
        self.assertEqual(checks.swiftui_controls(data),
                         dict(onclick=True,ondblclick=False,onmouseenter=True,onmouseover=True,
                              onmouseleave=False,onmouseout=False,onmousemove=False))
        for key in data:
            with self.subTest(key=key),self.assertRaises(ValueError):
                checks.swiftui_controls(dict(data,**{key:data[key][:-1]}))

    def test_correct_fragment_does_not_prove_a_link_policy(self):
        pair=[dict(activation=['one'],delivery='button press',outside=[]) for _ in range(2)]
        browser=[dict(center=['#one'],outside=[],policy=policy) for policy in ('one.txt','two.txt')]
        self.assertEqual(self.verdict('link',browser=browser,native=pair,name='download'),'UNSUPPORTED')

    def test_private_link_controls_reject_additional_destinations(self):
        idle=dict(delivery='mouse down/up',target='host',opened=[],requests=[],
                  tabs=['https://svg.invalid/test.svg'],selected=0,exports=0)
        expected=['https://svg.invalid/path']
        probe={300:dict(kind='link',name='ping')}
        sides=[dict(activation=['one'],outside=[],outsideHost=idle,
                    host=dict(idle,target='descendant',requests=expected,tabs=expected)) for _ in range(2)]
        self.assertEqual(diagnostics.private_links(probe,{'300':sides}),[300])
        for key,bad in [('requests',expected+['https://svg.invalid/ping']),
                        ('opened',['https://svg.invalid/other']),('exports',1),
                        ('requests',['https://svg.invalid/path?from=sender'])]:
            old=sides[1]['host'][key]
            sides[1]['host'][key]=bad
            with self.assertRaises(ValueError):
                diagnostics.private_links(probe,{'300':sides})
            sides[1]['host'][key]=old

    def test_native_link_host_requires_actual_effects_and_an_untouched_outside(self):
        source,next_url='https://svg.invalid/test.svg','https://svg.invalid/path'
        for name,values in [('target',['same context','new context']),('download',['one.txt','two.txt']),
                            ('hreflang',['en','fr'])]:
            with self.subTest(name=name):
                probe=dict(name=name,expected='host',values=values)
                web=[dict(center=['#one'],outside=[],policy=x) for x in values]
                idle=dict(delivery='mouse down/up',target='host',opened=[],requests=[],
                          tabs=[source],selected=0,exports=0)
                native=[]
                for value in values:
                    host=dict(idle,target='descendant',requests=[next_url],tabs=[next_url])
                    side=dict(activation=['one'],delivery='mouse down/up',outside=[],host=host,outsideHost=dict(idle))
                    if name=='download':
                        host.update(exports=1,filename=value,tabs=[source])
                    if name=='target' and value=='new context':
                        host.update(tabs=[source,next_url],selected=1)
                    if name=='hreflang':
                        host['language']=value
                        side.update(accessible=['AXLink #one'],axValue=value,axDetail='Destination language = '+value)
                    native.append(side)

                def run():
                    item=checks.Check(dict(id='1',name=name),'link',{},probe,web,native)
                    result=item.run()
                    self.assertFalse(result.errors)
                    return 'PASS' if result.wasSuccessful() else item.category

                self.assertEqual(run(),'PASS')
                side=native[1]
                for field,broken in [('host',dict(side['host'],opened=[next_url])),
                                     ('outsideHost',dict(idle,requests=[next_url])),
                                     ('host',dict(side['host'],requests=[next_url,next_url])),
                                     ('host',dict(side['host'],requests=[source])),
                                     ('host',dict(side['host'],target='host')),
                                     ('host',native[0]['host']),('host',dict(side['host'],exports=2))]:
                    old=side[field]
                    side[field]=broken
                    self.assertNotEqual(run(),'PASS')
                    side[field]=old
                if name=='hreflang':
                    side['axDetail']='Destination language = en'
                    self.assertEqual(run(),'WRONG RESPONSE')
                    side['axDetail']='Destination language = fr'
                if name=='target':
                    side['host']['selected']=0
                    self.assertEqual(run(),'WRONG RESPONSE')
                    side['host']['selected']=1
                web[1]['policy']=values[0]
                self.assertEqual(run(),'NO SIGNAL')

    def test_autocomplete_needs_both_field_modes_on_accessible_controls(self):
        probe=dict(name='aria-autocomplete',expected='mode',values=['none','both'])
        browser=[[['textbox','Target','','',[]]],[['textbox','Target','','',[['autocomplete','both',[]]]]]]
        native=[dict(accessible=['AXTextField Target'],axValue=x,axDetail='Autocomplete = '+y)
                for x,y in [('none','Off'),('both','Inline and list')]]
        def works():
            item=checks.Check(dict(id='12',name=probe['name']),'accessibility',{},probe,browser,native)
            result=item.run()
            self.assertFalse(result.errors)
            return result.wasSuccessful()
        self.assertTrue(works())
        for key,bad in [('axValue','none'),('axDetail','Autocomplete = Off'),('accessible',['AXButton Target'])]:
            old=native[1][key]
            native[1][key]=bad
            self.assertFalse(works())
            native[1][key]=old

    def test_cursor_requires_registration_inside_only(self):
        pair=[dict(cursor=c,cursorOutside=False,delivery='AppKit cursor rectangle registered')
              for c in ('default','pointer')]
        def result():
            return self.verdict('cursor',browser=['default','pointer'],native=pair,name='cursor')
        self.assertEqual(result(),'PASS')
        pair[1]['cursorOutside']=True
        self.assertEqual(result(),'WRONG RESPONSE')
        pair[1]['cursorOutside']=False
        pair[1]['cursor']='default'
        self.assertEqual(result(),'WRONG RESPONSE')
        pair[1].pop('cursor')
        self.assertEqual(result(),'UNSUPPORTED')

    def test_ax_relation_requires_resolved_browser_id(self):
        relation=['activedescendant','',[['second','']]]
        tree=[['listbox','Target','','',[relation]]]
        def read():
            return checks.browser_ax_value(tree,'listbox','aria-activedescendant')
        self.assertEqual(read(),'second')
        relation[1]='first'
        self.assertIsNone(read())
        relation[2]=[]
        self.assertIsNone(read())

    def test_native_ax_observation_cannot_override_missing_browser_signal(self):
        probe=dict(kind='accessibility',name='aria-colcount',values=['2','5'],expected='column count')
        web=[[['grid','Target','','',[]]]]*2
        native=[dict(accessible=['AXTable Target'],axValue=value) for value in ('2','5')]
        def inspect():
            return diagnostics.ax_only({15:probe},{'15':native},{'15':web})
        self.assertEqual(inspect(),dict(passed=[15],failed=[]))
        item=checks.Check(dict(id='15',name=probe['name']),probe['kind'],{},probe,web,native)
        self.assertFalse(item.run().wasSuccessful())
        self.assertEqual(item.category,'NO SIGNAL')
        native[1]['axValue']='2'
        self.assertEqual(inspect(),dict(passed=[],failed=[15]))

    def test_readonly_requires_actual_writes(self):
        def run():
            item=checks.Check(dict(id='44',name='aria-readonly'),'accessibility',{},
                 dict(name='aria-readonly',expected='Read only',values=['false','true']),web,native)
            result=item.run()
            self.assertFalse(result.errors)
            return item.category
        web=[[['textbox','Target','','',[['readonly',v,[]]]]] for v in (False,True)]
        native=[dict(accessible=['AXTextField Target'],axValue=v) for v in ('false','true')]
        self.assertEqual(run(),'UNSUPPORTED')
        native[0]['delivery']='AXValue write read back'
        native[1]['delivery']='AXValue write refused'
        self.assertEqual(run(),'PASS')
        native[1]['delivery']=native[0]['delivery']
        self.assertEqual(run(),'UNSUPPORTED')

    def test_accessibility_values_must_match_the_actual_field(self):
        def run():
            item=checks.Check(dict(id='14',name='aria-checked'),'accessibility',{},
                 dict(name='aria-checked',expected='Checked',values=['false','true']),web,native)
            result=item.run()
            self.assertFalse(result.errors)
            return item.category
        web=[[['checkbox','Target','','',[['checked',v,[]]]]] for v in ('false','true')]
        native=[dict(accessible=['AXCheckBox Target'],axValue=v) for v in ('false','true')]
        self.assertEqual(run(),'PASS')
        native[1]['axValue']='false'
        self.assertEqual(run(),'WRONG RESPONSE')
        native[1]['axValue']='true'
        native[0]['accessible']=['AXButton Target']
        self.assertEqual(run(),'WRONG RESPONSE')
        native[0]['accessible']=['AXCheckBox Target']
        web[1][0][4]=[['expanded',True,[]]]
        self.assertEqual(run(),'NO SIGNAL')

    def test_accessible_label_needs_both_roles_and_trees(self):
        web=[[['button',name,'','',[]]] for name in ('First','Second')]
        native=[dict(accessible=['AXButton '+name],axValue=name) for name in ('First','Second')]
        def verdict():
            item=checks.Check(dict(id='33',name='aria-labelledby'),'accessibility',{},
                 dict(name='aria-labelledby',expected='Named',values=['first','second']),web,native)
            result=item.run()
            self.assertFalse(result.errors)
            return item.category
        self.assertEqual(verdict(),'PASS')
        native[0].pop('axValue')
        self.assertEqual(verdict(),'UNSUPPORTED')
        native[0]['axValue']='First'
        web[0][0][1]='second'
        self.assertEqual(verdict(),'NO SIGNAL')

    def test_repeat_rejects_one_pixel_and_one_run(self):
        with tempfile.TemporaryDirectory() as d:
            p=Path(d)
            a,b=p/'one.png',p/'two.png'
            im=Image.new('RGBA',(8,8))
            im.save(a)
            im.save(b,compress_level=0)
            repeat.same_image(a,b,(8,8))
            im.putpixel((0,0),(0,0,0,1))
            im.save(b)
            with self.assertRaises(ValueError): repeat.same_image(a,b,(8,8))
            with self.assertRaises(ValueError): repeat.audit(p,p)

    def test_unknown_attribute_does_not_pass(self):
        pair = [dict(raw=v,model='no typed observation') for v in ('0','1')]
        self.assertEqual(self.verdict('semantic',native=pair),'UNSUPPORTED')

    def test_missing_role_stops_the_run(self):
        with self.assertRaises(ValueError):
            list(checks.matrix({}, {}, {}))

    def test_no_silent_visual_fallback(self):
        with self.assertRaises(ValueError):
            list(checks.matrix({1:dict(proof='OPEN',visual='No signal',name='x')}, {}, {}))

    def test_click_fixtures_have_observable_effects(self):
        p = make_probes({217:dict(name='onclick')})[0]
        self.assertNotIn('onclick',p['a'])
        self.assertIn('onclick=',p['b'])
        self.assertIn('setAttribute',p['b'])

    def test_supplemental_pair_identity(self):
        names=[s['name'] for s in shots()]
        self.assertEqual(len(set(names)),len(pairs())*2)
        self.assertTrue(all(a!=b for _,a,b,_ in pairs().values()))


if __name__=='__main__':
    unittest.main()
