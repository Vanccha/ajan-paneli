#!/usr/bin/env python3
"""Ajan Paneli hook'ları:  hooklar.py ekle | kaldır   (önce ayar dosyasını yedekler)"""
import json, os, shutil, sys, time
F = os.path.realpath(os.path.expanduser("~/.claude/settings.json"))
CMD = ('S="$HOME/Library/Application Support/AjanPaneli/olay.sock"; '
       'if [ -S "$S" ]; then /usr/bin/nc -U -w 1 "$S" >/dev/null 2>&1; else cat >/dev/null; fi; exit 0')
EVENTS = ["SessionStart", "UserPromptSubmit", "PreToolUse", "PermissionRequest", "PostToolUse", "PostToolUseFailure",
          "Stop", "StopFailure", "Interrupt", "SubagentStart", "SubagentStop", "SessionEnd"]
if len(sys.argv) != 2 or sys.argv[1] not in ("ekle", "kaldır"):
    sys.exit(__doc__)
os.makedirs(os.path.dirname(F), exist_ok=True)
if not os.path.exists(F): open(F, "w").write("{}\n")
d = json.load(open(F))
hooks = d.get("hooks", {})
for e in list(hooks):  # yalnızca bu panelin hook'larını çıkar
    for g in hooks[e]:
        g["hooks"] = [h for h in g.get("hooks", []) if "AjanPaneli/olay.sock" not in h.get("command", "")]
    hooks[e] = [g for g in hooks[e] if g["hooks"]]
    if not hooks[e]: del hooks[e]
if sys.argv[1] == "ekle":
    for e in EVENTS:
        hooks.setdefault(e, []).append({"hooks": [{"type": "command", "command": CMD, "timeout": 5}]})
if hooks: d["hooks"] = hooks
else: d.pop("hooks", None)
backup = F + time.strftime(".yedek-%Y%m%d-%H%M%S")
shutil.copy2(F, backup)
tmp = F + ".tmp"
with open(tmp, "w") as f: json.dump(d, f, indent=2, ensure_ascii=False); f.write("\n")
shutil.copymode(F, tmp); os.replace(tmp, F)
print("yedek:", backup)
