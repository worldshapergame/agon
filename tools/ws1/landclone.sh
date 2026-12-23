#!/bin/bash
# landclone.sh: lands the committed state of my branch from a second checkout, so that work goes on in the first one. The log: /tmp/ws1/land.log
set -e
L=/tmp/ws1/lander; R=/workspace/repo.git; B=freebuff/a5ef43ab8d5a74a400a2e6cd
[ -d $L ] || git clone -q --shared --no-checkout $R $L
cd $L
git checkout -q --detach; git fetch -q $R "+refs/heads/freebuff-base:refs/heads/freebuff-base" "+refs/heads/$B:refs/heads/mine" 2>&1 || true
git checkout -q -B landing mine
git -c user.name=Freebuff -c user.email=cloud@freebuff.local status --short | head -3
python3 scripts/land.py
