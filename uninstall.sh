#!/usr/bin/env zsh
# cc-session-hub uninstaller (preserves Claude conversation history under ~/.claude*)

emulate -L zsh
setopt no_unset pipe_fail

TS="$(date +%Y%m%d-%H%M%S)"
DRY_RUN=0

usage() {
  cat <<'EOF'
Usage: ./uninstall.sh [--dry-run] [-h|--help]

Removes GhosttyClaudeLauncher.app, cc-hub/cc-park/cc-session-hook/cc-agy-hook scripts,
the cc-session-hub.zsh source line from ~/.zshrc, and cc-session-hub hooks/mods
references while preserving all Claude Code (~/.claude*) and Antigravity CLI
(~/.gemini/antigravity-cli) conversation history.

Options:
  --dry-run   Preview every removal without modifying $HOME
  -h, --help  Show this help message
EOF
}

while (( $# > 0 )); do
  case "$1" in
    --dry-run) DRY_RUN=1 ;;
    -h|--help) usage; exit 0 ;;
    *)
      print -u2 "Unknown option: $1"
      usage >&2
      exit 1
      ;;
  esac
  shift
done

info() { print -- "[cc-session-hub] $*"; }

remove_path() {
  local target="$1"
  [[ -e "$target" || -L "$target" ]] || return 0
  if (( DRY_RUN )); then
    info "[dry-run] remove $target"
  else
    rm -rf "$target"
    info "removed $target"
  fi
}

# ---- 1. Unregister & remove GhosttyClaudeLauncher.app --------------------
APP_DIR="$HOME/Applications/GhosttyClaudeLauncher.app"
LSREGISTER="/System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister"
if [[ -d "$APP_DIR" ]]; then
  if (( ! DRY_RUN )) && [[ -x "$LSREGISTER" ]]; then
    "$LSREGISTER" -u "$APP_DIR" >/dev/null 2>&1 || true
  fi
  remove_path "$APP_DIR"
fi

# ---- 2. Remove CLI scripts -----------------------------------------------
remove_path "$HOME/.local/bin/cc-hub"
remove_path "$HOME/.local/bin/cc-park"
remove_path "$HOME/.local/bin/cc-session-hook"
remove_path "$HOME/.local/bin/cc-agy-hook"

# ---- 3. Remove zsh module (keep accounts.json) ---------------------------
remove_path "$HOME/.config/cc-session-hub/cc-session-hub.zsh"

# ---- 4. Remove source line from ~/.zshrc ---------------------------------
ZSHRC="$HOME/.zshrc"
if [[ -f "$ZSHRC" && -r "$ZSHRC" ]] && grep -Fq "cc-session-hub.zsh" "$ZSHRC"; then
  if (( DRY_RUN )); then
    info "[dry-run] remove cc-session-hub.zsh source line from $ZSHRC"
  else
    cp -p "$ZSHRC" "${ZSHRC}.bak-${TS}"
    info "backed up $ZSHRC -> ${ZSHRC}.bak-${TS}"
    ZSHRC="$ZSHRC" python3 - <<'PY'
import os
from pathlib import Path

p = Path(os.environ["ZSHRC"])
lines = p.read_text(encoding="utf-8", errors="replace").splitlines(keepends=True)
out = []
for i, line in enumerate(lines):
    if line.strip() == "# cc-session-hub" and i + 1 < len(lines) and "cc-session-hub.zsh" in lines[i + 1]:
        continue
    if "cc-session-hub.zsh" in line:
        continue
    out.append(line)
tmp = p.with_name(f"{p.name}.{os.getpid()}.tmp")
tmp.write_text("".join(out), encoding="utf-8")
os.replace(tmp, p)
PY
    info "removed cc-session-hub.zsh reference from $ZSHRC"
  fi
fi

# ---- 5. Clean up statusline, mods, and settings.json entries -------------
remove_path "$HOME/.claude/statusline.sh"
remove_path "$HOME/.claude/mods/git-account"
remove_path "$HOME/.claude/mods/quick-buttons"

PERSONAL_DIR="${CC_PERSONAL_DIR:-$HOME/.claude-personal}"
if command -v python3 >/dev/null 2>&1; then
  DRY_RUN="$DRY_RUN" TS="$TS" PERSONAL_DIR="$PERSONAL_DIR" python3 - <<'PY'
import json
import os
import shutil
from pathlib import Path

home = Path.home()
personal_dir = Path(os.path.expanduser(os.environ["PERSONAL_DIR"]))
dry_run = os.environ.get("DRY_RUN") == "1"
ts = os.environ["TS"]

