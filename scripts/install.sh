#!/bin/bash
# Copy Notchy.app to ~/Applications and add the PermissionRequest hook to ~/.claude/settings.json
set -euo pipefail
cd "$(dirname "$0")/.."
scripts/build.sh   # always rebuild so the installed app matches the source
mkdir -p "$HOME/Applications"
pkill -x Notchy 2>/dev/null || true
rm -rf "$HOME/Applications/Notchy.app"
cp -R build/Notchy.app "$HOME/Applications/"
BIN="$HOME/Applications/Notchy.app/Contents/MacOS/Notchy"

SETTINGS="$HOME/.claude/settings.json"
mkdir -p "$HOME/.claude"
[ -f "$SETTINGS" ] && [ ! -f "$SETTINGS.notchy-backup" ] && cp "$SETTINGS" "$SETTINGS.notchy-backup"
python3 -I - "$SETTINGS" "$BIN" <<'PY'
import json, os, sys
path, binp = sys.argv[1], sys.argv[2]
data = json.load(open(path)) if os.path.exists(path) and os.path.getsize(path) else {}
hooks = data.setdefault("hooks", {})
groups = [g for g in hooks.get("PermissionRequest", [])
          if not any("Notchy" in h.get("command", "") for h in g.get("hooks", []))]
groups.append({"matcher": "*", "hooks": [{"type": "command", "command": f'"{binp}" hook', "timeout": 600}]})
hooks["PermissionRequest"] = groups
json.dump(data, open(path, "w"), indent=2, ensure_ascii=False)
PY
open "$HOME/Applications/Notchy.app"
echo "Đã cài Notchy vào ~/Applications và thêm hook (sao lưu: $SETTINGS.notchy-backup)"
