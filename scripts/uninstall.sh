#!/bin/bash
# Remove Notchy's hook from ~/.claude/settings.json and delete the app
set -euo pipefail
SETTINGS="$HOME/.claude/settings.json"
if [ -f "$SETTINGS" ]; then
  cp "$SETTINGS" "$SETTINGS.notchy-backup"
  python3 -I - "$SETTINGS" <<'PY'
import json, sys
path = sys.argv[1]
data = json.load(open(path))
hooks = data.get("hooks", {})
groups = [g for g in hooks.get("PermissionRequest", [])
          if not any("Notchy" in h.get("command", "") for h in g.get("hooks", []))]
if groups: hooks["PermissionRequest"] = groups
else: hooks.pop("PermissionRequest", None)
if not hooks: data.pop("hooks", None)
json.dump(data, open(path, "w"), indent=2, ensure_ascii=False)
PY
fi
pkill -x Notchy 2>/dev/null || true
rm -rf "$HOME/Applications/Notchy.app" "$HOME/.notchy"
echo "Đã gỡ Notchy."
