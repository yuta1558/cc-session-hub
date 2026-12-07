#!/usr/bin/env zsh
# cc-session-hub installer for macOS (idempotent, non-destructive, supports --dry-run)

emulate -L zsh
setopt no_unset pipe_fail

SCRIPT_DIR="${0:A:h}"
TS="$(date +%Y%m%d-%H%M%S)"
DRY_RUN=0

usage() {
  cat <<'EOF'
Usage: ./install.sh [--dry-run] [-h|--help]

Options:
  --dry-run   Preview every change without modifying $HOME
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
warn() { print -u2 -- "[cc-session-hub] WARN: $*"; }
die()  { print -u2 -- "[cc-session-hub] ERROR: $*"; exit 1; }

backup_file() {
  local target="$1"
  [[ -e "$target" ]] || return 0
  local bak="${target}.bak-${TS}"
  if (( DRY_RUN )); then
    info "[dry-run] backup $target -> $bak"
  else
    cp -p "$target" "$bak"
    info "backed up $target -> $bak"
  fi
}

install_file() {
  local src="$1" dst="$2" mode="$3"
  [[ -f "$src" ]] || die "Missing source file: $src"
  if [[ -f "$dst" ]] && cmp -s "$src" "$dst"; then
    if (( ! DRY_RUN )); then
      chmod "$mode" "$dst"
    fi
    info "[ok] unchanged: $dst"
    return 0
  fi
  if [[ -e "$dst" ]]; then
    backup_file "$dst"
  fi
  if (( DRY_RUN )); then
    info "[dry-run] install $src -> $dst (mode $mode)"
  else
    mkdir -p "${dst:h}"
    cp "$src" "$dst"
    chmod "$mode" "$dst"
    info "installed $dst"
  fi
}

# ---- 1. Prerequisites ----------------------------------------------------
info "Checking prerequisites..."
local missing_req=0
if ! command -v clang >/dev/null 2>&1; then
  warn "clang not found. Install Xcode Command Line Tools: xcode-select --install"
  missing_req=1
fi
if ! command -v python3 >/dev/null 2>&1; then
  warn "python3 not found. Install Python 3 or Xcode Command Line Tools."
  missing_req=1
fi
if (( missing_req )) && (( ! DRY_RUN )); then
  die "Missing required tools (clang / python3)."
fi

command -v jq >/dev/null 2>&1 || warn "jq not found (statusline.sh requires jq). Install with: brew install jq"
command -v gh >/dev/null 2>&1 || warn "gh CLI not found (git-account mod uses gh for token switching). Install with: brew install gh"
if [[ ! -d "/Applications/Ghostty.app" && ! -d "$HOME/Applications/Ghostty.app" ]] && ! command -v ghostty >/dev/null 2>&1; then
  warn "Ghostty.app not found in /Applications or ~/Applications (recommended for full URL resume & tab title support)."
fi
command -v claude >/dev/null 2>&1 || warn "claude CLI not found in PATH."

# ---- 2. CLI tools -> ~/.local/bin ---------------------------------------
info "Installing CLI tools to ~/.local/bin..."
install_file "$SCRIPT_DIR/bin/cc-hub" "$HOME/.local/bin/cc-hub" 755
install_file "$SCRIPT_DIR/bin/cc-park" "$HOME/.local/bin/cc-park" 755
install_file "$SCRIPT_DIR/bin/cc-session-hook" "$HOME/.local/bin/cc-session-hook" 755
install_file "$SCRIPT_DIR/bin/cc-agy-hook" "$HOME/.local/bin/cc-agy-hook" 755

# ---- 3. Zsh module & accounts.json -> ~/.config/cc-session-hub ----------
info "Installing zsh module and account template..."
CONFIG_DIR="$HOME/.config/cc-session-hub"
ZSH_MODULE_DST="$CONFIG_DIR/cc-session-hub.zsh"
ACCOUNTS_DST="$CONFIG_DIR/accounts.json"

install_file "$SCRIPT_DIR/zsh/cc-session-hub.zsh" "$ZSH_MODULE_DST" 644

if [[ -f "$ACCOUNTS_DST" ]]; then
  info "[ok] preserved existing accounts config: $ACCOUNTS_DST"
else
  if (( DRY_RUN )); then
    info "[dry-run] create $ACCOUNTS_DST from config/accounts.example.json"
  else
    mkdir -p "$CONFIG_DIR"
    cp "$SCRIPT_DIR/config/accounts.example.json" "$ACCOUNTS_DST"
    chmod 644 "$ACCOUNTS_DST"
    info "created $ACCOUNTS_DST (edit with your GitHub IDs / noreply email)"
  fi
fi

# ---- 4. Source module from ~/.zshrc -------------------------------------
ZSHRC="$HOME/.zshrc"
SOURCE_LINE='[[ -f "$HOME/.config/cc-session-hub/cc-session-hub.zsh" ]] && source "$HOME/.config/cc-session-hub/cc-session-hub.zsh"'

if [[ -e "$ZSHRC" && ! -r "$ZSHRC" ]]; then
  warn "Cannot read $ZSHRC; skipping ~/.zshrc integration."
elif [[ -f "$ZSHRC" ]] && grep -Fq "cc-session-hub.zsh" "$ZSHRC"; then
  info "[ok] $ZSHRC already references cc-session-hub.zsh"
else
  if [[ -f "$ZSHRC" ]]; then
    backup_file "$ZSHRC"
  fi
  if (( DRY_RUN )); then
    info "[dry-run] append cc-session-hub.zsh source line to $ZSHRC"
  else
    {
      [[ -f "$ZSHRC" ]] && printf '\n'
      printf '# cc-session-hub\n%s\n' "$SOURCE_LINE"
    } >> "$ZSHRC"
    info "updated $ZSHRC"
  fi
fi

# ---- 5. Claude Code statusline, mods, settings.json & keybindings.json --
info "Installing Claude Code statusline and mods..."
install_file "$SCRIPT_DIR/claude/statusline.sh" "$HOME/.claude/statusline.sh" 755

for mod in git-account quick-buttons; do
  install_file "$SCRIPT_DIR/claude/mods/$mod/.claude-plugin/plugin.json" "$HOME/.claude/mods/$mod/.claude-plugin/plugin.json" 644
  install_file "$SCRIPT_DIR/claude/mods/$mod/hooks/hooks.json" "$HOME/.claude/mods/$mod/hooks/hooks.json" 644
  install_file "$SCRIPT_DIR/claude/mods/$mod/hooks/register.tsx" "$HOME/.claude/mods/$mod/hooks/register.tsx" 644
  install_file "$SCRIPT_DIR/claude/mods/$mod/types/index.d.ts" "$HOME/.claude/mods/$mod/types/index.d.ts" 644
done

PERSONAL_DIR="${CC_PERSONAL_DIR:-$HOME/.claude-personal}"
AGY_PRESENT=0
if [[ -d "$HOME/.gemini" ]] || command -v agy >/dev/null 2>&1; then
  AGY_PRESENT=1
fi

info "Merging Claude Code settings.json and keybindings.json..."
if command -v python3 >/dev/null 2>&1; then
  DRY_RUN="$DRY_RUN" TS="$TS" PERSONAL_DIR="$PERSONAL_DIR" AGY_PRESENT="$AGY_PRESENT" python3 - <<'PY'
import json
import os
import shutil
from pathlib import Path

home = Path.home()
personal_dir = Path(os.path.expanduser(os.environ["PERSONAL_DIR"]))
dry_run = os.environ.get("DRY_RUN") == "1"
ts = os.environ["TS"]

hook_cmd = "$HOME/.local/bin/cc-session-hook"
status_cmd = "~/.claude/statusline.sh"
mod_dirs = [
    ("~/.claude/mods/git-account", str(home / ".claude" / "mods" / "git-account")),
    ("~/.claude/mods/quick-buttons", str(home / ".claude" / "mods" / "quick-buttons")),
]


def write_json_atomic(path: Path, data: dict) -> None:
    if dry_run:
        print(f"[cc-session-hub] [dry-run] update {path}")
        return
    path.parent.mkdir(parents=True, exist_ok=True)
    if path.exists():
        bak = path.with_name(f"{path.name}.bak-{ts}")
        shutil.copy2(path, bak)
        print(f"[cc-session-hub] backed up {path} -> {bak}")
    tmp = path.with_name(f"{path.name}.{os.getpid()}.tmp")
    tmp.write_text(json.dumps(data, ensure_ascii=False, indent=2) + "\n", encoding="utf-8")
    os.replace(tmp, path)
    print(f"[cc-session-hub] updated {path}")


def merge_settings(path: Path) -> None:
    if path.exists():
        try:
            data = json.loads(path.read_text(encoding="utf-8"))
        except Exception as exc:
            print(f"[cc-session-hub] WARN: skipping {path} (invalid JSON: {exc})")
            return
        if not isinstance(data, dict):
            print(f"[cc-session-hub] WARN: skipping {path} (top-level JSON is not an object)")
            return
    else:
        data = {}

    changed = False

    # hooks: SessionStart + UserPromptSubmit -> $HOME/.local/bin/cc-session-hook
    hooks = data.get("hooks")
    if hooks is None:
        hooks = {}
        data["hooks"] = hooks
    if isinstance(hooks, dict):
        for event in ("SessionStart", "UserPromptSubmit"):
            arr = hooks.get(event)
            if arr is None:
                arr = []
                hooks[event] = arr
            if isinstance(arr, list):
                has_hook = any(
                    isinstance(entry, dict)
                    and isinstance(entry.get("hooks"), list)
                    and any(
                        isinstance(h, dict) and "cc-session-hook" in str(h.get("command", ""))
                        for h in entry["hooks"]
                    )
                    for entry in arr
                )
                if not has_hook:
                    arr.append({"hooks": [{"type": "command", "command": hook_cmd}]})
                    changed = True
    else:
        print(f"[cc-session-hub] WARN: skipping hooks merge in {path} (hooks is not an object)")

    # statusLine
    cur_sl = data.get("statusLine")
    if not cur_sl:
        data["statusLine"] = {"type": "command", "command": status_cmd}
        changed = True
    elif isinstance(cur_sl, dict) and "statusline.sh" in str(cur_sl.get("command", "")):
        pass
    else:
        print(f"[cc-session-hub] [ok] preserved custom statusLine in {path}")

    # env.CLAUDE_CODE_PLUGIN_DIRS
    env_obj = data.get("env")
    if env_obj is None:
        env_obj = {}
        data["env"] = env_obj
    if isinstance(env_obj, dict):
        raw_dirs = str(env_obj.get("CLAUDE_CODE_PLUGIN_DIRS", "") or "")
        parts = [p for p in raw_dirs.split(":") if p]
        expanded_parts = {str(Path(os.path.expanduser(p))) for p in parts}
        added_mod = False
        for tilde_path, abs_path in mod_dirs:
            if tilde_path not in parts and abs_path not in expanded_parts:
                parts.append(tilde_path)
                expanded_parts.add(abs_path)
                added_mod = True
        if added_mod:
            env_obj["CLAUDE_CODE_PLUGIN_DIRS"] = ":".join(parts)
            changed = True
    else:
        print(f"[cc-session-hub] WARN: skipping env merge in {path} (env is not an object)")

    if changed:
        write_json_atomic(path, data)
    else:
        print(f"[cc-session-hub] [ok] unchanged: {path}")


def merge_keybindings(path: Path) -> None:
    if path.exists():
        try:
            data = json.loads(path.read_text(encoding="utf-8"))
        except Exception as exc:
            print(f"[cc-session-hub] WARN: skipping {path} (invalid JSON: {exc})")
            return
        if not isinstance(data, dict):
            print(f"[cc-session-hub] WARN: skipping {path} (top-level JSON is not an object)")
            return
    else:
        data = {
            "$schema": "https://www.schemastore.org/claude-code-keybindings.json",
            "$docs": "https://code.claude.com/docs/en/keybindings",
            "bindings": [],
        }

    bindings = data.get("bindings")
    if bindings is None:
        bindings = []
        data["bindings"] = bindings
    if not isinstance(bindings, list):
        print(f"[cc-session-hub] WARN: skipping {path} (bindings is not an array)")
        return

    chat_block = None
    for item in bindings:
        if isinstance(item, dict) and item.get("context") == "Chat":
            chat_block = item
            break
    if chat_block is None:
        chat_block = {"context": "Chat", "bindings": {}}
        bindings.append(chat_block)

    chat_map = chat_block.get("bindings")
    if not isinstance(chat_map, dict):
        print(f"[cc-session-hub] WARN: skipping {path} (Chat.bindings is not an object)")
        return

    changed = False
    for key in ("ctrl+x g", "ctrl+x ctrl+g"):
        if key not in chat_map:
            chat_map[key] = "app:toggleDiffNoiseFilter"
            changed = True

    if changed or not path.exists():
        write_json_atomic(path, data)
    else:
        print(f"[cc-session-hub] [ok] unchanged: {path}")


def merge_agy_hooks(path: Path) -> None:
    if path.exists():
        try:
            data = json.loads(path.read_text(encoding="utf-8"))
        except Exception as exc:
            print(f"[cc-session-hub] WARN: skipping {path} (invalid JSON: {exc})")
            return
        if not isinstance(data, dict):
            print(f"[cc-session-hub] WARN: skipping {path} (top-level JSON is not an object)")
            return
    else:
        data = {}

    desired_handler = {
        "type": "command",
        "command": "~/.local/bin/cc-agy-hook",
        "timeout": 5,
    }
    changed = False
    hub_cfg = data.get("cc-session-hub")
    if hub_cfg is None:
        data["cc-session-hub"] = {
            "SessionStart": [dict(desired_handler)],
            "PreInvocation": [dict(desired_handler)],
        }
        changed = True
    elif isinstance(hub_cfg, dict):
        for event in ("SessionStart", "PreInvocation"):
            arr = hub_cfg.get(event)
            if arr is None:
                hub_cfg[event] = [dict(desired_handler)]
                changed = True
            elif isinstance(arr, list):
                has_hook = any(
                    isinstance(h, dict) and "cc-agy-hook" in str(h.get("command", ""))
                    for h in arr
                )
                if not has_hook:
                    arr.append(dict(desired_handler))
                    changed = True
            else:
                print(f"[cc-session-hub] WARN: skipping {event} merge in {path} ({event} is not an array)")
    else:
        print(f"[cc-session-hub] WARN: skipping cc-session-hub merge in {path} (entry is not an object)")
        return

    if changed or not path.exists():
        write_json_atomic(path, data)
    else:
        print(f"[cc-session-hub] [ok] unchanged: {path}")


for cfg_dir in (home / ".claude", personal_dir):
    merge_settings(cfg_dir / "settings.json")
    merge_keybindings(cfg_dir / "keybindings.json")

if os.environ.get("AGY_PRESENT") == "1":
    merge_agy_hooks(home / ".gemini" / "config" / "hooks.json")
PY
else
  info "[dry-run] would merge settings.json and keybindings.json in ~/.claude and $PERSONAL_DIR"
  if (( AGY_PRESENT )); then
    info "[dry-run] would merge cc-session-hub into ~/.gemini/config/hooks.json"
  fi
fi

# ---- 6. Ghostty config ---------------------------------------------------
GHOSTTY_CFG="$HOME/.config/ghostty/config"
if [[ -e "$GHOSTTY_CFG" && ! -r "$GHOSTTY_CFG" ]]; then
  warn "Cannot read $GHOSTTY_CFG; skipping Ghostty config check."
elif [[ -f "$GHOSTTY_CFG" ]] && grep -Eq '^[[:space:]]*shell-integration-features[[:space:]]*=' "$GHOSTTY_CFG"; then
  if grep -Eq '^[[:space:]]*shell-integration-features[[:space:]]*=.*no-title' "$GHOSTTY_CFG"; then
    info "[ok] Ghostty config already has shell-integration-features with no-title"
  else
    warn "$GHOSTTY_CFG already sets shell-integration-features without 'no-title'."
    warn "Add 'no-title' to keep pinned '💤 <Title>' tab titles (e.g. shell-integration-features = no-title)."
  fi
else
  if [[ -f "$GHOSTTY_CFG" ]]; then
    backup_file "$GHOSTTY_CFG"
  fi
  if (( DRY_RUN )); then
    info "[dry-run] append shell-integration-features = no-title to $GHOSTTY_CFG"
  else
    mkdir -p "${GHOSTTY_CFG:h}"
    {
      [[ -f "$GHOSTTY_CFG" ]] && printf '\n'
      cat <<'EOF'
# Added by cc-session-hub: preserve pinned tab titles (💤 <Title>)
shell-integration-features = no-title
# Optional memory tuning for long Claude Code sessions:
# scrollback-limit = 2000000
# image-storage-limit = 32000000
EOF
    } >> "$GHOSTTY_CFG"
    info "updated $GHOSTTY_CFG"
  fi
fi

# ---- 7. Compile & register GhosttyClaudeLauncher.app ---------------------
APP_DIR="$HOME/Applications/GhosttyClaudeLauncher.app"
LSREGISTER="/System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister"

if (( DRY_RUN )); then
  info "[dry-run] compile $SCRIPT_DIR/macos/GhosttyClaudeLauncher.m -> $APP_DIR"
  info "[dry-run] codesign --force --deep -s - $APP_DIR"
  info "[dry-run] register ghostty-claude:// URL handler via lsregister -f $APP_DIR"
else
  info "Building $APP_DIR..."
  mkdir -p "$APP_DIR/Contents/MacOS"
  cp "$SCRIPT_DIR/macos/Info.plist" "$APP_DIR/Contents/Info.plist"
  clang -O2 -fobjc-arc -framework Cocoa \
    -o "$APP_DIR/Contents/MacOS/GhosttyClaudeLauncher" \
    "$SCRIPT_DIR/macos/GhosttyClaudeLauncher.m"
  codesign --force --deep -s - "$APP_DIR"
  if [[ -x "$LSREGISTER" ]]; then
    "$LSREGISTER" -f "$APP_DIR"
    info "registered ghostty-claude:// handler"
  else
    warn "lsregister not found at $LSREGISTER; open $APP_DIR once in Finder to register URL handler"
  fi
fi

# ---- 8. Initial sync -----------------------------------------------------
if (( DRY_RUN )); then
  info "[dry-run] run $HOME/.local/bin/cc-hub sync"
else
  info "Running initial cc-hub sync..."
  "$HOME/.local/bin/cc-hub" sync
fi

print ""
info "Installation complete!"
print "Next steps:"
print "  1. Reload your shell:  source ~/.zshrc"
print "  2. Edit Git accounts:  $ACCOUNTS_DST"
print "  3. Open Session Hub:   cc-open"
