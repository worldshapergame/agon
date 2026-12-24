#!/usr/bin/env python3
"""A phone joins the world of a computer, with mods (WS2): Ana plays on this computer, Ben on the virtual phone, used with a finger.

Not one of the tests that always run: it needs the virtual phone, as whole_phone_test.py does.
First: python3 tools/phone.py on android-16. Afterwards: python3 tools/phone.py off

  whole_phone_together_test.py --show      also prints both logs
  whole_phone_together_test.py --pictures  also saves what the screens show, in build/mod/test/phone"""
import shutil
import sys
import time

import whole_phone_test as on_phone                                 # says "not tested" and ends when no phone is on
import whole_together_test as two                                   # the same when nobody can join a world yet
import whole_test as whole
from whole_test import ROOT, well

HOST = '10.0.2.2'                                                   # this computer, as the virtual phone sees it
OUT = on_phone.OUT


def once(ben, does, most=25):
    """Does something one time, and waits until the game shows other buttons, as Play.answer of whole_test.py. The virtual phone has no graphics chip: when the light of the land is ready, one
    picture can take 9 s, and nothing answers meanwhile. Who presses Back a second time then leaves the game: the first one opens the menu, and Back in the menu means the home screen (UI_SPEC.md §4.5)."""
    before, end = ben.game.buttons(), time.time() + most
    does()
    while ben.game.buttons() == before and time.time() < end:
        time.sleep(0.05)
    time.sleep(0.3)


def page(ben, wanted, seconds=60):
    """Taps "Play together" on the phone until a page with this button is there. The answer: how many taps, how long, and what else the page showed meanwhile."""
    first, begun, taps = len(ben.game.lines), time.time(), 0
    while not ben.has(wanted):
        assert time.time() < begun + seconds, f'"{wanted}" does not come; there are {list(ben.game.buttons())}'
        if ben.has('Play together'):
            taps += 1                                               # a tap that is lost is still found: then the menu stays, and a second one is counted
            once(ben, lambda: ben.game.tap('Play together'))
            end = time.time() + 0.2
        elif ben.has('Cancel'):                                     # the page is open, the world is still arriving
            end = time.time() + 0.2
        else:
            once(ben, lambda: ben.game.key('Escape'))
            end = time.time() + 0.2
        while time.time() < end and not ben.has(wanted) and not (ben.has('Cancel') and end - time.time() > 0.2):
            time.sleep(0.05)
    return taps, time.time() - begun, two.shown(ben.game.lines[first:])


def main():
    whole.build_pc.linux()
    shutil.rmtree(OUT, ignore_errors=True)
    ana_files = OUT / 'ana'
    counter = ana_files / 'mods/me.counter'
    counter.mkdir(parents=True)
    (counter / 'mod.json').write_text('{ "name": "Counter", "author": "Ana", "version": "1.0.0" }')
    (counter / 'world.goose').write_text(two.WORLD.format(1))
    (counter / 'screen.goose').write_text(two.SCREEN)
    shutil.copytree(ROOT / 'mods/sdk/templates/world_rules', ana_files / 'mods/me.world-rules')
    game = on_phone.Finger(start=False)
    on_phone.root(game.device)
    game.stop()
    game.device.shell(f'pm clear {on_phone.phone.APP}')
    game.start()
    with whole.Play(ana_files, (640, 600)) as ana, on_phone.Play(game) as ben:
        ana.start()
        ben.start()
        ana.turn_on('Counter', 'counter')
        ana.until(lambda: two.sees(ana), 'the first number')
        ana.turn_on('World rules', 'rules')
        ana.until(lambda: two.sees(ana)[1] == 3.7, 'the gravity of the mod')
        two.together(ana)
        ana.game.tap('Open this world')
        ana.until(lambda: ana.has('Stop sharing'), 'an open world')
        well('Ana, on the computer, plays with two mods and opens her world', True, two.sees(ana))

        taps, took, pages = page(ben, 'Address')
        well('the page Play together opens on the phone after', taps == 1, taps, f'tap, {took:.1f} s')
        x, y = ben.has('Address')
        ben.game.tap(x, y + 12)
        time.sleep(1)                                               # Android's keyboard comes
        ben.game.text(HOST)
        ben.until(lambda: ben.has('Join this address'), 'the button for this address')
        time.sleep(0.5)
        ben.game.tap('Join this address')
        ana.until(lambda: ana.has('Let in'), 'the question of the game whether somebody may come in', 30)
        ana.game.tap('Let in')
        begun = time.time()
        ben.until(lambda: ben.has('Not now'), 'the question about the mods of Ana', 30)
        ben.picture('together-question')
        well('the phone is asked about the mods of Ana first, after', not two.sees(ben), f'{(time.time() - begun) * 1000:.0f} ms')
        begun = time.time()
        ben.game.tap('Join')
        ben.until(lambda: two.sees(ben), 'the counter of Ana on the phone', 60)
        well('the phone gets the files, compiles them itself and sees the counter after', True, f'{(time.time() - begun) * 1000:.0f} ms')

        # The page Play together, asked for as soon as the mods run, while the rest of the world may still arrive, and then again and again.
        taps, took, pages = page(ben, 'Leave', 90)
        print(f'  right after the world arrived: "Play together" was tapped {taps} times in {took:.1f} s; the phone showed: {pages}', flush=True)
        again = []
        for _ in range(5):
            while ben.has('Leave'):                                 # back to the menu, and no further: from there Android's Back leaves the game (UI_SPEC.md §4.5)
                once(ben, lambda: ben.game.key('Escape'))
            again.append(page(ben, 'Leave')[0])
        well('later "Play together" opens its page at the first tap, five times:', again == [1] * 5, *again)
        ben.picture('together-guest')
        ben.until(lambda: two.sees(ben)[1] == 3.7, 'the gravity of Ana')
        time.sleep(1.2)
        a, b = two.sees(ana)[0], two.sees(ben)[0]
        well('both see the same number, two seconds apart at most:', abs(a - b) <= 120, a, b)
        ben.game.tap('Leave')
        line = len(ana.game.lines)
        time.sleep(1)
        ana.until(lambda: two.sees(ana, line), 'the counter of Ana, who plays on')
        well('the phone leaves, and Ana plays on', True)
    print(f'a phone and a computer play together: {whole.done} checks passed')


if __name__ == '__main__':
    main()
