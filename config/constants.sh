# shellcheck shell=bash
# Regex constants (POSIX ERE / jq Oniguruma compatible). Keep in step with constants.ps1.

# Plugin version: plain SemVer MAJOR.MINOR.PATCH, the format Claude Code marketplaces expect. External mandate overrides
# the org 4-part stamp (kb protocols/release/protocol-org-wide-branch-and-version-policy-development-and-main, addendum 2026-10-16).
PLAIN_SEMVER_MAJOR_DOT_MINOR_DOT_PATCH_DIGITS_ONLY='^[0-9]+\.[0-9]+\.[0-9]+$'
# Task-branch form of the plugin version: build-stamp adds the commit number as SemVer build metadata (3.6.0+12).
SEMVER_MAJOR_DOT_MINOR_DOT_PATCH_OPTIONAL_PLUS_BUILD_NUMBER='^[0-9]+\.[0-9]+\.[0-9]+(\+[0-9]+)?$'

# Redraw nonce appended to statusLine.command by the resets toggle, e.g. " # bsl-cols=120".
NONCE_SUFFIX_SPACE_HASH_BSL_COLS_EQUALS_DIGITS_AT_END=' # bsl-cols=[0-9]+$'

# Count argument such as --recent 10.
NON_NEGATIVE_INTEGER_DIGITS_ONLY='^[0-9]+$'

# A Claude Code session id, used as a file name in the cache.
SESSION_ID_LETTERS_DIGITS_UNDERSCORE_HYPHEN_ONLY='^[A-Za-z0-9_-]+$'

# A statusLine.command this plugin owns: one of its renderer, dispatcher or launcher scripts, under the
# current name or the legacy braisenly-statusline name (so old installs migrate).
OWNED_COMMAND_CLAUDE_OR_LEGACY_BRAISENLY_STATUSLINE_SCRIPTS_DISPATCHER_COMMAND_OR_LAUNCH='(claude|braisenly)-statusline[\\/]scripts[\\/]statusline-(dispatcher|command|launch)\.(sh|ps1)'

# Installer guard: a statusLine.command mentioning this plugin, current or legacy name, is ours to replace.
OWNED_COMMAND_MENTIONS_CLAUDE_OR_LEGACY_BRAISENLY_STATUSLINE='(claude|braisenly)-statusline'

# Claude Code draws the status line 2 cells in from each terminal edge, so it shows COLUMNS - 4 cells
# (measured 2026-10-20 on Claude Code 2.1.306: a 52-column window shows 48 cells; a row padded to
# COLUMNS - 3 was cut with an ellipsis). The fit budget is COLUMNS minus this margin minus fit.reserve.
STATUS_LINE_AREA_HORIZONTAL_MARGIN_CELLS=4

# Test parsing of the disk segment: "141.9G free" (one decimal), "142G free" (integer), and either form for masking.
DISK_FREE_ONE_DECIMAL_THEN_UNIT_THEN_SPACE_FREE='([0-9]+\.[0-9])([KMG]) free'
DISK_FREE_INTEGER_THEN_UNIT_THEN_SPACE_FREE=' ([0-9]+)([KMG]) free'
DISK_FREE_ANY_NUMBER_THEN_UNIT_THEN_SPACE_FREE='[0-9.]+[KMG] free'
# Start of an ANSI SGR escape sequence (ESC [).
ANSI_ESCAPE_SEQUENCE_START=$'\033\\['

# Test masking: the number in the disk segment (free space moves between renders on a busy machine).
DISK_SEGMENT_NUMBER_INTEGER_WITH_OPTIONAL_ONE_DECIMAL='[0-9]+([.][0-9])?'

# Fixed day codes for the 7d clock format, indexed Sunday = 0 through Saturday = 6 (no locale).
WEEKDAY_CODES_SUNDAY_FIRST_Su_M_T_W_R_F_Sa=(Su M T W R F Sa)

# statusLine.refreshInterval (seconds) that keeps the countdown format current.
RESETS_COUNTDOWN_STATUS_LINE_REFRESH_INTERVAL_SECONDS=60

# Key chord the installers bind to the statusline-resets command.
RESETS_TOGGLE_DEFAULT_KEY_CHORD_CTRL_X_THEN_R='ctrl+x r'
# JSON schema the installers stamp on a keybindings.json they create.
CLAUDE_CODE_KEYBINDINGS_JSON_SCHEMA_URL='https://www.schemastore.org/claude-code-keybindings.json'
# Prepended to the macOS click applet's PATH (do shell script runs with /usr/bin:/bin:/usr/sbin:/sbin) so a Homebrew
# jq is found. Used by install.sh only; kept in constants.ps1 too for parity.
MACOS_URL_HANDLER_APPLET_PATH_PREFIX_HOMEBREW_ARM_THEN_USR_LOCAL_BIN='/opt/homebrew/bin:/usr/local/bin'

# Click URL accepted by the toggle CLI: claude-statusline://toggle?slot=5h|7d[&profile=<name>], whole string.
RESETS_TOGGLE_URL_SCHEME_TOGGLE_SLOT_5H_OR_7D_OPTIONAL_PROFILE_FULL_MATCH='^claude-statusline://toggle/?\?slot=(5h|7d)(&profile=[A-Za-z0-9._-]+)?$'

# One OSC 8 hyperlink sequence, for stripping: ESC ] 8 ; params ; uri, ended by ST (ESC \) or BEL. The closing
# link ESC ] 8 ; ; ST matches too.
ANSI_OSC8_HYPERLINK_SEQUENCE_ESC_RIGHT_BRACKET_8_PARAMS_URI_TERMINATED_BY_ST_OR_BEL=$'\033\\]8;[^;\033\007]*;[^\033\007]*(\033\\\\|\007)'

