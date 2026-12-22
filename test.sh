#!/bin/zsh
# Arayüz, olay, boyutlanma ve dayanıklılık testlerini birlikte çalıştırır.
cd "${0:A:h}"
./build.sh 2>/dev/null || exit 1
T=$(mktemp -d)
for t in selftest eventtest resizetest stresstest; do
  (perl -e 'alarm 45; exec @ARGV' ./AjanPaneli.app/Contents/MacOS/AjanPaneli --$t > "$T/$t" 2>&1 || echo "KALDI  $t yarıda kesildi" >> "$T/$t") &
done
wait
cat "$T"/*
! grep -q KALDI "$T"/*
