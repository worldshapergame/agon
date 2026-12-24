#!/usr/bin/env python3
"""No sentence runs off the screen (WS2): the real game in a window as narrow as a small phone, page after page, and every text that had to end with
dots is found in the log. The rule: write_text in scripts/standin/ui.goose. Alone (--pictures keeps what it saw; --upright, --lying: one of the two windows) or through scripts/test.py mods/lines."""
import shutil
import sys
import time
from pathlib import Path

HERE = Path(__file__).resolve().parent
ROOT = HERE.parent.parent
sys.path[:0] = [str(ROOT / 'tools'), str(ROOT / 'scripts'), str(HERE)]
import whole_test as w

EXAMPLES = ('philipi.fireworks', 'philipi.night-vision', 'philipi.honey', 'philipi.big-brush')
PAGES = [('Worlds',), ('Worlds', 'New world'), ('Settings',), ('Settings', 'Graphics'), ('Settings', 'Controls'), ('Settings', 'Audio'), ('Settings', 'Playing together'), ('Settings', 'About'), ('Settings', 'About', 'Licences'),
         ('Mods',), ('Mods', 'Search', 'More about'), ('Mods', 'Make a mod')]


def main():
    w.build_pc.linux()
    seen = 0
    sizes = [size for size in ((360, 740), (740, 360)) if '--lying' not in sys.argv and '--upright' not in sys.argv or ('--lying' in sys.argv) == (size[0] > size[1])]
    for wide, high in sizes:
        box = w.OUT / f'lines-{wide}'
        shutil.rmtree(box, ignore_errors=True)
        for name in EXAMPLES:
            shutil.copytree(ROOT / 'mods/examples' / name, box / 'mods' / name)
        with w.Play(box, (wide, high)) as p:
            p.until(lambda: p.has('Start') or p.has('Continue'), 'the start page', 60)
            time.sleep(1.5)                                       # the first picture is still black
            p.picture(f'lines-{wide}-start')
            p.start()
            menu = lambda: p.has('Settings') and p.has('Mods')    # the one inside the world
            for page in PAGES:
                for _ in range(8):
                    if menu():
                        break
                    p.game.key('Escape')
                    time.sleep(0.3)
                there = True
                for button in page:
                    for _ in range(8):                            # further down in the list, perhaps
                        if p.has(button) or not there:
                            break
                        p.game.move(wide // 2, high // 2)
                        p.game.wheel(-1)
                        time.sleep(0.25)
                    there = there and p.has(button)
                    if there:
                        x, y = p.has(button)
                        p.game.tap(x, y + (16 if button == 'Search' else 0))
                        time.sleep(0.4)
                        p.game.move(wide // 2, high // 2)
                        p.game.wheel(20)                          # a list stays where it was the last time
                        time.sleep(0.3)
                        if button == 'Search':
                            p.game.type('honey')                  # the example with the most to say
                            time.sleep(0.4)
                            p.game.wheel(-3)
                            time.sleep(0.3)
                name = f'lines-{wide}-' + '-'.join(page).replace(' ', '_')
                if there:
                    seen += 1
                    p.picture(name)
                    p.game.move(wide // 2, high // 2)
                    for _ in range(4):                            # a row is only drawn when it can be seen
                        p.game.wheel(-3)
                        time.sleep(0.15)
                else:
                    print(f'  not reached: {" > ".join(page)} at {wide} x {high}; there are {list(p.game.buttons())}')
            short = sorted({line.split('ends with dots: ', 1)[1] for line in p.game.lines if 'ends with dots: ' in line})
        print(f'  {wide} x {high}: {len(short)} texts end with dots', *short, sep='\n    ')
        assert not short, 'a text runs off the screen'
    assert seen == len(PAGES) * len(sizes), f'only {seen} pages were seen'
    print(f'ok      {seen} pages in {len(sizes)} narrow windows: every text is there to its end')


if __name__ == '__main__':
    main()
