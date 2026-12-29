#!/bin/sh
# Builds the tests and runs their parts side by side.
cd "$(dirname "$0")"; swift build -c release --product SelfTest 2>&1 | grep -E "error:|warning:" ; T=$(mktemp -d); B=.build/release/SelfTest; PARTS="clubs holes0 holes1 holes2 holes3 rules swing link far"
for p in $PARTS; do ( case $p in holes*) nice "$B" holes ${p#holes}/4;; *) "$B" $p;; esac > "$T/$p" 2>&1; echo $? > "$T/$p.code" ) & done; wait
for p in $PARTS; do echo "== $p"; cat "$T/$p"; done; for p in $PARTS; do [ "$(cat "$T/$p.code")" = 0 ] || exit 1; done
