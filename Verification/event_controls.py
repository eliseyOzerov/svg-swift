"""Control-level assertions for the scripted clock and local input fixtures."""
from checks import need


def lifecycle():
    """Expected callbacks at the first drawable instant, repeats and end."""
    def begin(name, time):
        return ('animationBegin', name, time, None)

    def end(name, time):
        return ('animationEnd', name, time, None)

    def repeat(name, time):
        return ('animationRepeat', name, time, 1)

    # Every trigger is at t=1 unless a later click restarts or ends it.
    motion = [begin('move', 1), end('move', 2)]
    delayed = [begin('go', 1.25), repeat('go', 2.25), end('go', 3.25)]
    late = [end('go', 1.75)]  # Already past the start, no drawable interval before the end.
    return {
        'self': [begin('paint', 1), end('paint', 2)],
        'chain': delayed + [begin('after', 3.25), end('after', 4.25)],
        'stop': [begin('go', 1), end('go', 1.5)],
        'group': motion,
        'motion': motion,
        'offset': late,
        'late-freeze': late,
        'late-repeat': [begin('go', 1.75), repeat('go', 1.75), end('go', 2.75)],
        # The dependent set precedes its source in this document.
        'repeat': [begin('go', 1), begin('blink', 2), repeat('go', 2), end('blink', 2.25), end('go', 3)],
        'restart-always': [begin('go', 1), end('go', 1.5), begin('go', 1.5), end('go', 2.5), begin('go', 3)],
        'restart-whennotactive': [begin('go', 1), end('go', 2), begin('go', 3)],
        'restart-never': [begin('go', 1), end('go', 2)],
        'mousedown': [begin('show', 1)],
        'mouseup': [begin('show', 1)],
        'inert': [],
    }


def check_events(case, native, browser):
    name = case['name']
    aliases = {'mousedown': 'pointerDown', 'mouseup': 'pointerUp', 'click': 'click'}
    expected = [(k, s['target'], s['time']) for s in case['steps'] if 'click' in s for k in aliases.values()]
    need(expected, 'No user input for ' + name)
    need(all(e.get('trusted') is True for e in browser), 'Synthetic click in ' + name)
    web = [(aliases.get(e['kind']), e['target'], e['time']) for e in browser]
    local = [(e['kind'], e['target'], e['time']) for e in native if 'animation' not in e]
    need(web == expected, f'Browser input mismatch for {name} {web}')
    need(local == expected, f'Native input mismatch for {name} {local}')

    signals = [e for e in native if 'animation' in e]
    need(all(e['target'] == 'box' for e in signals), 'Wrong animated target for ' + name)
    actual = [(e['kind'], e['animation'], e['time'], e.get('iteration')) for e in signals]
    need(actual == lifecycle().get(name), f'Animation callbacks changed in {name} {actual}')
