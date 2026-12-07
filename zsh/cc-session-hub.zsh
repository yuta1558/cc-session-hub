# cc-session-hub: Claude Code & Antigravity CLI wrapper, tab title pinning, and Ghostty session hub
# Source this file from ~/.zshrc (idempotent).

typeset -U path PATH
path=("$HOME/.local/bin" $path)
export PATH

# Optional dual-account aliases (set CC_SESSION_HUB_NO_ALIASES=1 before sourcing to disable)
if [[ "${CC_SESSION_HUB_NO_ALIASES:-0}" != "1" ]]; then
  alias cw='claude'
  alias cp2='CLAUDE_CONFIG_DIR="${CC_PERSONAL_DIR:-$HOME/.claude-personal}" claude'
fi

# 印ファイル名=シェルのプロセス番号。1行目:フォルダ 2行目:アカウント 3行目:会話ID（フックが書く）
CC_MARK_DIR="$HOME/.cache/cc-active"
mkdir -p "$CC_MARK_DIR"

# Re-sourcing ~/.zshrc preserves any active parked session in the current tab
(( $+_CC_PINNED_TITLE )) || typeset -g _CC_PINNED_TITLE=""
(( $+_CC_LAST_SID )) || typeset -g _CC_LAST_SID=""
(( $+_CC_LAST_PROFILE )) || typeset -g _CC_LAST_PROFILE=""

_cc_set_tty_title() {
  [[ -o interactive && -t 1 ]] || return 0
  { builtin print -rn -- $'\e]2;'"${1//[[:cntrl:]]}"$'\a' >/dev/tty; } 2>/dev/null || true
}

_cc_title_precmd() {
  if [[ -n "$_CC_PINNED_TITLE" ]]; then
    _cc_set_tty_title "$_CC_PINNED_TITLE"
  else
    _cc_set_tty_title "${(%):-%(4~|…/%3~|%~)}"
  fi
}

_cc_title_preexec() {
  # ピン留めが無ければ実行中コマンドを表示
  if [[ -z "$_CC_PINNED_TITLE" ]]; then
    _cc_set_tty_title "${1//[[:cntrl:]]}"
  fi
}

_cc_title_chpwd() {
  _CC_PINNED_TITLE=""
}

autoload -Uz add-zsh-hook
add-zsh-hook precmd _cc_title_precmd
add-zsh-hook preexec _cc_title_preexec
add-zsh-hook chpwd _cc_title_chpwd

cc-unpin() {
  _CC_PINNED_TITLE=""
  _cc_set_tty_title "${(%):-%(4~|…/%3~|%~)}"
}

_cc_finish_session() {
  setopt local_options no_bg_nice
  local _prof="$1" _sid="$2"
  [[ -n "$_sid" ]] || return 0
  _CC_LAST_SID="$_sid"
  _CC_LAST_PROFILE="$_prof"
  local _title=""
  [[ -x "$HOME/.local/bin/cc-hub" ]] && _title="$("$HOME/.local/bin/cc-hub" title "$_sid" "$_prof" 2>/dev/null)"
  _CC_PINNED_TITLE="💤 ${_title:-$_sid}"
  _cc_set_tty_title "$_CC_PINNED_TITLE"
  [[ -x "$HOME/.local/bin/cc-hub" ]] && ( "$HOME/.local/bin/cc-hub" register "$_sid" "$_prof" "$PWD" >/dev/null 2>&1 &! )
  print -nP "%F{244}"
  print -rn -- "[Parked] ${_title:-$_sid} — 再開: ccr / 一覧: cc-open"
  print -P "%f"
}

claude() {
  case "${1:-}" in
    update|mcp|config|doctor|install|plugin|agents|setup-token|migrate-installer)
      command claude "$@"; return ;;
  esac
  if (( ${argv[(I)-p]} || ${argv[(I)--print]} || ${argv[(I)-v]} || ${argv[(I)--version]} || ${argv[(I)-h]} || ${argv[(I)--help]} )); then
    command claude "$@"; return
  fi
  _CC_PINNED_TITLE=""
  _cc_set_tty_title "claude"
  local mark="$CC_MARK_DIR/$$"
  print -r -- "$PWD" > "$mark"
  print -r -- "${CLAUDE_CONFIG_DIR:-}" >> "$mark"
  # アカウント指定を本物のclaudeに確実に渡す
  if [[ -n "${CLAUDE_CONFIG_DIR:-}" ]]; then
    env CLAUDE_CONFIG_DIR="$CLAUDE_CONFIG_DIR" CC_MARK_FILE="$mark" claude "$@"
  else
    env -u CLAUDE_CONFIG_DIR CC_MARK_FILE="$mark" claude "$@"
  fi
  local _rc=$?
  local _sid=""
  if [[ -f "$mark" ]]; then
    _sid="$(sed -n 3p "$mark" 2>/dev/null)"
    rm -f "$mark"
  fi
  if [[ -n "$_sid" ]]; then
    local _personal_dir="${CC_PERSONAL_DIR:-$HOME/.claude-personal}"
    local _prof="default"
    if [[ -n "${CLAUDE_CONFIG_DIR:-}" && ( "${CLAUDE_CONFIG_DIR}" == "$_personal_dir" || "${CLAUDE_CONFIG_DIR}" == *".claude-personal"* ) ]]; then
      _prof="personal"
    fi
    _cc_finish_session "$_prof" "$_sid"
  fi
  return $_rc
}

