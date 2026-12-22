#!/usr/bin/env bash
# resets-toggle.sh contract. Twin of test-resets-toggle.ps1: the expected strings and JSON below are copy-identical
# in both files, so both scripts are held to the same output. Runs in a temp HOME; never the real profile.
set -euo pipefail
# The status dot has its own test (test_indicator.py); these compare the line and the files without it.
export CLAUDE_STATUSLINE_NO_INDICATOR=1

Usage() {
  printf 'Usage: %s [-h|--help]\n' "${0##*/}"
}

case "${1:-}" in
  -h|--help) Usage; exit 0 ;;
  '') ;;
  *) Usage >&2; exit 2 ;;
esac

plugin="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
script=$plugin/scripts/resets-toggle.sh

fail() { printf 'FAIL: %s\n' "$*" >&2; exit 1; }

temp=$(mktemp -d)
trap 'rm -rf "$temp"' EXIT
export HOME=$temp/home CLAUDE_CONFIG_DIR=$temp/home/.claude
mkdir -p "$CLAUDE_CONFIG_DIR"
sl=$CLAUDE_CONFIG_DIR/statusline.json
st=$CLAUDE_CONFIG_DIR/settings.json

# ---- expectations (copy-identical in test-resets-toggle.ps1) ----
OFF='Reset times off.'
ON_CLOCK='Reset times on (clock).'
ONLY_7D='5h reset time off, 7d on (clock).'
ONLY_5H='5h reset time on, 7d off (clock).'
ONLY_5H_COUNTDOWN='5h reset time on, 7d off (countdown); status line refreshes every 60s.'
ON_COUNTDOWN='Reset times on (countdown); status line refreshes every 60s.'
UNOWNED_NOTE=" statusLine is not claude-statusline's; set statusLine.refreshInterval ≤ 60 yourself to keep the countdown current."
OWNED_SETTINGS='{"model":"opus","statusLine":{"type":"command","command":"bash ~/.claude/claude-statusline/scripts/statusline-launch.sh # bsl-cols=120"},"x-test-date":"2026-11-15T13:59:59Z"}'
OWNED_SETTINGS_COUNTDOWN_SANS_NONCE='{"model":"opus","statusLine":{"type":"command","command":"bash ~/.claude/claude-statusline/scripts/statusline-launch.sh","refreshInterval":60},"x-test-date":"2026-11-15T13:59:59Z"}'
OWNED_SETTINGS_CLOCK_SANS_NONCE='{"model":"opus","statusLine":{"type":"command","command":"bash ~/.claude/claude-statusline/scripts/statusline-launch.sh"},"x-test-date":"2026-11-15T13:59:59Z"}'
OWNED_SETTINGS_USER_30_SANS_NONCE='{"model":"opus","statusLine":{"type":"command","command":"bash ~/.claude/claude-statusline/scripts/statusline-launch.sh","refreshInterval":30},"x-test-date":"2026-11-15T13:59:59Z"}'
UNOWNED_SETTINGS='{"statusLine":{"type":"command","command":"echo mine"}}'
NONCE_EPOCH_MS=' # bsl-cols=[0-9]{13,}$'
LOG_LINE_OK='^[0-9]{4}-[0-9]{2}-[0-9]{2}T[0-9]{2}:[0-9]{2}:[0-9]{2}Z 0$'
LOG_LINE_FAIL='^[0-9TZ:-]{20} 1 resets-toggle\.(sh|ps1): .*left unchanged$'
LONG_PROFILE_NAME='abcdefghijabcdefghijabcdefghijabcdefghijabcdefghijabcdefghijabcdefghijabcdefghijabcdefghijabcdefghij'
LEGACY_DISPATCHER_COMMAND='bash ~/.claude/statusline-dispatcher.sh'
LEGACY_BRAISENLY_COMMAND='bash ~/braisenly-statusline/scripts/statusline-dispatcher.sh # bsl-cols=100'

