#!/usr/bin/env bash
# resets-toggle.sh — shows, sets or toggles the 5h/7d reset times (statusline.json resets / resets_format), keeps
# settings.json statusLine.refreshInterval in step with the countdown format, and bumps the statusLine command nonce
# so Claude Code re-runs the status line at once. Shared by the statusline-resets command, its key chord and the
# claude-statusline:// click handler. Twin of resets-toggle.ps1: same flags, exit codes, output and files.
set -u

Usage() {
  cat <<'EOF'
Usage: resets-toggle.sh -g|--get | -s|--set on|off|toggle [-t|--slot 5h|7d] | -f|--format clock|countdown | -y|--sync | -u|--url <uri> | -r|--redraw | -e|--settle <sid:token> | -h|--help

  -g, --get                    Print the current state.
  -s, --set on|off|toggle      Show, hide or toggle the reset times.
  -t, --slot 5h|7d             With --set: only this slot. Without it, both (toggle hides both if either shows).
  -f, --format clock|countdown Pick the format (also shows the reset times).
  -y, --sync                   Reconcile settings.json refreshInterval with statusline.json; silent.
  -u, --url <uri>              Toggle one slot from a claude-statusline://toggle?slot=5h|7d[&profile=<name>] click.
  -r, --redraw                 Make Claude Code re-run the status line now; silent.
  -e, --settle <sid:token>     Finish a resize: turn that session's status dot green, then grey; silent.
  -h, --help                   Show help.

Config dir: CLAUDE_CONFIG_DIR, else ~/.claude; a --url profile selects ~/.claude-<name>.
Exit codes: 0 ok, 1 refused, 2 usage.
EOF
}
usage_fail() { Usage >&2; exit 2; }

root=$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)
# shellcheck source=../config/constants.sh
. "$root/config/constants.sh"
# shellcheck source=../config/load-identity.sh
. "$root/config/load-identity.sh"
load_identity "$root/config/identity.env"

action= value= slot= n=0
while (($#)); do
  case "$1" in
    -h|--help) Usage; exit 0 ;;
    -g|--get) action=get ;;
    -y|--sync) action=sync ;;
    -r|--redraw) action=redraw ;;
    -s|--set|-f|--format|-u|--url|-e|--settle)
      [[ $# -ge 2 ]] || usage_fail
      case "$1" in -s|--set) action=set ;; -f|--format) action=format ;; -e|--settle) action=settle ;; *) action=url ;; esac
      value=$2; shift ;;
    -t|--slot) [[ $# -ge 2 && $2 =~ ^(5h|7d)$ && -z $slot ]] || usage_fail; slot=$2; shift 2; continue ;;
    *) usage_fail ;;
  esac
  n=$((n + 1)); shift
done
[[ $n -eq 1 && ( -z $slot || $action == set ) ]] || usage_fail
case "$action:$value" in set:on|set:off|set:toggle|format:clock|format:countdown|get:|sync:|url:*|redraw:|settle:*) ;; *) usage_fail ;; esac

cfg=${CLAUDE_CONFIG_DIR:-$HOME/.claude}
ri=$RESETS_COUNTDOWN_STATUS_LINE_REFRESH_INTERVAL_SECONDS

