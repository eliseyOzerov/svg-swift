"""Independent, repeatable interaction captures. Frozen checks stay separate."""
from pathlib import Path
import tempfile
from event_controls import check_events, lifecycle

from checks import need
from repeat import read, same_image, sources
from run import HERE, REPO, VERIFIER, PIN, library_link
import verify as v


def fixtures():
    cases = []
    button = '<rect id="button" width="20" height="100"/>'
    box = '<rect id="box" x="30" y="30" width="10" height="40" fill="blue">{}</rect>'
    motion = '<animate id="go" attributeName="x" from="30" to="70" dur="1s" {}/>'

    def add(name, body, steps, still=False):
        svg = ('<svg xmlns="http://www.w3.org/2000/svg" width="100" height="100" viewBox="0 0 100 100">'
               '<rect width="100" height="100" fill="white" pointer-events="none"/>' + body + '</svg>')
        frames = [dict(time=t[0], click=t[1], target=t[2]) if isinstance(t, tuple) else dict(time=t) for t in steps]
        cases.append(dict(name=name, svg=svg, steps=frames, still=still))

    click = (1, 10, 'button')
    add('self', box.format('<set id="paint" attributeName="fill" to="lime" begin="click" dur="1s"/>'),
        [0, (1, 35, 'box'), 1.5, 2])
    add('chain', button + box.format(
        motion.format('begin="button.click + 250ms" repeatCount="2" fill="freeze"') +
        '<set id="after" begin="go.end" attributeName="x" to="85" dur="1s"/>'),
        [0, click, 1.125, 1.25, 1.75, 2.25, 2.75, 3.25, 4.5])
    add('stop', button + '<rect id="stop" x="80" width="20" height="100"/>' +
        box.format(motion.format('begin="button.click" end="stop.click" fill="freeze"')),
        [0, click, 1.25, (1.5, 90, 'stop'), 2])
    add('group', '<g id="region" transform="translate(5 0)">' + button + '</g>' +
        box.format('<animateTransform id="move" attributeName="transform" type="translate" from="0 0" to="40 0" '
                   'begin="region.click" dur="1s" fill="freeze"/>'), [0, click, 1.5, 2])
    add('motion', button + box.format('<animateMotion id="move" path="M0 0H40" begin="button.click" dur="1s"/>'),
        [0, click, 1.25, 1.5, 1.75, 2])
    add('offset', button + box.format(motion.format('begin="button.click - .25s"')), [0, click, 1.25, 1.5, 2], still=True)
    add('late-freeze', button + box.format(motion.format('begin="button.click - .25s" fill="freeze"')),
        [0, click, 1.5, 1.75, 2])
    add('late-repeat', button + box.format(motion.format('begin="button.click - .25s" repeatCount="2"')),
        [0, click, 1.25, 1.5, 1.75, 2, 2.5, 2.75])
    add('repeat', button + box.format(
        '<set id="blink" attributeName="fill" to="lime" begin="go.repeat(1)" dur=".25s"/>' +
        motion.format('begin="button.click" repeatCount="2"')), [0, click, 1.5, 2, 2.125, 2.5, 3])
    cases[-1]['steps'][3]['crossRepeat'] = 'go'
    for restart in ['always', 'whenNotActive', 'never']:
        add('restart-' + restart.lower(), button + box.format(motion.format(f'begin="button.click" restart="{restart}"')),
            [0, click, (1.5, 10, 'button'), 1.75, 2, 2.5, (3, 10, 'button'), 3.5])
    for event in ['mousedown', 'mouseup']:
        add(event, button + box.format(f'<set id="show" attributeName="x" to="60" begin="button.{event}"/>'),
            [0, click, 1.5])
    add('inert', '<rect id="button" width="20" height="100" onclick="this.remove()"/>' +
        box.format('') + '<script>document.getElementById("box").remove()</script>', [0, click, 2], still=True)
    return cases



def expected_frames(cases):
    expected = {f"{c['name']}-{i}@{scale}x.png": (100 * scale, 100 * scale)
                for c in cases for i in range(len(c['steps'])) for scale in (1, 2)}
    need(len(expected) == 172 and len(cases) == 15 and {c['name'] for c in cases} == lifecycle().keys(),
         'Duplicate or missing event fixture')
    return expected


def capture_browser(fixtures_file, out, engine):
    out.mkdir()
    v.run(['node', HERE/'events.cjs', fixtures_file, out, engine['version'], engine['playwright']])