# ---- helpers ----
run() { rc=0; out=$("$BASH" "$script" "$@" 2>"$temp/stderr") || rc=$?; err=$(cat "$temp/stderr"); }
expect() { [[ $rc == "$1" && $out == "$2" ]] || fail "$3: want rc=$1 out=[$2]; got rc=$rc out=[$out] err=[$err]"; }
json() { jq -c . "$1"; }
sans_nonce() { jq -c '.statusLine.command |= sub(" # bsl-cols=[0-9]+$"; "")' "$1"; }
cmd() { jq -r .statusLine.command "$st"; }
put() { printf '%s\n' "$2" >"$1"; }
# Inode, size and checksum of everything under HOME: a rename-over or an edit changes it.
snap() { find "$HOME" -exec ls -ldi {} + | sort; find "$HOME" -type f -exec cksum {} + | sort; }
reset() { rm -rf "$HOME"; mkdir -p "$CLAUDE_CONFIG_DIR"; }

# ---- positive ----
# Create from absent: only the changed key is written; absent settings.json is never created.
run --set off; expect 0 "$OFF" 'create-from-absent'
[[ $(json "$sl") == '{"resets":false}' ]] || fail "create-from-absent json: $(json "$sl")"
[[ ! -e $st ]] || fail 'absent settings.json was created'

# Toggle true -> false -> true, other keys kept in order.
put "$sl" '{"theme":"x","resets":true}'
run --set toggle; expect 0 "$OFF" 'toggle 1'
[[ $(json "$sl") == '{"theme":"x","resets":false}' ]] || fail "toggle 1 json: $(json "$sl")"
run -s toggle; expect 0 "$ON_CLOCK" 'toggle 2'
[[ $(json "$sl") == '{"theme":"x","resets":true}' ]] || fail "toggle 2 json: $(json "$sl")"

# --format countdown: resets true, refreshInterval 60, nonce bumped, other keys verbatim.
put "$sl" '{"theme":"x","resets":false}'
put "$st" "$OWNED_SETTINGS"
run --format countdown; expect 0 "$ON_COUNTDOWN" 'format countdown'
[[ $(json "$sl") == '{"theme":"x","resets":true,"resets_format":"countdown"}' ]] || fail "countdown json: $(json "$sl")"
[[ $(sans_nonce "$st") == "$OWNED_SETTINGS_COUNTDOWN_SANS_NONCE" ]] || fail "countdown settings: $(sans_nonce "$st")"
c1=$(cmd); [[ $c1 =~ $NONCE_EPOCH_MS ]] || fail "countdown nonce: $c1"

# --format clock: our refreshInterval 60 removed, nonce bumped again.
run -f clock; expect 0 "$ON_CLOCK" 'format clock'
[[ $(json "$sl") == '{"theme":"x","resets":true,"resets_format":"clock"}' ]] || fail "clock json: $(json "$sl")"
[[ $(sans_nonce "$st") == "$OWNED_SETTINGS_CLOCK_SANS_NONCE" ]] || fail "clock settings: $(sans_nonce "$st")"
c2=$(cmd); [[ $c2 =~ $NONCE_EPOCH_MS && $c2 != "$c1" ]] || fail "clock nonce not bumped: $c1 -> $c2"

# A user refreshInterval (30) is kept by both formats.
jq '.statusLine.refreshInterval = 30' "$st" >"$temp/s" && mv "$temp/s" "$st"
run --format countdown; expect 0 "$ON_COUNTDOWN" 'user 30 countdown'
[[ $(sans_nonce "$st") == "$OWNED_SETTINGS_USER_30_SANS_NONCE" ]] || fail "user 30 countdown: $(sans_nonce "$st")"
run --format clock; expect 0 "$ON_CLOCK" 'user 30 clock'
[[ $(sans_nonce "$st") == "$OWNED_SETTINGS_USER_30_SANS_NONCE" ]] || fail "user 30 clock: $(sans_nonce "$st")"

# --get prints the state line and writes nothing.
put "$st" "$OWNED_SETTINGS"
for pair in "{\"resets\":false}|$OFF" "{}|$ON_CLOCK" "{\"resets_format\":\"clock\"}|$ON_CLOCK" "{\"resets\":true,\"resets_format\":\"countdown\"}|$ON_COUNTDOWN"; do
  put "$sl" "${pair%%|*}"; before=$(snap)
  run --get; expect 0 "${pair#*|}" "get ${pair%%|*}"
  [[ $(snap) == "$before" ]] || fail "get wrote: ${pair%%|*}"