# Latest resets_at the renderers format (9999-12-31T23:59:00Z, the .NET DateTimeOffset ceiling after the round-up to a minute).
# Outside 0..this (e.g. a millisecond epoch) a slot renders no reset text.
RESETS_AT_LATEST_RENDERABLE_EPOCH_SECONDS_9999_12_31_23_59_00_UTC=253402300740

# Click-link profile: a config dir whose last component is .claude-<name> (directly under HOME) passes <name> as the
# link's profile parameter. Group 1 is the name.
CONFIG_DIR_LEAF_DOT_CLAUDE_HYPHEN_PROFILE_NAME_LETTERS_DIGITS_DOT_UNDERSCORE_HYPHEN='^\.claude-([A-Za-z0-9._-]+)$'

# Auto-compact fires this far below the auto-compact window: the summary reserve plus a margin (33K in all). Measured
# 2026-12-21 on Claude Code 2.1.354 at 100K, 120K and 200K windows against its own "N% until auto-compact".
COMPACT_RESERVE_TOKENS=20000
COMPACT_MARGIN_TOKENS=13000

# Status dot after the last segment (statusline.json indicator). Its own glyph is U+FF200 (lab/radial/mkdot.py: diameter
# halfway between the separator dot and the ring); U+2B24 where that font is not installed. The gap before it is 10 cells,
# gives way down to 4 before any bar shrinks, and to 0 only before a whole segment would go.
INDICATOR_CODE_POINT_U_FF200=0xFF200
INDICATOR_FALLBACK_CODE_POINT_U_2B24=0x2B24
INDICATOR_FONT_FILE_NAME=StatuslineDot.ttf
INDICATOR_FULL_GAP_CELLS=10
INDICATOR_NOTICEABLE_GAP_CELLS=4
INDICATOR_DEFAULT_DONE_SECONDS=3
INDICATOR_RESIZE_SETTLE_SECONDS=1
# Claude Code picks up a settings.json change about 1.5 s after the write (measured 2026-12-22 on 2.1.354), so the toggle
# waits this long at most for the red dot to be drawn before it acts.
INDICATOR_ACK_WAIT_TENTHS=40
# Green ends when the timer clears the state; this much past done_seconds it expires by itself if the timer died.
INDICATOR_DONE_EXPIRY_GRACE_SECONDS=30
# A pending state older than this is a handler that died: the dot goes back to grey.
INDICATOR_STALE_PENDING_SECONDS=60
# --settle argument of resets-toggle: <session id>:<token of the render that saw the resize>.
INDICATOR_SETTLE_ARGUMENT_SESSION_ID_COLON_TOKEN='^([A-Za-z0-9_-]+):([0-9]+)$'

# Ring indicators (style "ring", ring.mode). slice8: Nerd Fonts v3 md-circle_outline (0 %) then md-circle_slice_1..8, one
# cell each, needs a Nerd Font. unicode: circle, quarter, half, three quarters, full (U+25CB U+25D4 U+25D1 U+25D5 U+25CF),
# one cell each, in Cascadia Mono. lab5: remainder at base + p (grey) then arc at base + p (heat colour), two cells, needs
# the laboratory font Statusline Rings Lab5.
RING_SLICE8_CODE_POINTS_MD_CIRCLE_OUTLINE_THEN_MD_CIRCLE_SLICE_1_TO_8=(0xF0766 0xF0A9E 0xF0A9F 0xF0AA0 0xF0AA1 0xF0AA2 0xF0AA3 0xF0AA4 0xF0AA5)
RING_UNICODE_CODE_POINTS_CIRCLE_EMPTY_QUARTER_HALF_THREE_QUARTERS_FULL=(0x25CB 0x25D4 0x25D1 0x25D5 0x25CF)
RING_LAB5_REMAINDER_BASE_CODE_POINT_U_FF000=0xFF000
RING_LAB5_ARC_BASE_CODE_POINT_U_FF080=0xFF080
# color: Lab5's ring as one colour glyph for Windows Terminal, both colours in the font (lab/radial/mkwin.py).
# shellcheck disable=SC2034 # read by the PowerShell renderer only; kept in both for parity
RING_COLOR_FONT_FAMILY='Statusline Rings Win'
RING_COLOR_FILL_BASE_CODE_POINT_U_FF100=0xFF100
RING_COLOR_DRAIN_BASE_CODE_POINT_U_FF180=0xFF180

# Windows Terminal font.face families that carry the Nerd Fonts glyphs: "<name> Nerd Font[ Mono| Propo]" or the short
# "<name> NF", "<name> NFM", "<name> NFP". Used by ring.mode auto (statusline-command.ps1 only; kept here for parity).
WT_FONT_FACE_NERD_FONT_FAMILY_NERD_FONT_OR_WORD_NF_NFM_NFP='(Nerd Font|(^|[^A-Za-z0-9])NF[MP]?([^A-Za-z0-9]|$))'

# Path of a packaged Windows Terminal: the package name (WindowsTerminal, WindowsTerminalPreview, …) and the publisher id,
# which together name its settings folder. Used by ring.mode auto (statusline-command.ps1 only; kept in both for parity).
WT_PACKAGED_EXE_PATH_WINDOWSAPPS_PACKAGE_NAME_THEN_PUBLISHER_ID='WindowsApps[\\/](Microsoft\.WindowsTerminal[A-Za-z]*)_[^\\/]*__([a-z0-9]+)[\\/]'
