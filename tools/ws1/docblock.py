# puts the text of src/main/game.goose into its block in ARCHITECTURE.md §10.7
from pathlib import Path
R=Path('/workspace/chats/a5ef43ab8d5a74a400a2e6cd')
d=R/'docs/ARCHITECTURE.md'; s=d.read_text()
i=s.index('```goose\n// src/main/game.goose\n'); j=s.index('\n```', i)
g=(R/'src/main/game.goose').read_text().rstrip('\n').split('\n')
while g[0].startswith('//'): g.pop(0)
s=s[:i]+'```goose\n// src/main/game.goose\n'+'\n'.join(g)+s[j:]
d.write_text(s)