# Follow links so a dotfiles-managed file keeps its link (shared helper).
resolve() { local t=$1 n=0 d; if readlink -f / >/dev/null 2>&1; then readlink -f "$t"; return; fi; while [[ -L $t && $n -lt 32 ]]; do d=$(dirname "$t"); t=$(readlink "$t"); [[ $t == /* ]] || t=$d/$t; n=$((n+1)); done; printf '%s' "$t"; }

# Temp file beside the target, original mode carried over, then rename. $3 (optional) is a digest the target must
# still have at the last instant.
atomic_write() {
  local dst=$1 tmp mode
  tmp=$(mktemp "${dst%/*}/.${dst##*/}.XXXXXX") || return 1
  printf '%s\n' "$2" >"$tmp" || { rm -f "$tmp"; return 1; }
  if [[ -e $dst ]]; then
    mode=$(stat -c %a "$dst" 2>/dev/null || stat -f %OLp "$dst" 2>/dev/null); [[ -n $mode ]] && chmod "$mode" "$tmp"
  fi
  if [[ -n ${3:-} && $(cksum <"$dst") != "$3" ]]; then rm -f "$tmp"; return 3; fi
  mv -f "$tmp" "$dst" || { rm -f "$tmp"; return 1; }
}

# ---- --url: validate, then run --set toggle for its slot against the URL's profile and log the outcome ----
if [[ $action == url ]]; then
  case "$value" in *$'\r'*|*$'\n'*) printf 'resets-toggle.sh: invalid URL\n' >&2; exit 2 ;; esac
  [[ $value =~ $RESETS_TOGGLE_URL_SCHEME_TOGGLE_SLOT_5H_OR_7D_OPTIONAL_PROFILE_FULL_MATCH ]] || { printf 'resets-toggle.sh: invalid URL\n' >&2; exit 2; }
  slot=${BASH_REMATCH[1]}
  profile=${BASH_REMATCH[2]#&profile=}
  # The renderer drops the profile only for ~/.claude; the handler's own CLAUDE_CONFIG_DIR is not the session's.
  cfg=$HOME/.claude
  if [[ -n $profile ]]; then
    cfg=$HOME/.claude-$profile
    [[ $profile != *..* && -d $cfg ]] || { printf 'resets-toggle.sh: no such profile directory\n' >&2; exit 2; }
  fi
  { err=$(CLAUDE_CONFIG_DIR=$cfg "$BASH" "${BASH_SOURCE[0]}" --set toggle --slot "$slot" 2>&1 1>&3 3>&-); rc=$?; } 3>&1
  [[ -n $err ]] && printf '%s\n' "$err" >&2
  tail_text=$(printf '%s' "$err" | tr '\r\n' '  ')
  ((${#tail_text} > 200)) && tail_text=${tail_text:${#tail_text}-200}
  log_dir=$cfg/$LAUNCHER_HOME log=$cfg/$LAUNCHER_HOME/url-handler.log
  [[ -e $log ]] && log=$(resolve "$log")
  { mkdir -p "$log_dir" && atomic_write "$log" "$({ [[ -f $log ]] && cat "$log"; printf '%s %s%s\n' "$(date -u +%Y-%m-%dT%H:%M:%SZ)" "$rc" "${tail_text:+ $tail_text}"; } | tail -n 50)"; } 2>/dev/null ||
    printf 'resets-toggle.sh: cannot write %s\n' "$log" >&2
  exit "$rc"
fi

# ---- status dot: pending (red) before anything else, done (green) as the last move, grey after indicator.done_seconds ----
ind_dir=${XDG_CACHE_HOME:-$HOME/.cache}/claude-statusline/indicator
dot_on=1 seconds=$INDICATOR_DEFAULT_DONE_SECONDS
[[ -r $cfg/statusline.json ]] && read -r dot_on seconds < <(jq -r --argjson d "$seconds" '.indicator as $i | "\(if $i.enabled == false then 0 else 1 end) \($i.done_seconds // $d)"' "$cfg/statusline.json" 2>/dev/null)
[[ $dot_on == 0 || -n ${CLAUDE_STATUSLINE_NO_INDICATOR:-} ]] && dot_on=0 || dot_on=1
[[ $seconds =~ $NON_NEGATIVE_INTEGER_DIGITS_ONLY ]] || seconds=$INDICATOR_DEFAULT_DONE_SECONDS
redraw() { "$BASH" "${BASH_SOURCE[0]}" --redraw >/dev/null 2>&1; }
# Green stays done_seconds as seen: the redraw back to grey lags by about what the green one took, so the wait is that
# much shorter. It ends here, unless a newer action has written over it.
done_line() { printf 'done %s %s' $(($(date +%s) + seconds + INDICATOR_DONE_EXPIRY_GRACE_SECONDS)) $$; }
grey_after() {
  local line= i rest=$((seconds * 10))
  for ((i = 0; i < INDICATOR_ACK_WAIT_TENTHS; i++)); do [[ -e $ind_dir/ack ]] && { rest=$((rest - i)); break; }; sleep 0.1; done
  ((rest > 0)) && sleep "$((rest / 10)).$((rest % 10))"
  [[ -r $1 ]] && read -r line <"$1"; [[ $line == "$2" ]] && rm -f "$1" && redraw; }

if [[ $action == settle ]]; then
  [[ $value =~ $INDICATOR_SETTLE_ARGUMENT_SESSION_ID_COLON_TOKEN ]] || usage_fail
  state_file=$ind_dir/${BASH_REMATCH[1]} token=${BASH_REMATCH[2]}
  sleep "$INDICATOR_RESIZE_SETTLE_SECONDS"
  # A later resize wrote its own token: that render's --settle owns the dot now.
  kind= t=; [[ -r $state_file ]] && read -r kind _ t <"$state_file"
  [[ $kind == pending && $t == "$token" ]] || exit 0
  rm -f "$ind_dir/ack"; line=$(done_line); printf '%s\n' "$line" >"$state_file"
  redraw; grey_after "$state_file" "$line"
  exit 0
fi

pending=0
if [[ $action == set || $action == format ]] && ((dot_on)) && mkdir -p "$ind_dir" 2>/dev/null; then
  rm -f "$ind_dir/ack"
  printf 'pending %s\n' "$(date +%s)" >"$ind_dir/action" && pending=1
  # A refused action is not complete: drop the red dot rather than show green.
  trap '((pending)) && rm -f "$ind_dir/action" && redraw' EXIT
  redraw
  # Wait until a render has drawn the red dot, or the action would overtake it. Only our status line can draw it.
  if grep -q -- -statusline "$cfg/settings.json" 2>/dev/null; then
    for ((i = 0; i < INDICATOR_ACK_WAIT_TENTHS; i++)); do [[ -e $ind_dir/ack ]] && { sleep 0.3; break; }; sleep 0.1; done
  fi
fi

# ---- statusline.json ----
sl=$cfg/statusline.json
[[ -e $sl ]] && sl=$(resolve "$sl")
if [[ -e $sl ]]; then
  # Slurp: exactly one document, and it is an object ({} {} is a stream, not a config).
  current=$(jq -se 'if length == 1 and (.[0] | type) == "object" then .[0] else error end' "$sl" 2>/dev/null) || { printf 'resets-toggle.sh: %s is not a JSON object; left unchanged\n' "$sl" >&2; exit 1; }
else
  current='{}'
fi
# .resets is a boolean for both slots, or {"five_hour": …, "seven_day": …}; a missing key means shown.
defs='def on($k): if (.resets | type) == "object" then .resets[$k] != false else .resets != false end;
  def put($a; $b): .resets = (if $a == $b then $a else {five_hour: $a, seven_day: $b} end); '
case "$action:$value:$slot" in
  set:on:) filter='put(true; true)' ;;
  set:off:) filter='put(false; false)' ;;
  set:toggle:) filter='((on("five_hour") or on("seven_day")) | not) as $v | put($v; $v)' ;;
  set:on:5h) filter='put(true; on("seven_day"))' ;;
  set:off:5h) filter='put(false; on("seven_day"))' ;;
  set:toggle:5h) filter='put(on("five_hour") | not; on("seven_day"))' ;;
  set:on:7d) filter='put(on("five_hour"); true)' ;;
  set:off:7d) filter='put(on("five_hour"); false)' ;;
  set:toggle:7d) filter='put(on("five_hour"); on("seven_day") | not)' ;;
  format:*) filter='put(true; true) | .resets_format = $f' ;;
  *) filter='.' ;;
