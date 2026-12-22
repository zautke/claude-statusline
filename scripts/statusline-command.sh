#!/usr/bin/env bash
set -u

_root=$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)
# shellcheck source=../config/constants.sh
. "$_root/config/constants.sh"
# shellcheck source=../config/load-identity.sh
. "$_root/config/load-identity.sh"; load_identity "$_root/config/identity.env"

Usage() {
  printf '%s\n' 'Usage: statusline-command.sh [-h|--help] [-r|--refresh-fable]'
}

mode=render
while (($#)); do
  case "$1" in
    -h|--help) Usage; exit 0 ;;
    -r|--refresh-fable) mode=refresh ;;
    *) Usage >&2; exit 2 ;;
  esac
  shift
done

config_dir=${CLAUDE_CONFIG_DIR:-$HOME/.claude}
config_file=$config_dir/statusline.json
cache_dir=${XDG_CACHE_HOME:-$HOME/.cache}/claude-statusline
cache_file=$cache_dir/fable.json
default_segments='["model","profile","cwd","context","compact","disk","tmp","five_hour","seven_day","fable"]'

valid_config() {
  [[ -r "$config_file" ]] || return 1
  jq -e '
    def known: ["model","profile","cwd","context","compact","disk","tmp","five_hour","seven_day","fable"];
    (.segments // known) as $s |
    ($s|type)=="array" and ($s|all(type=="string" and IN(known[]))) and (($s|unique|length)==($s|length)) and
    ((.labels//{})|to_entries|all(.value|type=="string")) and
    ((.widths//{})|to_entries|all(.value|type=="number" and floor==. and .>=1 and .<=128)) and
    ((.fit|if .==null then {} else . end)|type=="object") and
    ((.fit.reserve|if .==null then 0 else . end)|type=="number" and floor==. and .>=0 and .<=200) and ((.fit.min_bar_cells|if .==null then 3 else . end)|type=="number" and floor==. and .>=1 and .<=128) and ((.fit.rows|if .==null then 1 else . end)|IN(1,2)) and
    ((.indicator|if .==null then {} else . end)|type=="object" and ((.enabled|if .==null then true else . end)|type=="boolean") and ((.done_seconds|if .==null then 3 else . end)|type=="number" and floor==. and .>=1 and .<=3600)) and
    ((.style|if .==null then "bar" else . end)|IN("bar","ring")) and ((.ring.grey|if .==null then 76 else . end)|type=="number" and floor==. and .>=0 and .<=255) and ((.ring.mode|if .==null then "auto" else . end)|IN("auto","color","lab5","slice8","unicode")) and
    ((.resets|if .==null then true else . end)|type=="boolean" or (type=="object" and (keys-["five_hour","seven_day"]|length==0) and all(.[];type=="boolean"))) and ((.displayCompactionWhenAutoIsOff|if .==null then true else . end)|type=="boolean") and ((.resets_format|if .==null then "clock" else . end)|IN("clock","countdown")) and
    ((.fit.ladder|if .==null then [] else . end)|type=="array" and all(IN("compact_int","compact_word","compact_no_count","resets","disk_label","compact_short","ctx_int","no_parens","disk_int","ctx_no_total","no_free","fable_short","disk_value","ctx_no_used","fable_label","fable_segment","seven_label","five_label","ctx_label","compact_label","compact_segment","seven_segment","five_segment"))) and
    ((.fable.refresh_seconds//600)>=60) and ((.fable.max_stale_seconds//86400)>=60)
  ' "$config_file" >/dev/null 2>&1
}
if valid_config; then cfg=$config_file; else cfg=; fi

get_cfg() {
  local expr=$1 fallback=$2
  if [[ -n "$cfg" ]]; then jq -r "$expr // $fallback" "$cfg"; else jq -nr "$fallback"; fi
}
get_label() {
  if [[ -n "$cfg" ]]; then jq -r --arg k "$1" --arg d "$2" '.labels[$k]//$d' "$cfg"; else printf '%s\n' "$2"; fi
}
get_width() {
  if [[ -n "$cfg" ]]; then jq -r --arg k "$1" --argjson d "$2" '.widths[$k]//$d' "$cfg"; else printf '%s\n' "$2"; fi
}

refresh_seconds=$(get_cfg '.fable.refresh_seconds' '600')
max_stale=$(get_cfg '.fable.max_stale_seconds' '86400')
fable_model=$(get_cfg '.fable.model' '"Fable"')
fit_reserve=$(get_cfg '.fit.reserve' '0')
# Indicator style: bar | ring. A ring is two code points in two cells (laboratory font Statusline Rings Lab5): the
# unfilled remainder at U+FF000+p in a neutral grey, then the filled arc at U+FF080+p in the heat colour.
# ponytail: lab code points and a stored grey; the release font's block and a grey computed from the terminal
# background replace both (kb: claude-statusline radial indicators laboratory ledger).
indicator_style=$(get_cfg '.style' '"bar"'); ring_grey=$(get_cfg '.ring.grey' '76')
# ring.mode slice8 (Nerd Font pie, 9 steps) and unicode (5 steps) are one cell in the heat colour. auto keeps lab5 except
# in Windows Terminal, which gives a glyph's overhang the next cell's colour and splits the two-tone ring by column (kb
# radial indicators laboratory ledger, E-W3); there auto is unicode.
# color is lab5's ring as one colour glyph and a space, for Windows Terminal with the font Statusline Rings Win.
# ponytail: no font detection on this side (the PowerShell twin reads the Windows Terminal profile's font.face); set
# ring.mode to color or slice8 under WSL.
ring_mode=$(get_cfg '.ring.mode' '"auto"')
[[ $ring_mode == auto ]]&&{ if [[ -n ${WT_SESSION:-} ]]; then ring_mode=unicode; else ring_mode=lab5; fi; }
min_bar_cells=$(get_cfg '.fit.min_bar_cells' '3')
# Reset times: clock | countdown, and whether each slot shows its own (resets: a boolean for both, or an object per slot; a
# missing key means shown). No jq // on .resets: it treats false as absent.
resets_mode=clock five_on=true seven_on=true
[[ -n "$cfg" ]]&&read -r resets_mode five_on seven_on < <(jq -r 'def on($k): if (.resets|type)=="object" then .resets[$k]!=false else .resets!=false end; "\(.resets_format // "clock") \(on("five_hour")) \(on("seven_day"))"' "$cfg")

oauth_token() {
  if [[ -n "${CLAUDE_CODE_OAUTH_TOKEN:-}" ]]; then printf '%s' "$CLAUDE_CODE_OAUTH_TOKEN"; return; fi
  if [[ $(uname -s 2>/dev/null) == Darwin ]] && command -v security >/dev/null; then
    local value
    value=$(security find-generic-password -s 'Claude Code-credentials' -w 2>/dev/null || true)
    if [[ -n "$value" ]]; then
      if jq -e . >/dev/null 2>&1 <<<"$value"; then jq -r '.claudeAiOauth.accessToken//.accessToken//empty' <<<"$value"; else printf '%s' "$value"; fi
      return
    fi
  fi
  local file=$config_dir/.credentials.json
  [[ -r "$file" ]] || file=$HOME/.claude/.credentials.json
  [[ -r "$file" ]] && jq -r '.claudeAiOauth.accessToken//.accessToken//empty' "$file" 2>/dev/null
}

refresh_fable() (
  mkdir -p "$cache_dir" 2>/dev/null || return 0
  local lock=$cache_dir/refresh.lock next_file=$cache_dir/next_refresh headers=$cache_dir/headers.$$ now next mtime token response pct reset tmp retry
  now=$(date +%s)
  if ! mkdir "$lock" 2>/dev/null; then
    # A refresh killed mid-flight (statusline timeout) never runs its EXIT trap; reclaim its lock.
    # GNU stat first: on Linux `stat -f` means filesystem status and would not yield an mtime.
    mtime=$(stat -c %Y "$lock" 2>/dev/null || stat -f %m "$lock" 2>/dev/null || printf "$now")
    # ponytail: rmdir+mkdir is not atomic; two renders racing on one stale lock can both refresh once.
    ((now-mtime>60)) && rmdir "$lock" 2>/dev/null && mkdir "$lock" 2>/dev/null || return 0
  fi
  trap 'rmdir "$lock" 2>/dev/null; rm -f "$headers"' EXIT
  next=$(cat "$next_file" 2>/dev/null); [[ $next =~ ^[0-9]+$ ]] && ((now<next)) && return 0
  token=$(oauth_token); [[ -n "$token" ]] || return 0
  # Claim the slot before the request so a failure backs off instead of retrying on every render.
  printf '%s' $((now+refresh_seconds)) >"$next_file"
  if ! response=$(printf 'Authorization: Bearer %s\n' "$token" | curl -fsS -D "$headers" --max-time 8 -H @- -H 'anthropic-beta: oauth-2025-04-20' -H 'Accept: application/json' -H 'User-Agent: claude-code/claude-statusline' "${CLAUDE_STATUSLINE_USAGE_URL:-https://api.anthropic.com/api/oauth/usage}" 2>/dev/null); then
    retry=$(tr -d '\r' <"$headers" 2>/dev/null | awk -F': *' 'tolower($1)=="retry-after"{print $2}' | tail -1)
    [[ $retry =~ ^[0-9]+$ ]] && ((retry>refresh_seconds)) && printf '%s' $((now+retry)) >"$next_file"
    return 0
  fi
  pct=$(jq -r --arg m "$fable_model" '([(.limits // .cachedUsageUtilization.utilization.limits // [])[]?|select(.kind=="weekly_scoped")|select(((.scope.model.display_name//.scope.model//.model//"")|ascii_downcase|startswith($m|ascii_downcase)))][0]|.percent//.used_percentage//.utilization//.usage_percentage)//.fable.percent//.fable.used_percentage//.weekly_fable.percent//.weekly_fable.used_percentage//.seven_day_fable.percent//.seven_day_fable.used_percentage//empty' <<<"$response" 2>/dev/null)
  reset=$(jq -r --arg m "$fable_model" '([(.limits // .cachedUsageUtilization.utilization.limits // [])[]?|select(.kind=="weekly_scoped")|select(((.scope.model.display_name//.scope.model//.model//"")|ascii_downcase|startswith($m|ascii_downcase)))][0]|.resets_at//.reset_at)//.fable.resets_at//.weekly_fable.resets_at//.seven_day_fable.resets_at//empty' <<<"$response" 2>/dev/null)
  [[ $pct =~ ^[0-9]+([.][0-9]+)?$ ]] || return 0
  tmp=$cache_file.tmp.$$
  jq -n --argjson p "$pct" --arg r "$reset" --arg m "$fable_model" --argjson at "$now" '{used_percentage:$p,resets_at:$r,model:$m,fetched_at:$at}' >"$tmp" && mv "$tmp" "$cache_file"
)

if [[ $mode == refresh ]]; then refresh_fable; exit 0; fi
[[ -n ${CLAUDE_STATUSLINE_DISABLE_REFRESH:-} ]] || (refresh_fable) >/dev/null 2>&1 &

# Walk up the parent chain to the Claude Code process; its pty is the live source of the terminal width.
claude_pid=; _p=$PPID; for _i in 1 2 3 4 5 6; do _c=$(ps -o comm= -p "$_p" 2>/dev/null); [[ ${_c##*/} == claude* ]] && { claude_pid=$_p; break; }; _p=$(ps -o ppid= -p "$_p" 2>/dev/null | tr -d ' '); [[ ${_p:-0} -gt 1 ]] || break; done
# Live width: the pty ioctl is current at the instant we render; COLUMNS from Claude Code can lag a resize by one render.
live_cols=; if [[ -n $claude_pid && -z ${CLAUDE_STATUSLINE_NO_LIVE_COLS:-} ]]; then _t=$(ps -o tty= -p "$claude_pid" 2>/dev/null | tr -d ' '); [[ -n $_t && $_t != '??' && -r /dev/$_t ]] && live_cols=$(stty size </dev/$_t 2>/dev/null | awk '{print $2}'); fi
[[ $live_cols =~ ^[0-9]+$ && $live_cols -gt 0 ]] && COLUMNS=$live_cols

input=$(cat)
# Timing trace, enabled by touching $cache_dir/trace: when each render started and what width it saw.
[[ -e $cache_dir/trace ]] && printf '%s render COLUMNS=%s live=%s\n' "$(date +%s.%N)" "${COLUMNS:-}" "${live_cols:-}" >>"$cache_dir/trace"
if [[ -n ${NO_COLOR:-} ]]; then reset= model_color= label_color= sep_color= value_color=
else reset=$'\033[0m'; model_color=$'\033[1;38;5;75m'; label_color=$'\033[38;5;240m'; sep_color=$'\033[38;5;237m'; value_color=$'\033[38;5;243m'; fi
# Ctrl+click links (OSC 8) over the 5h and 7d percentages (the N% inside the parentheses), built once. None under tmux, WSL or NO_COLOR, without the
# URL-handler marker, or unless the config dir is ~/.claude or ~/.claude-<name> (then &profile=<name>).
link5= link7= link_close=; _d=${config_dir%/} _q=-
if [[ $_d == "$HOME/.claude" ]]; then _q=; elif [[ ${_d%/*} == "$HOME" && ${_d##*/} =~ $CONFIG_DIR_LEAF_DOT_CLAUDE_HYPHEN_PROFILE_NAME_LETTERS_DIGITS_DOT_UNDERSCORE_HYPHEN ]]; then _q="&profile=${BASH_REMATCH[1]}"; fi
if [[ $_q != - && -z ${TMUX+x}${WSL_DISTRO_NAME+x}${NO_COLOR:-} && -e $_d/$LAUNCHER_HOME/url-handler ]]; then
  link_close=$'\033]8;;\033\\'
  link5=$'\033]8;id=bsl-5h;'"$URL_SCHEME://toggle?slot=5h$_q"$'\033\\'
  link7=$'\033]8;id=bsl-7d;'"$URL_SCHEME://toggle?slot=7d$_q"$'\033\\'
fi
unset _d _q

# ${#var} and ${var:0:1} on labels must count characters, not bytes: if the host left us in a byte locale (empty under
# ssh or a GUI launch, C, POSIX, or one that does not exist), switch to a UTF-8 locale that works here. The ${#_g} probe
# proves the locale is usable without forking `locale -a`. Display widths do not depend on it: cells() is byte-safe.
# ponytail: with no working UTF-8 locale at all, a non-ASCII label's first-letter step (fable_short) and the 30-char cwd
# cut-off count bytes; widths stay right. Upgrade path: a byte-safe substring helper if such a host ever appears.
_o=${LC_ALL-} _g='█'
if ((${#_g}!=1)); then case $OSTYPE in darwin*) _c='en_US.UTF-8 C.UTF-8';; *) _c='C.UTF-8 en_US.UTF-8';; esac
  for _l in $_c; do LC_ALL=$_l; ((${#_g}==1))&&break; done; fi
# Pin LC_ALL explicitly: functions below set a temporary `local LC_ALL=C`, and restoring an unset variable is not
# portable across Bash versions, so give it a definite value to come back to.
[[ -n ${LC_ALL:-} ]] || LC_ALL=${LC_CTYPE:-${LANG:-C.UTF-8}}
# The switch is this process's own business: child processes (jq, awk, df) keep the locale they were given.
[[ $LC_ALL == "$_o" ]] || export -n LC_ALL; unset _o _g _c _l
sep="$sep_color ● $reset"
# fmt_tok <tokens> [decimals]: decimal units (1000), the way Claude Code counts tokens; a trailing .0 is dropped.
# The ctx count is total_input_tokens (input, cache reads and writes) plus total_output_tokens, the figure Claude Code
# shows as "N tokens" above the prompt, displayed in these units (361.6K) so the fit ladder's widths hold.
fmt_tok() { awk -v n="$1" -v d="${2:-1}" 'BEGIN{u="";if(n>=1e6){n/=1e6;u="M"}else if(n>=1000){n/=1000;u="K"}else d=0;s=sprintf("%.*f",d,n);sub(/\.0$/,"",s);print s u}'; }
# fmt_bytes <bytes> [decimals]
fmt_bytes() { local b=$1 d=${2:-1}; if ((b>=1073741824)); then awk -v b="$b" -v d="$d" 'BEGIN{printf "%.*fG",d,b/1073741824}'; elif ((b>=1048576)); then awk -v b="$b" -v d="$d" 'BEGIN{printf "%.*fM",d,b/1048576}'; elif ((b>=1024)); then awk -v b="$b" -v d="$d" 'BEGIN{printf "%.*fK",d,b/1024}'; else printf '%dB' "$b"; fi; }
# Gradient colour of a bar cell at position pos (0..100): green, through amber, to red. Sets r g b; no subshell.
heat_rgb() { local pos=$1 p2; if ((pos<=50)); then r=$((40+180*pos/50)) g=$((170-10*pos/50)) b=$((60-60*pos/50)); else p2=$((pos-50)); r=$((220-40*p2/50)) g=$((160-160*p2/50)) b=0; fi; }
# The number always carries the heat colour of its bar tip, bar shown or not.
# $2, when set, is the number to print in the colour of $1.
pct_text() { local p=${2:-$1} r g b; heat_rgb "$1"; if [[ -n ${NO_COLOR:-} ]]; then PCT="$p%"; else printf -v PCT '\033[38;2;%d;%d;%dm%d%%%s' "$r" "$g" "$b" "$p" "$reset"; fi; }
# Sets CH to the UTF-8 bytes of code point $1 (U+0800 and up). printf \x works in Bash 3.2, \U does not.
utf8_char() {
  local c=$1 f
  if ((c<0x10000)); then printf -v f '\\x%02X\\x%02X\\x%02X' $((0xE0|c>>12)) $((0x80|(c>>6&0x3F))) $((0x80|(c&0x3F)))
  else printf -v f '\\x%02X\\x%02X\\x%02X\\x%02X' $((0xF0|c>>18)) $((0x80|(c>>12&0x3F))) $((0x80|(c>>6&0x3F))) $((0x80|(c&0x3F))); fi
  # shellcheck disable=SC2059 # the format is the \x escapes built above
  printf -v CH "$f"
}
# Fit state: bars_off=1 drops every bar; scale_num/scale_den shrink configured widths uniformly.
bars_off=0 scale_num=1 scale_den=1
EIGHTHS=('' ▏ ▎ ▍ ▌ ▋ ▊ ▉)
# $3, when set, is the heat of the whole filled part: a gauge that drains is one colour, reddening as it shrinks.
bar() { # sets BAR; empty when bars are off. No subshells: this runs inside the fit loop.
  local pct=$1 width=$2 heat=${3:-} full i n pos hue r g b cell
  BAR=; ((bars_off))&&return
  width=$((width*scale_num/scale_den)); ((width<1))&&width=1
  ((pct<0))&&pct=0; ((pct>100))&&pct=100
  if [[ $indicator_style == ring && $ring_mode == color && -z ${NO_COLOR:-} ]]; then
    # Both colours are in the font. A draining ring is indexed by the part gone. NO_COLOR gets the unicode ring below.
    if [[ -n $heat ]]; then utf8_char $((RING_COLOR_DRAIN_BASE_CODE_POINT_U_FF180+100-pct)); else utf8_char $((RING_COLOR_FILL_BASE_CODE_POINT_U_FF100+pct)); fi
    BAR="$CH "
    return
  fi
  if [[ $indicator_style == ring && $ring_mode != lab5 ]]; then
    # Nearest step, but only 0 % is empty and only 100 % is full.
    local n
    if [[ $ring_mode == slice8 ]]; then n=$((${#RING_SLICE8_CODE_POINTS_MD_CIRCLE_OUTLINE_THEN_MD_CIRCLE_SLICE_1_TO_8[@]}-1)); else n=$((${#RING_UNICODE_CODE_POINTS_CIRCLE_EMPTY_QUARTER_HALF_THREE_QUARTERS_FULL[@]}-1)); fi
    i=$(((pct*n+50)/100)); if ((pct>0&&pct<100)); then ((i<1))&&i=1; ((i>n-1))&&i=$((n-1)); fi
    if [[ $ring_mode == slice8 ]]; then utf8_char "${RING_SLICE8_CODE_POINTS_MD_CIRCLE_OUTLINE_THEN_MD_CIRCLE_SLICE_1_TO_8[i]}"; else utf8_char "${RING_UNICODE_CODE_POINTS_CIRCLE_EMPTY_QUARTER_HALF_THREE_QUARTERS_FULL[i]}"; fi
    if [[ -n ${NO_COLOR:-} ]]; then BAR=$CH; return; fi
    heat_rgb "${heat:-$pct}"; printf -v BAR '\033[38;2;%d;%d;%dm%s%s' "$r" "$g" "$b" "$CH" "$reset"
    return
  fi
  if [[ $indicator_style == ring ]]; then
    local h3 h4 rem arc grey="$ring_grey;$ring_grey;$ring_grey" hue
    # A draining ring empties clockwise from the top: the arc is the part gone, in grey, and the rest keeps the colour.
    [[ -n $heat ]]&&pct=$((100-pct))
    # UTF-8 of U+FF000+n is F3 BF (80 + n/64) (80 + n%64); printf \x works in Bash 3.2, \U does not.
    printf -v h3 '%02X' $((0x80+pct/64)); printf -v h4 '%02X' $((0x80+pct%64)); printf -v rem "\\xF3\\xBF\\x$h3\\x$h4"
    printf -v h3 '%02X' $((0x80+(128+pct)/64)); printf -v h4 '%02X' $((0x80+(128+pct)%64)); printf -v arc "\\xF3\\xBF\\x$h3\\x$h4"
    if [[ -n ${NO_COLOR:-} ]]; then BAR=$rem$arc; return; fi
    heat_rgb "${heat:-$pct}"; hue="$r;$g;$b"
    if [[ -n $heat ]]; then BAR=$'\033[38;2;'"${hue}m$rem"$'\033[38;2;'"${grey}m$arc$reset"
    else BAR=$'\033[38;2;'"${grey}m$rem"$'\033[38;2;'"${hue}m$arc$reset"; fi
    return
  fi
  # Eighths of a cell. The partial cell and the track share one background, so nothing shows between them. Any use at
  # all draws a sliver, and only 100% fills the bar. Without colour the track is drawn as ░.
  n=$(((pct*width*8+50)/100)); ((pct>0&&n==0))&&n=1; ((pct<100&&n>=width*8))&&n=$((width*8-1))
  full=$((n/8)); cell=${EIGHTHS[n%8]}
  if [[ -n ${NO_COLOR:-} ]]; then
    for ((i=0;i<full;i++)); do BAR+='█'; done; BAR+=$cell
    for ((i=full+(n%8>0);i<width;i++)); do BAR+='░'; done; return
  fi
  BAR=$'\033[48;2;'"$ring_grey;$ring_grey;${ring_grey}m"
  for ((i=0;i<full+(n%8>0);i++)); do
    pos=${heat:-$((i*100/width))}; heat_rgb "$pos"
    printf -v hue '\033[38;2;%d;%d;%dm' "$r" "$g" "$b"
    if ((i<full)); then BAR+="${hue}█"; else BAR+=$hue$cell; fi
  done
  for ((;i<width;i++)); do BAR+=' '; done; BAR+=$reset
}
# Display cells of a string: strip SGR, count characters, then add one more cell for each East Asian Wide or emoji
# code point (user labels, model names, and paths may carry them). Pure bash; the wide scan only runs on exotic text.
# Code point of one UTF-8 character, decoded from its bytes (Bash 3.2's "'$ch" yields only the first byte). Sets cp.
utf8_cp() { local LC_ALL=C c=$1 b0 b1 b2 b3; printf -v b0 '%d' "'${c:0:1}"; ((b0<0))&&b0=$((b0+256))
  case ${#c} in 1) cp=$b0;; 2) printf -v b1 '%d' "'${c:1:1}"; ((b1<0))&&b1=$((b1+256)); cp=$(((b0&0x1F)<<6|(b1&0x3F)));;
    3) printf -v b1 '%d' "'${c:1:1}"; printf -v b2 '%d' "'${c:2:1}"; ((b1<0))&&b1=$((b1+256)); ((b2<0))&&b2=$((b2+256)); cp=$(((b0&0x0F)<<12|(b1&0x3F)<<6|(b2&0x3F)));;
    *) printf -v b1 '%d' "'${c:1:1}"; printf -v b2 '%d' "'${c:2:1}"; printf -v b3 '%d' "'${c:3:1}"; ((b1<0))&&b1=$((b1+256)); ((b2<0))&&b2=$((b2+256)); ((b3<0))&&b3=$((b3+256)); cp=$(((b0&0x07)<<18|(b1&0x3F)<<12|(b2&0x3F)<<6|(b3&0x3F)));; esac; }
cells() {
  # Byte-wise under LC_ALL=C whatever the host locale: no UTF-8 locale is needed for the count, and [[ == ]] and the
  # ${s#...} strips agree on every byte. Each loop also stops unless the strip shrank $s, so it always terminates.
  local LC_ALL=C s=$1 pre rest a b n o=$'\033]8;' st=$'\033\\' bel=$'\a'
  # OSC 8 hyperlinks: drop ESC ] 8 ; params ; uri through its ST (ESC \) or BEL, whichever comes first.
  while [[ $s == *"$o"* ]]; do
    n=${#s}; pre=${s%%"$o"*}; rest=${s#*"$o"}; a=${rest#*"$st"}; b=${rest#*"$bel"}
    if [[ $a != "$rest" && ( $b == "$rest" || ${#a} -ge ${#b} ) ]]; then s=$pre$a; elif [[ $b != "$rest" ]]; then s=$pre$b; else break; fi
    ((${#s}<n))||break
  done
  while [[ $s == *$'\033['*m* ]]; do n=${#s}; pre=${s%%$'\033['*}; rest=${s#*$'\033['}; s=$pre${rest#*m}; ((${#s}<n))||break; done
  # Characters = bytes minus UTF-8 continuation bytes (0x80-0xBF).
  rest=${s//[$'\x80'-$'\xbf']/}
  N=${#rest}; count_wide "$s"; N=$((N+W))
}
# Extra cells for East Asian Wide / emoji characters. Works byte-wise under LC_ALL=C because Bash 3.2's pattern
# matching mangles multibyte characters in a UTF-8 locale; only the non-ASCII bytes are walked, so it stays fast.
count_wide() {
  local LC_ALL=C t i=0 n b0 len cp
  # Assigned after LC_ALL is in effect so the byte-range strip is byte-wise under every locale.
  t=${1//[$'\x01'-$'\x7f']/}
  W=0; n=${#t}
  while ((i<n)); do
    printf -v b0 '%d' "'${t:i:1}"; ((b0<0))&&b0=$((b0+256))
    if ((b0>=0xF0)); then len=4; elif ((b0>=0xE0)); then len=3; elif ((b0>=0xC0)); then len=2; else i=$((i+1)); continue; fi
    utf8_cp "${t:i:len}"; i=$((i+len))
    if ((cp>=0x1100&&cp<=0x115F)) || ((cp>=0x2E80&&cp<=0xA4CF&&cp!=0x303F)) || ((cp>=0xAC00&&cp<=0xD7A3)) || ((cp>=0xF900&&cp<=0xFAFF)) || ((cp>=0xFE30&&cp<=0xFE4F)) || ((cp>=0xFF00&&cp<=0xFF60)) || ((cp>=0xFFE0&&cp<=0xFFE6)) || ((cp>=0x1F300&&cp<=0x1FAFF)) || ((cp>=0x20000&&cp<=0x3FFFD)); then W=$((W+1)); fi
  done
}

model=$(jq -r '.model.display_name//"Claude"' <<<"$input"); used=$(jq -r '.context_window.used_percentage//"null"' <<<"$input"); read -r in_tok total_in < <(jq -r '(.context_window.total_input_tokens//0|floor) as $i|"\($i) \($i+(.context_window.total_output_tokens//0|floor))"' <<<"$input"); ctx=$(jq -r '.context_window.context_window_size//0' <<<"$input"); five=$(jq -r '.rate_limits.five_hour.used_percentage//"null"' <<<"$input"); seven=$(jq -r '.rate_limits.seven_day.used_percentage//"null"' <<<"$input")
fable=null
if [[ -r $cache_file ]]; then at=$(jq -r '.fetched_at//0' "$cache_file" 2>/dev/null||printf 0); [[ $at =~ ^[0-9]+$ ]]&&(( $(date +%s)-at<=max_stale ))&&fable=$(jq -r '.used_percentage//"null"' "$cache_file" 2>/dev/null||printf null); fi

# ---- values and labels, computed once (the fit loop below must not fork) ----
segments=$default_segments; [[ -n $cfg ]]&&segments=$(jq -c '.segments//$d' --argjson d "$default_segments" "$cfg")
seg_list=(); while IFS= read -r s; do seg_list+=("$s"); done < <(jq -r '.[]'<<<"$segments")
L_ctx=$(get_label context ctx) L_compact=$(get_label compact '') L_disk=$(get_label disk disk) L_tmp=$(get_label tmp /tmp) L_five=$(get_label five_hour 5h) L_seven=$(get_label seven_day 7d) L_fable=$(get_label fable Fable)
W_ctx=$(get_width context 12) W_compact=$(get_width compact 12) W_disk=$(get_width disk 12) W_tmp=$(get_width tmp 15) W_five=$(get_width five_hour 12) W_seven=$(get_width seven_day 12) W_fable=$(get_width fable 12)
profile=${CLAUDE_PROFILE:-}; if [[ -z $profile && -n ${CLAUDE_CONFIG_DIR:-} ]]; then _b=${CLAUDE_CONFIG_DIR##*/}; [[ $_b == .claude-* ]]&&profile=${_b#.claude-}; fi
cwd=${PWD/#$HOME/\~}; ((${#cwd}>30))&&cwd="…/$(basename "$(dirname "$PWD")")/$(basename "$PWD")"
ctx_pct=; ctx_used1= ctx_used0= ctx_total1= ctx_total0=
# The percentage is total_input_tokens of context_window_size, rounded half up, so it shares the printed total. Claude Code's
# used_percentage is measured against the auto-compact window since 2.1.336 (88% beside 352.9K/1M); it only gates the segment.
if [[ $used != null && $ctx -gt 0 ]]; then ctx_pct=$(((in_tok*200+ctx)/(2*ctx))); ctx_used1=$(fmt_tok "$total_in" 1); ctx_used0=$(fmt_tok "$total_in" 0); ctx_total1=$(fmt_tok "$ctx" 1); ctx_total0=$(fmt_tok "$ctx" 0); fi
# ---- compact slot: percentage left until auto-compact fires. compact_pct is the share used and sets the colour; the bar
# and the number show 100 minus it, as Claude Code counts: full and green, then shrinking and reddening. ----
# Auto-compact is off when DISABLE_COMPACT or DISABLE_AUTO_COMPACT is set, else as the first settings file that defines
# autoCompactEnabled says (project local, project, user), else on. The type test keeps an explicit false.
env_on() { case ${1:-} in 1|[Tt][Rr][Uu][Ee]|[Yy][Ee][Ss]|[Oo][Nn]) return 0;; esac; return 1; }
compact_on=1 compact_pct=
if env_on "${DISABLE_COMPACT:-}" || env_on "${DISABLE_AUTO_COMPACT:-}"; then compact_on=0
else
  project_dir=$(jq -r '.workspace.project_dir//.cwd//empty' <<<"$input"); [[ -n $project_dir ]]||project_dir=$PWD
  for _f in "$project_dir/.claude/settings.local.json" "$project_dir/.claude/settings.json" "$config_dir/settings.json"; do
    [[ -r $_f ]]||continue
    _v=$(jq -r '.autoCompactEnabled|if type=="boolean" then tostring else "" end' "$_f" 2>/dev/null)
    [[ -n $_v ]]&&{ [[ $_v == false ]]&&compact_on=0; break; }
  done
fi
# The plugin's mod knows the token count where compaction fires (autoCompactThreshold) and leaves it in the cache, one
# file per session, or "off". That is the session's live state, so it beats the settings files above (/config, managed
# settings and --settings do not show there). Without it (an older Claude Code, a session just started) the count is
# worked out below.
trigger=0 session_id=$(jq -r '.session_id//empty' <<<"$input")
if [[ $session_id =~ $SESSION_ID_LETTERS_DIGITS_UNDERSCORE_HYPHEN_ONLY && -r $cache_dir/compact/$session_id ]]; then
  read -r _t <"$cache_dir/compact/$session_id"; if [[ $_t == off ]]; then compact_on=0
  elif [[ $_t =~ $NON_NEGATIVE_INTEGER_DIGITS_ONLY ]] && ((10#$_t>0)); then compact_on=1 trigger=$((10#$_t)); fi
fi
reported=$trigger # the only count the label prints: a worked-out one can be far off while little is used
# Claude Code sends used_percentage: total_input_tokens as a whole percentage of the auto-compact window, not the window
# itself. Windows are round numbers, at most the context size, so take the roundest that yields this percentage. Compaction fires
# COMPACT_RESERVE_TOKENS + COMPACT_MARGIN_TOKENS below the window; CLAUDE_AUTOCOMPACT_PCT_OVERRIDE (a percentage of the
# window less the reserve) can only bring that forward. Measured on 2.1.354 against its "N% until auto-compact".
_p=0; [[ $used == null ]]||_p=$(printf '%.0f' "$used")
if ((compact_on&&trigger==0)) && [[ $used != null ]]; then
  # A percentage that rounds to 0 says nothing about the window: use the context size.
  window=$ctx
  if ((_p>0&&in_tok>0)); then
    for _s in 100000 50000 10000 5000 1000 1; do
      window=$(((in_tok*100/_p+_s/2)/_s*_s)); ((ctx>0&&window>ctx))&&window=$ctx; ((window>0))||continue
      (((in_tok*200+window)/(2*window)==_p))&&break
    done
  fi
  trigger=$((window-COMPACT_RESERVE_TOKENS-COMPACT_MARGIN_TOKENS))
  _o=${CLAUDE_AUTOCOMPACT_PCT_OVERRIDE:-}
  if [[ $_o =~ $NON_NEGATIVE_INTEGER_DIGITS_ONLY ]] && ((10#$_o>=1&&10#$_o<=100)); then
    _o=$(((window-COMPACT_RESERVE_TOKENS)*10#$_o/100)); ((_o<trigger))&&trigger=$_o
  fi
fi
if ((compact_on)) && [[ $used != null ]]; then
  # Round what is left, as Claude Code does, so the two always add up to 100.
  if ((trigger<=0)); then compact_pct=$_p; elif ((total_in>=trigger)); then compact_pct=100
  else compact_pct=$((100-((trigger-total_in)*200+trigger)/(2*trigger))); fi
fi
# displayCompactionWhenAutoIsOff=false: the slot leaves the list before any layout work.
if ((!compact_on)) && [[ -n $cfg && $(jq -r '.displayCompactionWhenAutoIsOff==false' "$cfg") == true ]]; then
  _l=(); for s in ${seg_list[@]+"${seg_list[@]}"}; do [[ $s == compact ]]||_l+=("$s"); done; seg_list=(${_l[@]+"${_l[@]}"})
fi
disk_pct= disk_free1= disk_free0=
_x=$(df -k / 2>/dev/null|tail -1); if [[ -n $_x ]]; then _t=$(awk '{print $2}'<<<"$_x"); _a=$(awk '{print $4}'<<<"$_x"); if ((_t>0)); then disk_pct=$(((_t-_a)*100/_t)); disk_free1=$(fmt_bytes $((_a*1024)) 1); disk_free0=$(fmt_bytes $((_a*1024)) 0); fi; fi
tmp_pct= tmp_free1= tmp_free0=
_x=$(df -k /tmp 2>/dev/null|tail -1); if [[ $(awk '{print $1}'<<<"$_x") == tmpfs ]]; then _t=$(awk '{print $2}'<<<"$_x"); _a=$(awk '{print $4}'<<<"$_x"); if ((_t>0)); then tmp_pct=$(((_t-_a)*100/_t)); tmp_free1=$(fmt_bytes $((_a*1024)) 1); tmp_free0=$(fmt_bytes $((_a*1024)) 0); fi; fi
five_pct=; [[ $five != null && -n $five ]]&&five_pct=$(printf '%.0f' "$five")
seven_pct=; [[ $seven != null && -n $seven ]]&&seven_pct=$(printf '%.0f' "$seven")
fable_pct=; [[ $fable != null && -n $fable ]]&&fable_pct=$(printf '%.0f' "$fable")
# Reset text per slot, once: resets_at rounded up to the minute, then clock (local 12-hour h:MMa|p / day code + day of month
# + |h:MMa|p) or countdown.
five_reset= seven_reset=
if [[ $five_on == true || $seven_on == true ]]; then
  now=${CLAUDE_STATUSLINE_NOW:-}; [[ $now =~ $NON_NEGATIVE_INTEGER_DIGITS_ONLY ]] || now=$(date +%s)
  { IFS= read -r five_reset; IFS= read -r seven_reset; } < <(jq -r --arg mode "$resets_mode" --argjson now "$now" --arg days "${WEEKDAY_CODES_SUNDAY_FIRST_Su_M_T_W_R_F_Sa[*]}" --argjson max "$RESETS_AT_LATEST_RENDERABLE_EPOCH_SECONDS_9999_12_31_23_59_00_UTC" '
    def t12: (strflocaltime("%H")|tonumber) as $h | "\((($h+11)%12)+1):\(strflocaltime("%M"))\(if $h < 12 then "a" else "p" end)";
    def txt($slot): if type != "number" or . < 0 or . > $max then "" else ((./60|ceil)*60) as $at |
      if $mode == "clock" then
        if $slot == "5h" then $at|t12 else ($days|split(" "))[$at|strflocaltime("%w")|tonumber] + ($at|strflocaltime("%d|")) + ($at|t12) end
      else ((($at-$now)/60|ceil) as $c | if $c > 0 then $c else 0 end) as $m |
        if $m >= 1440 then "\($m/1440|floor)d\($m%1440/60|floor)h" elif $m >= 60 then "\($m/60|floor)h\($m%60)m" else "\($m)m" end
      end end;
    (.rate_limits.five_hour.resets_at|txt("5h")), (.rate_limits.seven_day.resets_at|txt("7d"))' <<<"$input" 2>/dev/null)
fi
# Appended to a 5h/7d slot's values: the reset text, if any and shown for that slot.
reset_tail() { TAIL=; [[ $2 == true && -n $1 ]]&&TAIL=" $value_color$1$reset"; }
reset_tail "$five_reset" "$five_on"; five_tail=$TAIL; reset_tail "$seven_reset" "$seven_on"; seven_tail=$TAIL

# ---- exclusion ladder: ordered flags the builders consult; each step buys cells when nothing else fits ----
default_ladder='compact_int compact_word compact_no_count resets disk_label compact_short ctx_int no_parens disk_int ctx_no_total no_free fable_short disk_value ctx_no_used fable_label fable_segment seven_label five_label ctx_label compact_label compact_segment seven_segment five_segment'
ladder=$default_ladder; [[ -n $cfg ]]&&ladder=$(jq -r --arg d "$default_ladder" '(.fit.ladder // ($d|split(" ")))|join(" ")' "$cfg")
fit_rows=$(get_cfg '.fit.rows' '1')
# Ladder flags live in one space-delimited string (Bash 3.2 has no associative arrays): F=" a b ".
F=" "
paren() { if [[ $F == *" no_parens "* ]]; then P=$1; else P="($1)"; fi; }
lab() { printf '%s%s%s' "$label_color" "$1" "$reset"; }   # only used outside the fit loop
pct_paren() { pct_text "$1" "${3:-}"; [[ -n ${2:-} ]]&&PCT=$2$PCT$link_close; paren "$PCT"; }  # sets P; $2 links the N%, $3 is printed instead of $1

# Builders fill seg_top[] (label + bar) and seg_bot[] (values). A segment with both empty is omitted.
build() {
  local s top bot used total pct free1 free0 L W
  seg_top=() seg_bot=()
  for s in ${seg_list[@]+"${seg_list[@]}"}; do
    top= bot=
    case $s in
      model) top="$model_color$model$reset" ;;
      profile) [[ -n $profile ]]&&top="${label_color}prof$reset $value_color$profile$reset" ;;
      cwd) top="$value_color$cwd$reset" ;;
      context)
        [[ $F == *" ctx_label "* ]]||top="$label_color$L_ctx$reset"
        if [[ -n $ctx_pct ]]; then
          bar "$ctx_pct" "$W_ctx"; top+=${BAR:+${top:+ }$BAR}
          if [[ $F == *" ctx_int "* ]]; then used=$ctx_used0 total=$ctx_total0; else used=$ctx_used1 total=$ctx_total1; fi
          [[ $F == *" ctx_no_used "* ]]||bot="$value_color$used$reset"
          [[ $F == *" ctx_no_total "* ]]||bot+="$value_color${bot:+/}$total$reset"
          pct_paren "$ctx_pct"; bot+=${bot:+ }$P
        else bar 0 "$W_ctx"; top+=${BAR:+${top:+ }$BAR}; fi ;;
      compact)
        # Off with its label gone would be a bare OFF, so the whole slot goes with the label.
        [[ $F != *" compact_segment "* ]]||continue
        if [[ $F == *" compact_label "* ]]; then ((compact_on))||continue
        else
          # Without a configured label it says where compaction fires, in five lengths (compact @ 367.0K, compact @ 367K,
          # cpt @ 367K, compact, cpt); the count is Claude Code's own, or absent.
          if [[ -n $L_compact ]]; then L=$L_compact
          elif ((!compact_on||reported<=0)) || [[ $F == *" compact_no_count "* ]]; then L=compact
          else
            L=compact; [[ $F == *" compact_word "* ]]&&L=cpt
            if [[ $F == *" compact_int "* ]]; then L+=" @ $(((reported+500)/1000))K"
            else L+=" @ $(((reported+50)/1000)).$(((reported+50)%1000/100))K"; fi
          fi
          [[ $F == *" compact_short "* && ${#L} -gt 3 ]]&&L=cpt
          top="$label_color$L$reset"
        fi
        if ((!compact_on)); then paren "${value_color}OFF$reset"; bot=$P
        elif [[ -n $compact_pct ]]; then bar $((100-compact_pct)) "$W_compact" "$compact_pct"; top+=${BAR:+${top:+ }$BAR}; pct_paren "$compact_pct" "" $((100-compact_pct)); bot=$P
        else bar 0 "$W_compact"; top+=${BAR:+${top:+ }$BAR}; fi ;;
      disk|tmp)
        if [[ $s == disk ]]; then pct=$disk_pct free1=$disk_free1 free0=$disk_free0 L=$L_disk W=$W_disk; else pct=$tmp_pct free1=$tmp_free1 free0=$tmp_free0 L=$L_tmp W=$W_tmp; fi
        [[ -n $pct ]]||continue
        [[ $F == *" disk_label "* ]]||top="$label_color$L$reset"
        bar "$pct" "$W"; top+=${BAR:+${top:+ }$BAR}
        if [[ $F != *" disk_value "* ]]; then if [[ $F == *" disk_int "* ]]; then bot="$value_color$free0$reset"; else bot="$value_color$free1$reset"; fi; [[ $F == *" no_free "* ]]||bot+=" free"; fi ;;
      five_hour)
        [[ -n $five_pct && $F != *" five_segment "* ]]||continue
        [[ $F == *" five_label "* ]]||top="$label_color$L_five$reset"; bar "$five_pct" "$W_five"; top+=${BAR:+${top:+ }$BAR}; pct_paren "$five_pct" "$link5"; bot=$P; [[ $F == *" resets "* ]]||bot+=$five_tail ;;
      seven_day)
        [[ -n $seven_pct && $F != *" seven_segment "* ]]||continue
        [[ $F == *" seven_label "* ]]||top="$label_color$L_seven$reset"; bar "$seven_pct" "$W_seven"; top+=${BAR:+${top:+ }$BAR}; pct_paren "$seven_pct" "$link7"; bot=$P; [[ $F == *" resets "* ]]||bot+=$seven_tail ;;
      fable)
        [[ $F != *" fable_segment "* ]]||continue
        if [[ $F == *" fable_label "* ]]; then :; elif [[ $F == *" fable_short "* ]]; then top="$label_color${L_fable:0:1}$reset"; else top="$label_color$L_fable$reset"; fi
        if [[ -n $fable_pct ]]; then bar "$fable_pct" "$W_fable"; top+=${BAR:+${top:+ }$BAR}; pct_paren "$fable_pct"; bot=$P; else bar 0 "$W_fable"; top+=${BAR:+${top:+ }$BAR}; paren n/a; bot=$P; fi ;;
    esac
    [[ -n $top$bot ]]||continue
    seg_top+=("$top"); seg_bot+=("$bot")
  done
}
# flat: one row, "top bot" per segment. stacked: two rows, each segment padded to max(top,bot) so columns align.
assemble_flat() { local i part out=; for i in "${!seg_top[@]}"; do part=${seg_top[i]}; [[ -n $part && -n ${seg_bot[i]} ]]&&part+=' '; part+=${seg_bot[i]}; out+=${out:+$sep}$part; done; row1=$out row2=; }
assemble_stacked() {
  local i t b wt wb w pad r1= r2=
  for i in "${!seg_top[@]}"; do
    t=${seg_top[i]} b=${seg_bot[i]}; cells "$t"; wt=$N; cells "$b"; wb=$N; w=$((wt>wb?wt:wb))
    printf -v pad '%*s' $((w-wt)) ''; r1+=${r1:+$sep}$t$pad
    printf -v pad '%*s' $((w-wb)) ''; r2+=${r2:+$sep}$b$pad
  done
  # Claude Code trims leading whitespace per row; pad row starts with U+2800 (renders blank, counts one cell).
  local lead; lead=${r1%%[! ]*}; r1=${lead// /⠀}${r1:${#lead}}; lead=${r2%%[! ]*}; r2=${lead// /⠀}${r2:${#lead}}
  row1=$r1 row2=$r2
}

# ---- status dot: grey at rest, red while a mutating action is pending, green for indicator.done_seconds after it ----
# keep = cells the dot needs at the end of row 1: its two cells and the smallest gap still defended.
dot_on=1 dot_done=0 dot= dot_ack= budget=0 keep=0 ind_dir=$cache_dir/indicator
[[ -n ${CLAUDE_STATUSLINE_NO_INDICATOR:-} ]] && dot_on=0
((dot_on)) && [[ -n $cfg && $(jq -r '.indicator.enabled==false' "$cfg") == true ]] && dot_on=0
if ((dot_on)); then
  keep=$((INDICATOR_NOTICEABLE_GAP_CELLS+2))
  now_s=${CLAUDE_STATUSLINE_NOW:-}; [[ $now_s =~ $NON_NEGATIVE_INTEGER_DIGITS_ONLY ]] || now_s=$(date +%s)
  state_files=("$ind_dir/action")
  if [[ $session_id =~ $SESSION_ID_LETTERS_DIGITS_UNDERSCORE_HYPHEN_ONLY ]]; then
    state_files+=("$ind_dir/$session_id")
    # A width change is an action too: this render shows it pending, --settle turns it green once the width stands.
    if [[ ${COLUMNS:-} =~ $NON_NEGATIVE_INTEGER_DIGITS_ONLY ]]; then
      prev=; [[ -r $ind_dir/$session_id.cols ]] && read -r prev <"$ind_dir/$session_id.cols"
      if [[ $prev != "$COLUMNS" ]] && mkdir -p "$ind_dir" 2>/dev/null; then
        printf '%s\n' "$COLUMNS" >"$ind_dir/$session_id.cols"
        if [[ -n $prev ]]; then
          printf 'pending %s %s\n' "$now_s" $$ >"$ind_dir/$session_id"
          nohup "$BASH" "$_root/scripts/resets-toggle.sh" --settle "$session_id:$$" >/dev/null 2>&1 </dev/null &
        fi
      fi
    fi
  fi
  colour=$sep_color red=0
  for f in "${state_files[@]}"; do
    [[ -r $f ]] || continue
    kind= t=; read -r kind t _ <"$f"; [[ $t =~ $NON_NEGATIVE_INTEGER_DIGITS_ONLY ]] || continue
    if [[ $kind == pending ]] && ((now_s-t<INDICATOR_STALE_PENDING_SECONDS)); then
      red=1; [[ $f == "$ind_dir/action" ]] && dot_ack=$ind_dir/ack
      [[ -n ${NO_COLOR:-} ]] || colour=$'\033[38;5;196m'
    elif [[ $kind == done ]] && ((!red && now_s<t)); then
      [[ -n ${NO_COLOR:-} ]] || colour=$'\033[38;5;40m'
    fi
  done
  glyph=$INDICATOR_FALLBACK_CODE_POINT_U_2B24
  for f in "$HOME/Library/Fonts" "$HOME/.local/share/fonts"; do [[ -e $f/$INDICATOR_FONT_FILE_NAME ]] && glyph=$INDICATOR_CODE_POINT_U_FF200; done
  utf8_char $((glyph)); dot="$colour$CH $reset" # the space is the glyph's second cell
fi
# Appends the gap and the dot to row 1, once. The gap is what the row leaves over, at most INDICATOR_FULL_GAP_CELLS.
add_dot() {
  ((dot_on && !dot_done)) || return 0; dot_done=1
  local gap=$INDICATOR_FULL_GAP_CELLS _p
  if ((budget>0)); then cells "$row1"; ((budget-N-2<gap)) && gap=$((budget-N-2)); ((gap<0)) && gap=0; fi
  printf -v _p '%*s' "$gap" ''; row1+=$_p$dot
}
# Gives up the noticeable gap; false when there is none left to give.
squeeze() { ((keep>2)) || return 1; keep=2; }

# ---- fit pipeline: try flat then stacked at each stage; stop at the first that fits ----
emit() { add_dot; printf '%s\n' "$row1"; [[ -n $row2 ]]&&printf '%s\n' "$row2"; [[ -n $dot_ack ]] && : >"$dot_ack"; exit 0; }
fits() { cells "$row1"; ((N<=budget-keep)); }
try_layouts() { build; assemble_flat; fits&&return 0; if ((fit_rows>=2)); then assemble_stacked; fits&&return 0; fi; return 1; }
pad_rows() { add_dot; cells "$row1"; ((N<budget))&&printf -v _p '%*s' $((budget-N)) ''&&row1+=$_p; if [[ -n $row2 ]]; then cells "$row2"; ((N<budget))&&printf -v _p '%*s' $((budget-N)) ''&&row2+=$_p; fi; }

if ! [[ ${COLUMNS:-} =~ ^[0-9]+$ ]] || ((COLUMNS<=0)); then build; assemble_flat; emit; fi
budget=$((COLUMNS-STATUS_LINE_AREA_HORIZONTAL_MARGIN_CELLS-fit_reserve)); ((budget<1))&&budget=1
# Stage 1: full bars.
try_layouts&&emit
# Stage 2: shrink bars uniformly. Walk the shared ratio down one cell at a time (stacked cells are bounded by their
# value row, so a bar cell does not always buy a column) and stop at the first ratio that fits or breaks the floor.
widths=; for s in ${seg_list[@]+"${seg_list[@]}"}; do case $s in context)widths+=" $W_ctx";; compact)((compact_on))&&widths+=" $W_compact";; disk)[[ -n $disk_pct ]]&&widths+=" $W_disk";; tmp)[[ -n $tmp_pct ]]&&widths+=" $W_tmp";; five_hour)[[ -n $five_pct ]]&&widths+=" $W_five";; seven_day)[[ -n $seven_pct ]]&&widths+=" $W_seven";; fable)widths+=" $W_fable";; esac; done
total=0; for w in $widths; do total=$((total+w)); done
# Largest shared ratio in [floor, full] whose layout fits; fits is monotonic in the ratio, so binary search.
shrink_layout() { # $1 = flat|stacked. Sets scale and rows on success.
  local lo=1 hi=$total mid w need best=
  # A bar configured below the floor is exempt from it (it shrinks proportionally, minimum one cell).
  for w in $widths; do ((w>=min_bar_cells))||continue; need=$(((min_bar_cells*total+w-1)/w)); ((need>lo))&&lo=$need; done
  ((lo<=hi))||{ scale_num=1 scale_den=1; return 1; }
  scale_den=$total
  while ((lo<=hi)); do
    mid=$(((lo+hi)/2)); scale_num=$mid; build; "assemble_$1"
    if fits; then best=$mid lo=$((mid+1)); else hi=$((mid-1)); fi
  done
  [[ -n $best ]]||{ scale_num=1 scale_den=1; return 1; }
  scale_num=$best; build; "assemble_$1"; return 0
}
# Rings do not shrink and cost two cells each, so they are the last thing to give up: walk the whole ladder with
# rings on before falling through to the stages that drop the indicators.
if [[ $indicator_style == ring ]]; then
  for step in $ladder; do
    [[ $step == *_segment ]]&&squeeze&&try_layouts&&{ pad_rows; emit; }
    F+="$step "; try_layouts&&{ pad_rows; emit; }
  done
  squeeze&&try_layouts&&{ pad_rows; emit; }
  F=" "; total=0
fi
if ((total>0)); then
  shrink_layout flat&&{ pad_rows; emit; }
  ((fit_rows>=2))&&shrink_layout stacked&&{ pad_rows; emit; }
fi
# Stage 2b: the words of the compact label go before any bar does.
if ((total>0)); then
  for step in compact_int compact_word compact_no_count; do
    [[ " $ladder " == *" $step "* ]]||continue
    F+="$step "; shrink_layout flat&&{ pad_rows; emit; }
  done
  squeeze&&{ shrink_layout flat&&{ pad_rows; emit; }; ((fit_rows>=2))&&shrink_layout stacked&&{ pad_rows; emit; }; }
  F=" "
fi
# Stage 3 (two rows only): keep the bars. Walk the ladder with bars at the best size that fits each step.
if ((fit_rows>=2&&total>0)); then
  for step in $ladder; do F+="$step "; shrink_layout stacked&&{ pad_rows; emit; }; done
  F=" "
fi
# Stage 4: bars gone; percentages carry the heat colour instead.
scale_num=1 scale_den=1 bars_off=1
try_layouts&&{ pad_rows; emit; }
# Stage 5: exclusion ladder again without bars, one step at a time, re-measured after each.
for step in $ladder; do
  [[ $step == *_segment ]]&&squeeze&&try_layouts&&{ pad_rows; emit; }
  F+="$step "; try_layouts&&{ pad_rows; emit; }
done
# Floor: nothing left to give; Claude Code truncates the overflow. The dot is never dropped, so segments go from the
# end until it fits.
build; assemble_flat
if ((dot_on)); then
  squeeze
  while ! fits; do
    ((${#seg_top[@]}>1)) || { row1=; break; }
    last=$((${#seg_top[@]}-1)); unset "seg_top[$last]" "seg_bot[$last]"; assemble_flat
  done
fi
emit
