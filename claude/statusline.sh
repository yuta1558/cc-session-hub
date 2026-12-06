#!/usr/bin/env bash
# Claude Code statusline (account badge, model/effort, context bar, 5h/7d rate limits, git branch)

input=$(cat)
US=$'\x1f'   # Unit separator so empty fields do not collapse

fields=$(printf '%s' "$input" | jq -r '
  [ .model.display_name,
    .effort.level,
    .context_window.used_percentage,
    .rate_limits.five_hour.used_percentage,
    .rate_limits.five_hour.resets_at,
    .rate_limits.seven_day.used_percentage,
    .rate_limits.seven_day.resets_at,
    (((.workspace.current_dir // "") | if . == "" then null else . end) // .cwd)
  ] | map(. // "" | tostring) | join("\u001f")' 2>/dev/null)
if [[ $? -ne 0 || -z "$fields" ]]; then
  echo "statusline: JSON parse error"; exit 0
fi
IFS=$US read -r model effort ctx five five_r seven seven_r dir <<<"$fields"

e=$'\e'
reset="${e}[0m"
dim="${e}[2m"
sep=" ${dim}│${reset} "

color_pct() {  # $1 = integer usage percentage
  if   (( $1 >= 85 )); then printf '%s' "${e}[31m"
  elif (( $1 >= 70 )); then printf '%s' "${e}[33m"
  else                      printf '%s' "${e}[32m"; fi
}
round() { printf '%.0f' "$1"; }

# Date formatting (supports both macOS BSD date and Linux GNU date)
fmt_epoch() {  # $1 = epoch seconds, $2 = strftime format
  date -r "$1" +"$2" 2>/dev/null || date -d "@$1" +"$2"
}
fmt_md() {     # $1 = epoch seconds -> M/d (no zero padding)
  local md m d
  md=$(fmt_epoch "$1" '%m %d'); m=${md% *}; d=${md#* }
  printf '%s' "$((10#$m))/$((10#$d))"
}

now=$(date +%s)
parts=()

# Active account badge (env override > organizationType > CLAUDE_CONFIG_DIR fallback)
if [[ -n "${CC_PROFILE_BADGE:-}" ]]; then
  case "$CC_PROFILE_BADGE" in
    CORP) parts+=("${e}[44;97m CORP ${reset}") ;;
    PERS) parts+=("${e}[45;97m PERS ${reset}") ;;
    *)    parts+=("${e}[100;97m ${CC_PROFILE_BADGE} ${reset}") ;;
  esac
else
  cfg_dir="${CLAUDE_CONFIG_DIR:-$HOME}"
  cfg_file="$cfg_dir/.claude.json"
  org=""
  if [[ -f "$cfg_file" ]]; then
    org=$(jq -r '.oauthAccount.organizationType // ([.. | objects | .organizationType? // empty][0]) // empty' "$cfg_file" 2>/dev/null)
  fi
  case "$org" in
    claude_team) parts+=("${e}[44;97m CORP ${reset}") ;;
    claude_max)  parts+=("${e}[45;97m PERS ${reset}") ;;
    *)
      if [[ "${CLAUDE_CONFIG_DIR:-}" == *claude-personal* ]]; then
        parts+=("${e}[45;97m PERS ${reset}")
      elif [[ -n "$org" ]]; then
        parts+=("${e}[100;97m ${org} ${reset}")
      fi
      ;;
  esac
fi

# Model & effort
if [[ -n "$model" ]]; then
  if [[ -n "$effort" ]]; then parts+=("${e}[36m${model}${reset} ${dim}·${reset} ${effort}")
  else parts+=("${e}[36m${model}${reset}"); fi
fi

# Context window usage bar
if [[ -n "$ctx" ]]; then
  p=$(round "$ctx")
  filled=$(( p * 10 / 125 )); (( filled > 8 )) && filled=8   # floor(p / 12.5)
  bar=""
  for ((i=0; i<8; i++)); do
    if (( i < filled )); then bar+="█"; else bar+="░"; fi
  done
  parts+=("ctx $(color_pct "$p")${bar} ${p}%${reset}")
fi

# Rate limits (5-hour / 7-day)
rl=()
if [[ -n "$five" ]]; then
  v=$(round "$five")
  rt=""
  if [[ -n "$five_r" ]]; then
    r=${five_r%.*}; rem=$(( r - now ))
    if (( rem > 0 && rem < 3600 )); then
      rt="${dim}→あと$(( (rem + 59) / 60 ))分${reset}"          # Show remaining minutes when under 1h
    else
      rt="${dim}→$(fmt_epoch "$r" '%H:%M')${reset}"
    fi
  fi
  rl+=("5h $(color_pct "$v")${v}%${reset}${rt}")
fi
if [[ -n "$seven" ]]; then
  v=$(round "$seven")
  rt=""
  if [[ -n "$seven_r" ]]; then
    r=${seven_r%.*}; rem=$(( r - now ))
    if (( rem > 0 && rem < 86400 )); then                        # Include time when under 24h
      if [[ "$(fmt_epoch "$r" '%Y%m%d')" == "$(fmt_epoch "$now" '%Y%m%d')" ]]; then
        rt="${dim}→$(fmt_epoch "$r" '%H:%M')${reset}"
      else
        rt="${dim}→$(fmt_md "$r") $(fmt_epoch "$r" '%H:%M')${reset}"
      fi
    else
      rt="${dim}→$(fmt_md "$r")${reset}"
    fi
  fi
  rl+=("7d $(color_pct "$v")${v}%${reset}${rt}")
fi
if (( ${#rl[@]} > 0 )); then
  joined="${rl[0]}"
  for ((i=1; i<${#rl[@]}; i++)); do joined+=" / ${rl[i]}"; done
  parts+=("$joined")
fi

# Working directory (with git branch and dirty marker *)
if [[ -n "$dir" ]]; then
  seg="${e}[34m$(basename "$dir")${reset}"
  if [[ -d "$dir" ]]; then
    g() { git --no-optional-locks -C "$dir" "$@" 2>/dev/null; }
    br=$(g symbolic-ref --quiet --short HEAD) || br=$(g rev-parse --short HEAD)
    if [[ -n "$br" ]]; then
      dirty=""
      [[ -n "$(g status --porcelain --untracked-files=no | head -n 1)" ]] && dirty="${e}[33m*${reset}"
      seg+=" ${dim}(${reset}${br}${dirty}${dim})${reset}"
    fi
  fi
  parts+=("$seg")
fi

# Render output
out=""
for ((i=0; i<${#parts[@]}; i++)); do
  (( i > 0 )) && out+="$sep"
  out+="${parts[i]}"
done
printf '%s\n' "$out"
