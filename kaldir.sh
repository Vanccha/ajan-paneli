#!/bin/zsh
# Hook'ları siler, uygulamayı kapatıp Çöp Sepeti'ne taşır.
cd "${0:A:h}"
python3 hooklar.py kaldır
pkill -x AjanPaneli
APP="/Applications/Ajan Paneli.app"
[ -d "$APP" ] && mv "$APP" ~/.Trash/"Ajan Paneli $(date +%H%M%S).app"
echo "Kaldırıldı."