def compare_repeat(first, second, cases):
    expected = expected_frames(cases)
    for folder in (first, second):
        need({file.name for file in folder.glob('*.png')} == expected.keys(),
             'Incomplete interaction captures for ' + folder.name)
    for file, size in expected.items():
        same_image(first/file, second/file, size)
    need(read(first/'events.json') == read(second/'events.json'), 'Unstable events for ' + first.name)
    return len(expected)


def compare(out, repeat, cases):
    for kind in ('swift', 'chromium'):
        compare_repeat(out/kind, repeat/kind, cases)
    return measure(out/'swift', out/'chromium', cases)


def measure(native_dir, browser_dir, cases):
    expected = expected_frames(cases)
    observations = {}
    for kind, folder in [('swift', native_dir), ('chromium', browser_dir)]:
        need({p.name for p in folder.glob('*.png')} == expected.keys(), 'Incomplete interaction captures for ' + kind)
        records = read(folder/'events.json')
        need(set(records) == {f"{c['name']}@{scale}x" for c in cases for scale in (1, 2)}, 'Missing observations')
        observations[kind] = records

    frames, clicks = [], 0
    for case in cases:
        name = case['name']
        for records in observations.values():
            need(records[name+'@1x'] == records[name+'@2x'], 'Input changed with scale in ' + name)
        check_events(case, observations['swift'][name+'@1x'], observations['chromium'][name+'@1x'])
        clicks += sum(1 for s in case['steps'] if 'click' in s)
        for scale in (1, 2):
            first = None
            changed = False
            for index, step in enumerate(case['steps']):
                filename = f'{name}-{index}@{scale}x.png'
                browser, native = (v.pixels(folder/filename) for folder in (browser_dir, native_dir))
                shape = (100 * scale, 100 * scale, 4)
                need(browser.shape == native.shape == shape, 'Incorrect interaction size ' + filename)
                if first is None:
                    first = browser
                    need((first[:, :, 0] != 255).any() and (first[:, :, 0] == 255).any(),
                         'Missing control geometry for ' + name)
                changed |= bool((first != browser).any())
                metric, _ = v.metric(browser, native)
                frames.append(dict(file=filename, **step, **metric))
            need(changed != case['still'], 'Missing or unexpected browser change in ' + name)
    return frames, clicks


def main():
    ref = VERIFIER / 'reference'
    need(Path(v.__file__).resolve() == VERIFIER/'source/verify.py', 'Verifier import mismatch')
    need(v.sha(ref/'manifest.json') == PIN, 'Frozen reference changed')
    engine = v.verify_reference(ref, v.inputs())
    fingerprints, swift = sources(HERE), v.revision(REPO)
    cases = fixtures()
    root = REPO/'.build/verification'
    root.mkdir(exist_ok=True, parents=True)
    out = Path(tempfile.mkdtemp(prefix='events-', dir=root))
    print('Event evidence', out, flush=True)
    v.dump(out/'fixtures.json', cases)
    with tempfile.TemporaryDirectory(prefix='SwiftSVGEvents-') as name:
        tmp = Path(name)
        build = tmp/'package'
        v.run(['bash', VERIFIER/'source/build.sh', REPO, build])
        need(v.revision(build) == swift, 'Swift sources changed before capture')
        bin_dir = Path((build/'binpath').read_text().strip())
        link = library_link(bin_dir)
        native = bin_dir/'events'
        v.run(['swiftc', '-parse-as-library', '-module-cache-path', build/'clang',
               *link, HERE/'EventSnapshot.swift', '-o', native])
        for folder in (out, tmp):
            (folder/'swift').mkdir()
            v.run([native, out/'fixtures.json', folder/'swift'])
            capture_browser(out/'fixtures.json', folder/'chromium', engine)
        frames, clicks = compare(out, tmp, cases)
    need(sources(HERE) == fingerprints and swift == v.revision(REPO) and
         v.sha(ref/'manifest.json') == PIN, 'Inputs changed during event capture')
    bad = [row for row in frames if row['changed']]
    v.dump(out/'diagnostic.json', dict(reference=PIN, browser=engine, swift=swift,
           verifier_files=fingerprints, fixtures=len(cases), clicks_per_scale=clicks, frames=frames))
    print('Repeated inputs', clicks, 'clicks per scale in', len(cases), 'fixtures')
    print('Exact interaction frames', len(frames) - len(bad), '/', len(frames))
    return int(bool(bad))


if __name__ == '__main__':
    raise SystemExit(main())
