#!/bin/zsh
# Runs the interface, event, resize and stress tests together.
cd "${0:A:h}"
./build.sh 2>/dev/null || exit 1
T=$(mktemp -d)
for t in selftest eventtest resizetest stresstest; do
  (perl -e 'alarm 45; exec @ARGV' ./AgentPanel.app/Contents/MacOS/AgentPanel --$t > "$T/$t" 2>&1 || echo "FAIL $t was cut short" >> "$T/$t") &
done
wait
cat "$T"/*
! grep -q FAIL "$T"/*