esac
next=$(jq --arg f "$value" "$defs$filter" <<<"$current")
changed=0
if [[ $next != "$current" || ! -e $sl ]] && [[ $filter != . ]]; then
  mkdir -p "${sl%/*}" && atomic_write "$sl" "$next" || { printf 'resets-toggle.sh: cannot write %s\n' "$sl" >&2; exit 1; }
  changed=1
fi
[[ $action == redraw ]] && changed=1
# Booleans are read without jq //, which treats false as absent.
read -r state five seven < <(jq -r "$defs"'(if on("five_hour") then "on" else "off" end) as $a | (if on("seven_day") then "on" else "off" end) as $b
  | "\(if $a == "off" and $b == "off" then "off" elif .resets_format == "countdown" then "countdown" else "clock" end) \($a) \($b)"' <<<"$next")

# ---- settings.json: refreshInterval for the countdown, plus a nonce bump when statusline.json changed ----
unowned=0
reconcile() {
  local st=$cfg/settings.json raw base before new ms nonce=
  [[ -e $st ]] || return 0
  st=$(resolve "$st")
  before=$(cksum <"$st")
  jq -se 'length == 1' "$st" >/dev/null 2>&1 || { printf 'resets-toggle.sh: %s is not valid JSON; left unchanged\n' "$st" >&2; return 0; }
  # A root or statusLine that is not an object, or a non-string command, reads as "" (unowned), as in the ps1 twin.
  raw=$(jq -r 'if type == "object" then (.statusLine | objects | .command | strings) // "" else "" end' "$st")
  base=${raw% # bsl-cols=*}; [[ $raw =~ $NONCE_SUFFIX_SPACE_HASH_BSL_COLS_EQUALS_DIGITS_AT_END ]] || base=$raw
  # Same ownership test as scripts/install.sh.
  if [[ -z $base || ! ( $base =~ $OWNED_COMMAND_MENTIONS_CLAUDE_OR_LEGACY_BRAISENLY_STATUSLINE || $base == 'bash ~/.claude/statusline-dispatcher.sh' ) ]]; then
    unowned=1; return 0
  fi
  if ((changed)); then
    ms=$(date +%s%3N); [[ $ms =~ ^[0-9]+$ ]] || ms=$(date +%s)000
    [[ $raw == *" # bsl-cols=$ms" ]] && ms=$((ms + 1))
    nonce=" # bsl-cols=$ms"
  fi
  new=$(jq --argjson cd "$([[ $state == countdown ]] && echo true || echo false)" --argjson ri "$ri" --arg n "$nonce" --arg re "$NONCE_SUFFIX_SPACE_HASH_BSL_COLS_EQUALS_DIGITS_AT_END" '
    (if $cd and (.statusLine | has("refreshInterval") | not) then .statusLine.refreshInterval = $ri
     elif ($cd | not) and .statusLine.refreshInterval == $ri then .statusLine |= del(.refreshInterval)
     else . end)
    | if $n != "" then .statusLine.command |= (sub($re; "") + $n) else . end' "$st") || return 0
  [[ $new == "$(jq . "$st")" ]] && return 0
  # ponytail: digest recheck only; concurrent CC write between recheck and move can be lost
  atomic_write "$st" "$new" "$before"
}
done_now=0
if ((pending)); then
  rm -f "$ind_dir/ack"; line=$(done_line); printf '%s\n' "$line" >"$ind_dir/action"
  pending=0 changed=1 done_now=1
fi
if [[ $action != get ]]; then
  for _ in 1 2 3; do reconcile; r=$?; [[ $r -eq 3 ]] || break; done
  [[ $r -eq 3 ]] && printf 'resets-toggle.sh: settings.json kept changing; refreshInterval/nonce not applied\n' >&2
fi

# Grey again later, detached: the caller gets control back now.
((done_now)) && { (grey_after "$ind_dir/action" "$line") >/dev/null 2>&1 </dev/null & }
[[ $action == sync || $action == redraw ]] && exit 0
what='Reset times on'; [[ $five == "$seven" ]] || what="5h reset time $five, 7d $seven"
case $state in
  off) msg='Reset times off.' ;;
  clock) msg="$what (clock)." ;;
  *) msg="$what (countdown); status line refreshes every ${ri}s." ;;
esac
((unowned)) && [[ $action != get ]] && msg+=" statusLine is not $PLUGIN_NAME's; set statusLine.refreshInterval ≤ $ri yourself to keep the countdown current."
printf '%s\n' "$msg"