done
rm -f "$sl"; run -g; expect 0 "$ON_CLOCK" 'get absent'
[[ ! -e $sl ]] || fail 'get created statusline.json'

# --sync reconciles refreshInterval silently, without a nonce bump or a statusline.json write.
put "$sl" '{"resets":true,"resets_format":"countdown"}'
put "$st" "$OWNED_SETTINGS"
before_sl=$(cksum <"$sl")
run --sync; expect 0 '' 'sync add'
[[ $(sans_nonce "$st") == "$OWNED_SETTINGS_COUNTDOWN_SANS_NONCE" ]] || fail "sync add: $(sans_nonce "$st")"
[[ $(cmd) == *' # bsl-cols=120' ]] || fail "sync bumped nonce: $(cmd)"
[[ $(cksum <"$sl") == "$before_sl" ]] || fail 'sync wrote statusline.json'
put "$sl" '{"resets":false,"resets_format":"countdown"}'
run -y; expect 0 '' 'sync remove'
[[ $(sans_nonce "$st") == "$OWNED_SETTINGS_CLOCK_SANS_NONCE" ]] || fail "sync remove: $(sans_nonce "$st")"
[[ $(cmd) == *' # bsl-cols=120' ]] || fail "sync remove bumped nonce: $(cmd)"

# Idempotent: a second --set on writes nothing.
put "$sl" '{"resets":false}'
run --set on; expect 0 "$ON_CLOCK" 'set on 1'
before=$(snap)
run --set on; expect 0 "$ON_CLOCK" 'set on 2'
[[ $(snap) == "$before" ]] || fail 'second --set on wrote'

# Symlinked statusline.json and settings.json: the targets are written, the links kept.
reset; mkdir -p "$HOME/dotfiles"
put "$HOME/dotfiles/statusline.json" '{"resets":true}'
put "$HOME/dotfiles/settings.json" "$OWNED_SETTINGS"
ln -s "$HOME/dotfiles/statusline.json" "$sl"; ln -s "$HOME/dotfiles/settings.json" "$st"
run --format countdown; expect 0 "$ON_COUNTDOWN" 'symlinks'
[[ -L $sl && -L $st ]] || fail 'symlink replaced'
[[ $(json "$HOME/dotfiles/statusline.json") == '{"resets":true,"resets_format":"countdown"}' ]] || fail 'symlink statusline target'
[[ $(sans_nonce "$HOME/dotfiles/settings.json") == "$OWNED_SETTINGS_COUNTDOWN_SANS_NONCE" ]] || fail 'symlink settings target'

# --slot: 5h and 7d are independent; without it both follow. Equal states are written as one boolean, other keys kept.
reset; put "$st" "$OWNED_SETTINGS"
put "$sl" '{"theme":"x","resets":true}'
run --set toggle --slot 7d; expect 0 "$ONLY_5H" 'slot 7d off'
[[ $(json "$sl") == '{"theme":"x","resets":{"five_hour":true,"seven_day":false}}' ]] || fail "slot 7d off json: $(json "$sl")"
run --get; expect 0 "$ONLY_5H" 'slot get'
run --set on -t 7d; expect 0 "$ON_CLOCK" 'slot 7d on'
[[ $(json "$sl") == '{"theme":"x","resets":true}' ]] || fail "slot 7d on json: $(json "$sl")"
run --slot 5h --set off; expect 0 "$ONLY_7D" 'slot 5h off'
run --set toggle; expect 0 "$OFF" 'toggle hides both when one shows'
run --set toggle; expect 0 "$ON_CLOCK" 'toggle shows both when none does'
put "$sl" '{"resets":{"seven_day":false},"resets_format":"countdown"}'
run --sync; expect 0 '' 'slot sync'
[[ $(sans_nonce "$st") == "$OWNED_SETTINGS_COUNTDOWN_SANS_NONCE" ]] || fail "one slot in countdown keeps the interval: $(sans_nonce "$st")"
run --get; expect 0 "$ONLY_5H_COUNTDOWN" 'a missing slot key means shown'