agy() {
  if ! command -v agy >/dev/null 2>&1; then
    command agy "$@"
    return $?
  fi
  case "${1:-}" in
    acp|agent|agents|changelog|conversations|help|install|mcp|mic-serve|models|plugin|plugins|remote-control|update|usage)
      command agy "$@"; return ;;
  esac
  if (( ${argv[(I)-p]} || ${argv[(I)--print]} || ${argv[(I)--prompt]} || ${argv[(I)-v]} || ${argv[(I)--version]} || ${argv[(I)-h]} || ${argv[(I)--help]} )); then
    command agy "$@"; return
  fi

  local _pre_sid=""
  local _uuid_re='^[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}$'
  local _i=1 _arg _next
  while (( _i <= $# )); do
    _arg="${argv[_i]}"
    case "$_arg" in
      --print=*|--prompt=*)
        command agy "$@"; return ;;
      -r|--resume|--conversation)
        if (( _i < $# )); then
          _next="${argv[_i + 1]}"
          if [[ "$_next" =~ $_uuid_re ]]; then
            _pre_sid="${_next:l}"
          fi
        fi
        (( _i += 2 ))
        continue
        ;;
      -r=*|--resume=*|--conversation=*)
        _next="${_arg#*=}"
        if [[ "$_next" =~ $_uuid_re ]]; then
          _pre_sid="${_next:l}"
        fi
        ;;
    esac
    (( _i++ ))
  done

  _CC_PINNED_TITLE=""
  _cc_set_tty_title "agy"
  local mark="$CC_MARK_DIR/$$"
  if [[ -n "$_pre_sid" ]]; then
    print -r -- "$PWD"$'\n'"agy"$'\n'"$_pre_sid" > "$mark"
  else
    print -r -- "$PWD"$'\n'"agy" > "$mark"
  fi
  CC_MARK_FILE="$mark" command agy "$@"
  local _rc=$?
  local _sid=""
  if [[ -f "$mark" ]]; then
    _sid="$(sed -n 3p "$mark" 2>/dev/null)"
    rm -f "$mark"
  fi
  [[ -n "$_sid" ]] || _sid="$_pre_sid"
  _cc_finish_session "agy" "$_sid"
  return $_rc
}

_cc_resume_with_profile() {
  local _sid="$1" _prof="${2:-default}"
  local _personal_dir="${CC_PERSONAL_DIR:-$HOME/.claude-personal}"
  if [[ "$_prof" == "agy" ]]; then
    agy --resume "$_sid"
  elif [[ "$_prof" == "personal" ]]; then
    CLAUDE_CONFIG_DIR="$_personal_dir" claude --resume "$_sid"
  else
    CLAUDE_CONFIG_DIR="" claude --resume "$_sid"
  fi
}

ccr() {
  if [[ -z "${_CC_LAST_SID:-}" ]]; then
    print -u2 "No parked session in this tab. Run 'cc-open' to browse all sessions."
    return 1
  fi
  _cc_resume_with_profile "$_CC_LAST_SID" "${_CC_LAST_PROFILE:-default}"
}

cc-open() {
  [[ -x "$HOME/.local/bin/cc-hub" ]] && "$HOME/.local/bin/cc-hub" sync
  open "${CC_HUB_HTML:-$HOME/ClaudeSessions.html}"
}

# Ghostty URLランチャーからのセッション起動フック
if [[ -o interactive && -n "${CC_LAUNCH_SID:-}" ]]; then
  () {
    local _lsid="$CC_LAUNCH_SID" _lprof="${CC_LAUNCH_PROFILE:-default}"
    unset CC_LAUNCH_SID CC_LAUNCH_PROFILE
    _cc_resume_with_profile "$_lsid" "$_lprof"
  }
fi
