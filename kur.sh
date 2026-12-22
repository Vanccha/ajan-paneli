#!/bin/zsh
# Ajan Paneli'ni derler, Uygulamalar'a kurar ve Claude Code'a bağlar.
set -e
cd "${0:A:h}"
command -v swiftc >/dev/null || { echo "Önce Xcode Komut Satırı Araçları gerekli:  xcode-select --install"; exit 1; }
APP="${APPS:-/Applications}/Ajan Paneli.app"
echo "Derleniyor…"
./build.sh
[ -n "$SADECE_KUR" ] || pkill -x AjanPaneli || true
ditto AjanPaneli.app "$APP"
echo "Kuruldu: $APP"
python3 hooklar.py ekle
[ -n "$SADECE_KUR" ] || open "$APP"
echo "Hazır. Claude Code'da bir oturum başlat, panelde belirsin."