# --url: toggles its own slot, logs one line per click, accepts the trailing-slash form and a profile.
reset; log=$CLAUDE_CONFIG_DIR/claude-statusline/url-handler.log
run --url 'claude-statusline://toggle?slot=5h'; expect 0 "$ONLY_7D" 'url 5h'
[[ $(json "$sl") == '{"resets":{"five_hour":false,"seven_day":true}}' ]] || fail "url 5h json: $(json "$sl")"
run -u 'claude-statusline://toggle/?slot=7d'; expect 0 "$OFF" 'url 7d trailing slash'
[[ $(json "$sl") == '{"resets":false}' ]] || fail "url 7d json: $(json "$sl")"
run --url 'claude-statusline://toggle?slot=7d'; expect 0 "$ONLY_7D" 'url 7d again leaves 5h alone'
[[ $(wc -l <"$log" | tr -d ' ') == 3 ]] || fail "url log lines: $(cat "$log")"
while IFS= read -r l; do [[ $l =~ $LOG_LINE_OK ]] || fail "url log line: [$l]"; done <"$log"
mkdir -p "$HOME/.claude-work"
run --url 'claude-statusline://toggle?slot=5h&profile=work'; expect 0 "$ONLY_7D" 'url profile'
[[ $(json "$HOME/.claude-work/statusline.json") == '{"resets":{"five_hour":false,"seven_day":true}}' ]] || fail 'url profile json'
[[ $(json "$sl") == '{"resets":{"five_hour":false,"seven_day":true}}' ]] || fail 'url profile touched the default profile'
[[ $(wc -l <"$HOME/.claude-work/claude-statusline/url-handler.log" | tr -d ' ') == 1 ]] || fail 'url profile log'
# The log keeps the last 50 lines.
for i in $(seq 1 60); do printf 'old %s\n' "$i"; done >"$log"
run --url 'claude-statusline://toggle?slot=5h'; expect 0 "$ON_CLOCK" 'url log cap'
[[ $(wc -l <"$log" | tr -d ' ') == 50 && $(head -n 1 "$log") == 'old 12' && $(tail -n 1 "$log") =~ $LOG_LINE_OK ]] || fail 'url log not capped to 50'
# A profile-less click means ~/.claude, whatever CLAUDE_CONFIG_DIR the handler's environment carries.
reset; mkdir -p "$HOME/other"
export CLAUDE_CONFIG_DIR=$HOME/other
run --url 'claude-statusline://toggle?slot=5h'
export CLAUDE_CONFIG_DIR=$temp/home/.claude
expect 0 "$ONLY_7D" 'url ambient CLAUDE_CONFIG_DIR'
[[ $(json "$sl") == '{"resets":{"five_hour":false,"seven_day":true}}' && ! -e $HOME/other/statusline.json ]] || fail 'url without profile followed CLAUDE_CONFIG_DIR'
# A log that cannot be written is reported on stderr; the toggle itself still succeeds.
reset; put "$CLAUDE_CONFIG_DIR/claude-statusline" 'not a directory'
run --url 'claude-statusline://toggle?slot=5h'; expect 0 "$ONLY_7D" 'url log unwritable'
[[ $err == *'cannot write'* ]] || fail "url log unwritable not reported: err=[$err]"

# ---- negative (PASS = exactly the declared exit code and no write) ----
reset; put "$sl" '{"resets":true}'; put "$st" "$OWNED_SETTINGS"; mkdir -p "$HOME/.claude-work"
neg() { local want=$1 label=$2; shift 2; local before; before=$(snap); run "$@"
  [[ $rc == "$want" && -z $out && -n $err ]] || fail "negative $label: want rc=$want got rc=$rc out=[$out] err=[$err]"
  [[ $(snap) == "$before" ]] || fail "negative $label wrote"; }
neg 2 'no args'
neg 2 'unknown flag' --bogus
neg 2 'positional' on
neg 2 'set maybe' --set maybe
neg 2 'format Clock' --format Clock
neg 2 'missing value' --set
neg 2 'missing url' --url
neg 2 'two actions' --get --sync
neg 2 'slot 1d' --set toggle --slot 1d
neg 2 'slot without a value' --set toggle --slot
neg 2 'slot alone' --slot 5h
neg 2 'slot with format' --format clock --slot 5h
neg 2 'slot with get' --get --slot 5h
for u in 'evil://toggle?slot=5h' 'claude-statusline://toggle?slot=1d' 'claude-statusline://toggle?slot=5h&x=1' \
  'claude-statusline://toggle?slot=5h&profile=..' 'claude-statusline://toggle?slot=5h&profile=a/b' \
  'claude-statusline://toggle?slot=5h&profile=missing' 'claude-statusline://toggle?slot=5h;rm -rf ~' \
  'claude-statusline://toggle?slot=5h$(id)' $'claude-statusline://toggle?slot=5h\n' $'claude-statusline://toggle?slot=5h\r&profile=work'; do
  neg 2 "url [$u]" --url "$u"
