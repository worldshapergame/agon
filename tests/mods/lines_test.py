#!/usr/bin/env python3
"""No sentence runs off the screen (WS2): the real game in a window as narrow as a small phone, page after page, and every text that had to end with
dots is found in the log. The rule: write_text in scripts/standin/ui.goose. Alone (--pictures keeps what it saw) or through scripts/test.py mods/lines."""
import shutil
import sys
import time
from pathlib import Path

HERE = Path(__file__).resolve().parent
ROOT = HERE.parent.parent
sys.path[:0] = [str(ROOT / 'tools'), str(ROOT / 'scripts'), str(HERE)]
import whole_test as w

EXAMPLES = ('philipi.fireworks', 'philipi.night-vision', 'philipi.honey', 'philipi.big-brush')
PAGES = [('Worlds',), ('Worlds', 'New world'), ('Settings',), ('Settings', 'Graphics'), ('Settings', 'Controls'), ('Settings', 'Audio'), ('Settings', 'Others'), ('About',), ('About', 'Licences'),
         ('Mods',), ('Mods', 'More about'), ('Mods', 'Make a mod')]


def main():
    w.build_pc.linux()
    seen = 0
    for wide, high in ((360, 740), (740, 360)):
        box = w.OUT / 'lines'
        shutil.rmtree(box, ignore_errors=True)
        for name in EXAMPLES:
            shutil.copytree(ROOT / 'mods/examples' / name, box / 'mods' / name)
        with w.Play(box, (wide, high)) as p:
            p.until(lambda: p.has('Start') or p.has('Continue'), 'the start page', 60)
            for page in PAGES:
                for _ in range(5):                                # back to the start page
                    if p.has('Mods') and p.has('Settings') or p.has('Start') or p.has('Continue'):
                        break
                    p.game.key('Escape')
                    time.sleep(0.3)
                there = True
                for button in page:
                    there = there and any(p.has(button) or time.sleep(0.1) for _ in range(20))
                    if there:
                        p.game.tap(*p.has(button))
                        time.sleep(0.5)
                name = f'lines-{wide}-' + '-'.join(page).replace(' ', '_')
                if there:
                    seen += 1
                    p.picture(name)
                else:
                    print(f'  not reached: {" > ".join(page)} at {wide} x {high}; there are {list(p.game.buttons())}')
            short = sorted({line.split('ends with dots: ', 1)[1] for line in p.game.lines if 'ends with dots: ' in line})
        print(f'  {wide} x {high}: {len(short)} texts end with dots', *short, sep='\n    ')
        assert not short, 'a text runs off the screen'
    assert seen >= 14, f'only {seen} pages were seen'
    print(f'ok      {seen} pages in two narrow windows: every text is there to its end')


if __name__ == '__main__':
    main()