mod_targets = {
    "~/.claude/mods/git-account",
    "~/.claude/mods/quick-buttons",
    str(home / ".claude" / "mods" / "git-account"),
    str(home / ".claude" / "mods" / "quick-buttons"),
}

for cfg_dir in (home / ".claude", personal_dir):
    path = cfg_dir / "settings.json"
    if not path.is_file():
        continue
    try:
        data = json.loads(path.read_text(encoding="utf-8"))
    except Exception:
        continue
    if not isinstance(data, dict):
        continue

    changed = False

    hooks = data.get("hooks")
    if isinstance(hooks, dict):
        for event in ("SessionStart", "UserPromptSubmit"):
            arr = hooks.get(event)
            if isinstance(arr, list):
                new_arr = []
                for entry in arr:
                    if (
                        isinstance(entry, dict)
                        and isinstance(entry.get("hooks"), list)
                        and any(
                            isinstance(h, dict) and "cc-session-hook" in str(h.get("command", ""))
                            for h in entry["hooks"]
                        )
                    ):
                        changed = True
                        continue
                    new_arr.append(entry)
                if new_arr:
                    hooks[event] = new_arr
                elif event in hooks:
                    del hooks[event]
                    changed = True
        if not hooks:
            del data["hooks"]

    sl = data.get("statusLine")
    if isinstance(sl, dict) and str(sl.get("command", "")).endswith(".claude/statusline.sh"):
        del data["statusLine"]
        changed = True

    env_obj = data.get("env")
    if isinstance(env_obj, dict) and "CLAUDE_CODE_PLUGIN_DIRS" in env_obj:
        raw_dirs = str(env_obj.get("CLAUDE_CODE_PLUGIN_DIRS", "") or "")
        parts = [p for p in raw_dirs.split(":") if p]
        kept = [p for p in parts if p not in mod_targets and str(Path(os.path.expanduser(p))) not in mod_targets]
        if len(kept) != len(parts):
            changed = True
            if kept:
                env_obj["CLAUDE_CODE_PLUGIN_DIRS"] = ":".join(kept)
            else:
                del env_obj["CLAUDE_CODE_PLUGIN_DIRS"]
                if not env_obj:
                    del data["env"]

    if changed:
        if dry_run:
            print(f"[cc-session-hub] [dry-run] clean cc-session-hub entries in {path}")
        else:
            bak = path.with_name(f"{path.name}.bak-{ts}")
            shutil.copy2(path, bak)
            print(f"[cc-session-hub] backed up {path} -> {bak}")
            tmp = path.with_name(f"{path.name}.{os.getpid()}.tmp")
            tmp.write_text(json.dumps(data, ensure_ascii=False, indent=2) + "\n", encoding="utf-8")
            os.replace(tmp, path)
            print(f"[cc-session-hub] cleaned {path}")

agy_hooks_path = home / ".gemini" / "config" / "hooks.json"
if agy_hooks_path.is_file():
    try:
        agy_data = json.loads(agy_hooks_path.read_text(encoding="utf-8"))
    except Exception:
        agy_data = None
    if isinstance(agy_data, dict) and "cc-session-hub" in agy_data:
        if dry_run:
            print(f"[cc-session-hub] [dry-run] remove cc-session-hub from {agy_hooks_path}")
        else:
            bak = agy_hooks_path.with_name(f"{agy_hooks_path.name}.bak-{ts}")
            shutil.copy2(agy_hooks_path, bak)
            print(f"[cc-session-hub] backed up {agy_hooks_path} -> {bak}")
            del agy_data["cc-session-hub"]
            tmp = agy_hooks_path.with_name(f"{agy_hooks_path.name}.{os.getpid()}.tmp")
            tmp.write_text(json.dumps(agy_data, ensure_ascii=False, indent=2) + "\n", encoding="utf-8")
            os.replace(tmp, agy_hooks_path)
            print(f"[cc-session-hub] cleaned {agy_hooks_path}")
PY
fi

print ""
info "Uninstall complete. Preserved:"
print "  - Conversation histories: ~/.claude/projects, $PERSONAL_DIR/projects, ~/.gemini/antigravity-cli"
print "  - Account settings:       ~/.config/cc-session-hub/accounts.json (if created)"
print "  - Session hub state/HTML: ~/.local/share/cc-hub, ~/ClaudeSessions.html"
print "  - Ghostty config:         ~/.config/ghostty/config (unchanged)"