done
# Invalid statusline.json: exit 1, bytes unchanged.
put "$sl" '{not json'
neg 1 'invalid statusline.json' --set off
neg 1 'invalid statusline.json get' --get
# Two JSON documents are not one config object.
put "$sl" '{} {}'
neg 1 'multi-document statusline.json' --set off

# --url failure: the inner exit code propagates and the stderr tail is logged.
put "$HOME/.claude-work/statusline.json" '{not json'
run --url 'claude-statusline://toggle?slot=5h&profile=work'
[[ $rc == 1 && -z $out && $err == *'is not a JSON object; left unchanged'* ]] || fail "url failure: rc=$rc out=[$out] err=[$err]"
[[ $(tail -n 1 "$HOME/.claude-work/claude-statusline/url-handler.log") =~ $LOG_LINE_FAIL ]] || fail "url failure log: $(tail -n 1 "$HOME/.claude-work/claude-statusline/url-handler.log")"
# A long profile path makes stderr longer than 200 characters: the log keeps only its last 200.
long=$LONG_PROFILE_NAME; mkdir -p "$HOME/.claude-$long"; put "$HOME/.claude-$long/statusline.json" '{not json'
run --url "claude-statusline://toggle?slot=7d&profile=$long"
l=$(tail -n 1 "$HOME/.claude-$long/claude-statusline/url-handler.log")
[[ $rc == 1 && ${#err} -gt 200 && ${#l} == 223 && $l == *' left unchanged' ]] || fail "url failure tail cut: rc=$rc len=${#l} [$l]"

# Unowned statusLine: statusline.json written, settings.json byte-identical, note appended.
put "$sl" '{"resets":true}'; put "$st" "$UNOWNED_SETTINGS"; before=$(cksum <"$st")
run --set off; expect 0 "$OFF$UNOWNED_NOTE" 'unowned'
[[ $(json "$sl") == '{"resets":false}' ]] || fail 'unowned statusline.json not written'
[[ $(cksum <"$st") == "$before" ]] || fail 'unowned settings.json changed'
# An empty command and a non-object settings root are unowned too.
for s in '{"statusLine":{"type":"command","command":""}}' '[1]'; do
  put "$st" "$s"; before=$(cksum <"$st")
  run --set toggle; [[ $rc == 0 && $out == *"$UNOWNED_NOTE" ]] || fail "unowned [$s]: rc=$rc out=[$out] err=[$err]"
  [[ $(cksum <"$st") == "$before" ]] || fail "unowned [$s] settings.json changed"
done
# Invalid settings.json: warned on stderr, left byte-identical; statusline.json still written, exit 0.
put "$sl" '{"resets":true}'; put "$st" '{not json'; before=$(cksum <"$st")
run --set off; expect 0 "$OFF" 'invalid settings.json'
[[ $err == *'not valid JSON; left unchanged'* && $(cksum <"$st") == "$before" && $(json "$sl") == '{"resets":false}' ]] || fail "invalid settings.json: err=[$err]"
# Legacy commands (the old dispatcher, the braisenly-statusline name) are owned: refreshInterval is managed.
for c in "$LEGACY_DISPATCHER_COMMAND" "$LEGACY_BRAISENLY_COMMAND"; do
  jq -n --arg c "$c" '{statusLine:{type:"command",command:$c}}' >"$st"; put "$sl" '{}'
  run --format countdown; expect 0 "$ON_COUNTDOWN" "legacy owned [$c]"
  [[ $(jq -c '.statusLine.refreshInterval' "$st") == 60 ]] || fail "legacy owned [$c]: $(json "$st")"
done

# Usage is first-class: -h prints it on stdout, exit 0.
run -h; [[ $rc == 0 && $out == Usage:* ]] || fail "help: rc=$rc out=[$out]"

printf 'ok\n'
