#!/bin/bash
#
# The starter - the first half of the setup line and of every banana run.
#
#   setup.sh <owner>/<repo> [--branch <branch>] [--path <directory>]
#
# Installs git, git-lfs and gh, signs you in to GitHub as yourself, checks that you can see the
# repository, then fetches tools/setup.sh from that repository's main branch and hands over to
# it with the same arguments. The setup lines name Super-Banana-Studios/setup. The arguments are
# frozen: published lines are never reissued, so a new argument can only be optional.
#
# For Super-Banana-Studios/setup in a terminal, the starter draws the first frame of the banana
# look: the header and the rows of the run, with Apps working on "checking" while it checks the
# machine and the GitHub sign-in. tools/setup.sh draws over the same block (BANANA_DRAWN). Any
# other repository, or no terminal, gets the plain lines of the setup line run by hand.

set -u

CONTACT="Ask Ivan Murashka (@imurashka) or Nikolay (@nternovoy)."
POWERSHELL_LINE='& ([scriptblock]::Create((irm https://super-banana-studios.github.io/setup.ps1))) -Repo <owner>/<repo>'

repo=""
branch=""
checkout=""
admin_notice_shown=no
work=""
script=""
unset BANANA_TOKEN_IGNORED

# ----- the banana look ---------------------------------------------------------------------------
# In a terminal a run is one block drawn in place under the prompt: an empty line, the header (a
# small banana with what the run does next to it), an empty line, one row per phase with its notes
# under it, an empty line, and at the end a footer. The rules of the look (grid, glyphs, colours,
# words) are in the resolutions of "Build the banana look as a demo" and "The banana header says
# what the run does, with a small banana" (Super-Banana-Studios/claude-plugins#73, #91). The starter
# (super-banana-studios.github.io, setup.sh) draws the block first and carries a copy of these
# functions: each file is downloaded alone. With no terminal (a file, a pipe) they draw nothing.
# Bash 3.2: no ${x,,}, declare -A, mapfile, negative indexes, local -, or read -t with fractions.

ESC=$'\033' CR=$'\r' NL=$'\n'
ui_live=""

# $1: the log path as the person reads it, for the footer of a stop; $2: a file for the progress
# channel of the jobs. Opens fd 7 on what stdout is now: the block is drawn there, whatever the
# script's own output points at later.
ui_init() {
	ui_help="if you ask for help, send ${1:-the log}"
	ui_progress=${2:-}
	ui_live="" ui_color="" ui_unicode=1
	if [ -t 1 ] && [ "${TERM:-dumb}" != dumb ]; then ui_live=1; fi
	exec 7>&1
	case "${OSTYPE:-}" in
		msys* | cygwin*)
			[ -n "${WT_SESSION:-}" ] || [ "${TERM_PROGRAM:-}" = vscode ] || [ "${TERM_PROGRAM:-}" = mintty ] || ui_unicode=""
			;;
	esac
	[ "${TERM:-}" != linux ] || ui_unicode=""
	[ -z "${BANANA_ASCII:-}" ] || ui_unicode=""

	# ${#s} and ${s:0:n} count characters only in a UTF-8 locale. A Mac with LANG=C counts bytes:
	# try a UTF-8 character type for this script, and keep to ASCII separators when none works.
	# LC_ALL is never touched: what it says reaches every tool the script runs.
	ui_probe=━
	if [ "${#ui_probe}" -ne 1 ] && [ -z "${LC_ALL:-}" ]; then
		ui_ctype_was=${LC_CTYPE-unset}
		for ui_try in C.UTF-8 en_US.UTF-8; do
			{ LC_CTYPE=$ui_try; } 2>/dev/null
			ui_probe=━
			[ "${#ui_probe}" -ne 1 ] || break
		done
		if [ "${#ui_probe}" -ne 1 ]; then
			if [ "$ui_ctype_was" = unset ]; then unset LC_CTYPE; else { LC_CTYPE=$ui_ctype_was; } 2>/dev/null; fi
		fi
	fi
	g_dot=·
	[ "${#ui_probe}" -eq 1 ] || g_dot=-

	if [ -n "$ui_unicode" ]; then
		ui_frames=(⠋ ⠙ ⠹ ⠸ ⠼ ⠴ ⠦ ⠧ ⠇ ⠏)
		g_head=◆ g_ok=✓ g_full=━ g_empty=─
	else
		ui_frames=('-' '\' '|' '/')
		g_head='*' g_ok=√ g_full='=' g_empty='-'
	fi
	g_bad=× g_warn=! g_wait=· g_ask=? g_arrow=→

	c_acc="" c_look="" c_ok="" c_bad="" c_dim="" c_bold="" c_rst=""
	[ -z "$ui_live" ] || [ -n "${NO_COLOR:-}" ] || ui_colours
	ui_draws_art=""
	if [ -n "$c_rst" ] && [ -n "$ui_unicode" ] && [ "$ui_depth" -ge 256 ]; then ui_draws_art=1; fi

	# The grid: the glyph of a row at column 0, under the start of the prompt; labels, the footer
	# and lines under it at 2; details and notes under a row at 12.
	ui_label_w=8 ui_bar_w=20 ui_slow=10
	ui_spaces="                                        "
	ui_col_text="  " ui_col_note="            "
	ui_drawn=0 ui_kept=0 ui_tick=0 ui_job="" ui_alt="" ui_resized="" ui_hook="" ui_partial="" ui_reading=""
	ui_head_off=""
	ui_tty=""
	ui_head="" ui_foot="" ui_foot_tail="" ui_foot_colour="" ui_foot_notes=""
	ui_p_label=() ui_p_state=() ui_p_detail=() ui_p_notes=()
	ui_cur=0 ui_bar="" ui_n=0 ui_total=0 ui_item="" ui_shown=0 ui_since=$SECONDS
	if [ -n "$ui_live" ]; then
		ui_cols
		[ -z "$ui_progress" ] || : >"$ui_progress" || ui_progress=""
	else
		ui_progress=""
		ui_w=1000 ui_h=1000
		ui_widths
	fi
	[ -z "$ui_live" ] || trap 'ui_resized=1' WINCH
}

# Two yellows of one banana: 178 for what only decorates (the header glyph, the spinner, the bar),
# bold 172 for what asks to be looked at (!, ?, →), which must read on white too. What steps back
# (details, descriptions, rows still to come) is grey 244, not SGR 2: SGR 2 dims the text colour,
# and the dark text of a light theme stays as dark (foot). Of the greys, 244 reads best on both
# light and dark themes. Under 256 colours it stays SGR 2, never 90: some themes (Solarized dark)
# make 90 the colour of their background. The ✓ is bold 28, a dark green: a lighter green looks
# lighter than the grey details beside it on a light theme, and bold keeps it clear on a dark one.
# The × is bold 196, a pure red that reads as red on both; a softer red looks pink on white.
ui_colours() {
	c_rst="${ESC}[0m" c_dim="${ESC}[2m" c_bold="${ESC}[1m"
	ui_depth=$(tput colors 2>/dev/null)
	case "$ui_depth" in '' | *[!0-9]* | 0) ui_depth=256 ;; esac
	if [ "${TERM:-}" = linux ] || [ "$ui_depth" -lt 256 ]; then
		c_acc="${ESC}[1;33m" c_look="${ESC}[1;33m" c_ok="${ESC}[32m" c_bad="${ESC}[1;31m"
	else
		c_acc="${ESC}[38;5;178m" c_look="${ESC}[1;38;5;172m" c_ok="${ESC}[1;38;5;28m" c_bad="${ESC}[1;38;5;196m"
		c_dim="${ESC}[38;5;244m"
	fi
	# With the ASCII set on Windows, as on the classic console, which may draw neither SGR 2 nor
	# 256 colours, the grey is 90.
	case "${OSTYPE:-}" in msys* | cygwin*) [ -n "$ui_unicode" ] || c_dim="${ESC}[90m" ;; esac
}

ui_cols() {
	local s
	s=$(stty size 2>/dev/null </dev/tty)
	ui_h=${s% *}
	case "$ui_h" in '' | *[!0-9]* | 0) ui_h=24 ;; esac
	s=${s#* }
	case "$s" in '' | *[!0-9]* | 0) s=$(tput cols 2>/dev/null) ;; esac
	case "$s" in '' | *[!0-9]* | 0) s=80 ;; esac
	ui_w=$s
	ui_widths
}

# Rows end before column 80, and notes before column 72, however wide the window: a window made
# narrower down to 80 columns then never rewraps the block.
ui_widths() {
	ui_row_w=$(((ui_w < 80 ? ui_w : 80) - 1))
	ui_text_w=$(((ui_w < 73 ? ui_w - 1 : 72)))
}

ui_restore() {
	ui_keys_on
	[ -n "$ui_live" ] || return 0
	if [ -n "$ui_alt" ]; then
		printf '%s' "${ESC}[?1049l" >&7
		ui_alt="" ui_drawn=$ui_kept
	fi
	printf '%s' "${ESC}[0m${ESC}[?7h${ESC}[?25h" >&7
}

# Keys typed while the block is drawn would echo into it, and an Enter would push it down, so the
# echo is off from ui_phases on. ui_restore turns it back on at every end and every stop, and
# ui_prompt for the tool it runs. Only in the foreground: a background job that sets the terminal
# is stopped. Windows has no ps to tell.
ui_keys_off() {
	[ -n "$ui_live" ] || return 0
	if [ -z "$ui_tty" ]; then
		case "${OSTYPE:-}" in
			msys* | cygwin*) ;;
			*) ps -o pgid= -o tpgid= -p $$ 2>/dev/null | awk '$1 != $2 { exit 1 }' || return 0 ;;
		esac
		ui_tty=$(stty -g 2>/dev/null </dev/tty) || return 0
	fi
	stty -echo 2>/dev/null </dev/tty
}

# Gives the keys back as they were. What was typed while the echo was off is dropped first, so it
# does not wait at the shell prompt or answer the next question. Not on Windows, where a read of
# the console might wait for a key.
ui_keys_on() {
	[ -n "${ui_tty:-}" ] || return 0
	case "${OSTYPE:-}" in
		msys* | cygwin*) ;;
		*) stty -icanon min 0 time 0 2>/dev/null </dev/tty && cat >/dev/null 2>&1 </dev/tty ;;
	esac
	stty "$ui_tty" 2>/dev/null </dev/tty
}

# The job runs in its own process group, so a stop reaches what it started (git, curl, the Unity
# installer), which ignores SIGINT as a background job. CONT wakes a job that a read from the
# terminal has stopped, so it gets the TERM.
ui_stop_job() {
	[ -n "$ui_job" ] || return 0
	kill -TERM -- "-$ui_job" 2>/dev/null || kill -TERM "$ui_job" 2>/dev/null
	kill -CONT -- "-$ui_job" 2>/dev/null
	ui_job=""
}

# What the script adds to the end of every run, in the end and on every stop: $ui_atexit.
ui_cleanup() {
	ui_restore
	"${ui_atexit:-:}"
}

# Ends the block when the run ends early (Ctrl+C, a signal, an error): the job stops, the current
# row shows × and "stopped", and the footer says where the record is.
ui_abort() {
	ui_stop_job
	[ -n "$ui_live" ] && [ "${#ui_p_label[@]}" -gt 0 ] && [ -z "$ui_foot" ] || return 0
	[ -z "$ui_alt" ] || ui_restore
	case "${ui_p_state[ui_cur]}" in
		busy | ask) ui_p_state[ui_cur]=bad ui_p_detail[ui_cur]="stopped" ui_p_notes[ui_cur]="" ui_bar="" ;;
	esac
	ui_foot="Stopped" ui_foot_tail=$ui_help ui_foot_colour=$c_dim
	ui_draw
}

ui_interrupt() {
	ui_abort
	ui_cleanup
	trap - INT EXIT
	kill -INT $$
}

ui_on_exit() {
	local rc=$?
	[ "$rc" -eq 0 ] || ui_abort
	ui_cleanup
}

ui_traps() {
	trap 'ui_on_exit' EXIT
	trap 'ui_interrupt' INT
	trap 'ui_abort; ui_cleanup; trap - EXIT; exit 143' TERM
	trap 'ui_abort; ui_cleanup; trap - EXIT; exit 129' HUP
}

# ----- building the rows from plain text, then colour --------------------------------------------

# Appends one piece of a row: $1 its colour, $2 its text, $3 its width in columns when the text
# is not ASCII (a glyph, the bar). Text is cut to the room left; a piece with a width is drawn
# whole or not at all, so nothing is ever cut inside a character or an escape code.
ui_seg() {
	local t=$2 n
	[ "$ui_room" -gt 0 ] || return 0
	if [ -n "${3:-}" ]; then
		n=$3
		if [ "$n" -gt "$ui_room" ]; then
			ui_room=0
			return 0
		fi
	else
		[ "${#t}" -le "$ui_room" ] || t=${t:0:ui_room}
		n=${#t}
	fi
	ui_room=$((ui_room - n))
	if [ -n "$1" ] && [ -n "$t" ]; then ui_line="$ui_line$1$t$c_rst"; else ui_line="$ui_line$t"; fi
}

ui_pad() {
	ui_padded="$1$ui_spaces"
	ui_padded=${ui_padded:0:$2}
}

# The bar fills toward its value one cell a frame, so a jump of many items slides. The counter is
# right-aligned to at least 5 columns, and to the width of "total/total" when that is wider.
ui_bar_text() {
	local cells=$1 target k=0 c w=5
	target=$((ui_n * cells / (ui_total > 0 ? ui_total : 1)))
	[ "$target" -le "$cells" ] || target=$cells
	if [ "$ui_shown" -lt "$target" ]; then ui_shown=$((ui_shown + 1)); else ui_shown=$target; fi
	ui_full="" ui_empty=""
	while [ "$k" -lt "$cells" ]; do
		if [ "$k" -lt "$ui_shown" ]; then ui_full="$ui_full$g_full"; else ui_empty="$ui_empty$g_empty"; fi
		k=$((k + 1))
	done
	if [ "$ui_bar" = pct ]; then
		c="$ui_n%"
	else
		c="$ui_n/$ui_total"
		[ $((${#ui_total} * 2 + 1)) -le "$w" ] || w=$((${#ui_total} * 2 + 1))
	fi
	while [ "${#c}" -lt "$w" ]; do c=" $c"; done
	ui_counter=$c
}

ui_clock() {
	local s=$1
	ui_time="$((s / 60)):$((s % 60 / 10))$((s % 10))"
}

# The colour of one pixel of the banana: K the cut end of the stem, S the stem, Y the skin, L its
# light, D its shade, T the tip. Anything else is empty.
ui_pixel() {
	case "$1" in
		K) ui_px=58 ;;
		S) ui_px=100 ;;
		Y) ui_px=178 ;;
		L) ui_px=220 ;;
		D) ui_px=136 ;;
		T) ui_px=94 ;;
		*) ui_px="" ;;
	esac
}

# One line of the banana from two rows of pixels. A cell of one colour is a space on that
# background, which every terminal fills edge to edge; a cell of two colours is an upper half
# block on the lower colour; a cell with one half empty is a half block on the terminal's own
# background.
ui_banana_line() {
	local top=$1 bottom=$2 j=0 a b
	ui_art_line=""
	while [ "$j" -lt "${#top}" ]; do
		ui_pixel "${top:j:1}"
		a=$ui_px
		ui_pixel "${bottom:j:1}"
		b=$ui_px
		if [ -z "$a$b" ]; then
			ui_art_line="$ui_art_line "
		elif [ -z "$b" ]; then
			ui_art_line="$ui_art_line${ESC}[38;5;${a}m▀${ESC}[0m"
		elif [ -z "$a" ]; then
			ui_art_line="$ui_art_line${ESC}[38;5;${b}m▄${ESC}[0m"
		elif [ "$a" = "$b" ]; then
			ui_art_line="$ui_art_line${ESC}[48;5;${a}m ${ESC}[0m"
		else
			ui_art_line="$ui_art_line${ESC}[38;5;${a};48;5;${b}m▀${ESC}[0m"
		fi
		j=$((j + 1))
	done
}

# The banana of the header, lying on its side: 20 columns and three lines, six rows of pixels.
ui_banana() {
	ui_banana_line \
		"KS.................." \
		".SS...............YT"
	ui_art=("$ui_art_line")
	ui_banana_line \
		".YYY............YYY." \
		"..DYYLLLLLLLLLLLYYD."
	ui_art+=("$ui_art_line")
	ui_banana_line \
		"...DDYYYYYYYYYYDD..." \
		"......DDDDDDD......."
	ui_art+=("$ui_art_line")
}

# The header: the banana, with "banana" and what the run does two columns right of it; words that
# do not fit on the second line go on in the third. In a window under 41 columns, where the banana
# cannot be drawn (no colour, the ASCII set, fewer than 256 colours), and with no terminal, it is
# one line: the header glyph, "banana" in the label column, what the run does.
ui_head_rows() {
	local room words rest=""
	if [ -n "$ui_live" ] && [ -n "$ui_draws_art" ] && [ "$ui_row_w" -ge 40 ]; then
		room=$((ui_row_w - 22)) words=$ui_head
		if [ "${#words}" -gt "$room" ]; then
			words=${ui_head:0:$((room + 1))}
			words=${words% *}
			[ "${#words}" -le "$room" ] || words=${ui_head:0:room}
			rest=${ui_head:${#words}}
			rest=${rest# }
		fi
		ui_line="" ui_room=$ui_row_w
		ui_seg "" "${ui_art[0]}" 20
		ui_seg "" "  "
		ui_seg "$c_bold" "banana"
		ui_rows+=("$ui_line")
		ui_line="" ui_room=$ui_row_w
		ui_seg "" "${ui_art[1]}" 20
		ui_seg "" "  $words"
		ui_rows+=("$ui_line")
		ui_line="" ui_room=$ui_row_w
		ui_seg "" "${ui_art[2]}" 20
		[ -z "$rest" ] || ui_seg "" "  $rest"
		ui_rows+=("$ui_line")
		return 0
	fi
	ui_line="" ui_room=$ui_row_w
	ui_seg "$c_acc" "$g_head" 1
	ui_seg "" " "
	ui_seg "$c_bold" "banana"
	ui_seg "$c_dim" " $g_dot "
	ui_seg "" "$ui_head"
	ui_rows+=("$ui_line")
}

ui_row() {
	local i=$1 glyph gc lc dc cells slow
	ui_line="" ui_room=$ui_row_w
	case "${ui_p_state[i]}" in
		wait) glyph=$g_wait gc=$c_dim lc=$c_dim dc=$c_dim ;;
		busy) glyph=${ui_frames[ui_tick % ${#ui_frames[@]}]} gc=$c_acc lc=$c_bold dc="" ;;
		ask) glyph=$g_ask gc=$c_look lc=$c_bold dc="" ;;
		ok) glyph=$g_ok gc=$c_ok lc="" dc=$c_dim ;;
		warn) glyph=$g_warn gc=$c_look lc="" dc="" ;;
		*) glyph=$g_bad gc=$c_bad lc="" dc="" ;;
	esac
	ui_pad "${ui_p_label[i]}" "$ui_label_w"
	ui_seg "$gc" "$glyph" 1
	ui_seg "" " "
	ui_seg "$lc" "$ui_padded"
	ui_seg "" "  "
	slow=0
	if [ "${ui_p_state[i]}" = busy ] && [ $((SECONDS - ui_since)) -ge "$ui_slow" ]; then
		ui_clock $((SECONDS - ui_since))
		slow=$((3 + ${#ui_time}))
		[ "$ui_room" -gt "$slow" ] || slow=0
		ui_room=$((ui_room - slow))
	fi
	if [ "${ui_p_state[i]}" = busy ] && [ -n "$ui_bar" ]; then
		cells=$ui_bar_w
		[ "$ui_room" -ge $((cells + 19)) ] || cells=$((ui_room - 19))
		if [ "$cells" -ge 6 ]; then
			ui_bar_text "$cells"
			ui_seg "$c_acc" "$ui_full" "$ui_shown"
			ui_seg "$c_dim" "$ui_empty" $((cells - ui_shown))
			ui_seg "" "  "
		else
			ui_bar_text 1
		fi
		ui_seg "" "$ui_counter  "
		if [ "$slow" -gt 0 ]; then
			ui_pad "$ui_item" 18
			ui_seg "$c_dim" "$ui_padded"
		else
			ui_seg "$c_dim" "$ui_item"
		fi
	else
		ui_seg "$dc" "${ui_p_detail[i]}"
	fi
	if [ "$slow" -gt 0 ]; then
		ui_room=$((ui_room + slow))
		ui_seg "$c_dim" " $g_dot $ui_time"
	fi
}

# Word-wraps one line of text: $1 the text, $2 the prefix of every line (the column the text
# starts in), $3 its colour. A first word "->" hangs the arrow two columns left of the text, so
# every line of text starts in the column of the prefix.
ui_wrap() {
	local text=$1 pfx=$2 colour=$3 line="" word room arrow="" globbing=1 IFS=' '
	case "$-" in *f*) globbing="" ;; esac
	set -f
	room=$((ui_text_w - ${#pfx}))
	[ "$room" -ge 1 ] || room=1
	for word in $text; do
		if [ "$word" = "->" ] && [ -z "$line" ] && [ -z "$arrow" ]; then
			arrow=1
			continue
		fi
		if [ -z "$line" ]; then
			line=$word
		elif [ $((${#line} + 1 + ${#word})) -le "$room" ]; then
			line="$line $word"
		else
			ui_wrap_emit
			[ -z "$arrow" ] || arrow=cont
			line=$word
		fi
	done
	[ -z "$globbing" ] || set +f
	[ -z "$line" ] || ui_wrap_emit
}

# A word longer than the room (a long log path) may run to the edge of the window, not further.
ui_wrap_emit() {
	local cut=$((ui_w - 1 - ${#pfx}))
	[ "$cut" -ge 1 ] || cut=1
	if [ "$arrow" = 1 ]; then
		ui_rows+=("${pfx%  }$c_look$g_arrow$c_rst $colour${line:0:cut}$c_rst")
	else
		ui_rows+=("$pfx$colour${line:0:cut}$c_rst")
	fi
}

ui_notes_of() {
	local rest=$1 pfx=$2 one kind colour
	while [ -n "$rest" ]; do
		one=${rest%%"$NL"*}
		rest=${rest#*"$NL"}
		kind=${one%%|*}
		one=${one#*|}
		colour=""
		[ "$kind" != quiet ] || colour=$c_dim
		[ "$kind" != act ] || one="-> $one"
		ui_wrap "$one" "$pfx" "$colour"
	done
}

# The whole block: an empty line, the header, an empty line, the rows with their notes, an empty
# line, and at the end the footer and an empty line.
ui_build() {
	local i=0
	ui_rows=("")
	ui_head_rows
	ui_rows+=("")
	while [ "$i" -lt "${#ui_p_label[@]}" ]; do
		ui_row "$i"
		ui_rows+=("$ui_line")
		ui_notes_of "${ui_p_notes[i]}" "$ui_col_note"
		i=$((i + 1))
	done
	ui_rows+=("")
	[ -z "$ui_foot" ] || ui_foot_rows
}

ui_foot_rows() {
	ui_line="" ui_room=$ui_row_w
	ui_seg "" "$ui_col_text$ui_foot"
	if [ -n "$ui_foot_tail" ]; then
		if [ $((3 + ${#ui_foot_tail})) -le "$ui_room" ]; then
			ui_seg "$c_dim" " $g_dot "
			ui_seg "$ui_foot_colour" "$ui_foot_tail"
			ui_rows+=("$ui_line")
		else
			ui_rows+=("$ui_line")
			ui_wrap "$ui_foot_tail" "$ui_col_text" "$ui_foot_colour"
		fi
	else
		ui_rows+=("$ui_line")
	fi
	[ -z "$ui_foot_notes" ] || ui_notes_of "$ui_foot_notes" "$ui_col_text"
	ui_rows+=("")
}

# One frame is one string written with one printf: up over the lines drawn last time; each row
# cleared to its end; down to the next line with ESC[B over lines already on the screen, so a
# frame that adds no line holds no newline and leaves in one write; whatever is left below
# cleared. Mode 2026 asks the terminal to show the frame at once; others ignore it. In a window
# shorter than the block, the top of the block has scrolled away and the cursor cannot go up to
# it: the frame starts at the first row still on the screen.
ui_render() {
	local out="${ESC}[?2026h" up=$ui_drawn i n=0
	[ "$up" -le $((ui_h - 1)) ] || up=$((ui_h - 1))
	[ "$up" -ge 0 ] || up=0
	i=$((ui_drawn - up))
	[ "$up" -eq 0 ] || out="$out${ESC}[${up}A"
	while [ "$i" -lt "${#ui_rows[@]}" ]; do
		if [ "$n" -lt "$up" ]; then
			out="$out$CR${ui_rows[i]}${ESC}[K${ESC}[B"
		else
			out="$out$CR${ui_rows[i]}${ESC}[K$NL"
		fi
		i=$((i + 1)) n=$((n + 1))
	done
	printf '%s' "$out$CR${ESC}[J${ESC}[?2026l" >&7
	ui_drawn=${#ui_rows[@]}
}

ui_draw() {
	[ -n "$ui_live" ] || return 0
	[ -z "$ui_resized" ] || { ui_resized=""; ui_cols; }
	ui_build
	ui_render
}

# ----- what the script calls ----------------------------------------------------------------------

# Starts the screen of "banana <mode> [project]": first (the setup line run by hand), update, get,
# open, or nothing for the usage; an update with a project is the one that runs before banana open
# opens it. The header says what the run does, never the command the person has just typed; a
# project given as a URL or a folder is named by its last part. The header is part of the block.
# When the starter has drawn the block, it hands over the number of lines it drew in BANANA_DRAWN,
# and this draws over them.
ui_begin() {
	local name=${2:-}
	name=${name%/}
	name=${name##*/}
	name=${name%.git}
	case "${1:-}" in
		first) ui_head="setting up this computer for the studio" ;;
		update) ui_head="freshening up your apps and projects" ;;
		get) ui_head="lining up the studio projects you can get" ;;
		open) ui_head="lining up the projects you can open in Unity" ;;
		*) ui_head="showing off its tricks" ;;
	esac
	if [ -n "$name" ]; then
		case "$1" in
			update) ui_head="freshening up first, then opening $name" ;;
			get) ui_head="getting $name ready to open" ;;
			open) ui_head="opening $name in Unity" ;;
		esac
	fi
	ui_art=()
	[ -z "$ui_draws_art" ] || ui_banana
	ui_p_label=() ui_p_state=() ui_p_detail=() ui_p_notes=()
	ui_foot="" ui_foot_tail="" ui_foot_notes="" ui_cur=0 ui_bar=""
	ui_drawn=0
	case "${BANANA_DRAWN:-}" in
		'' | *[!0-9]*) ;;
		*) [ -z "$ui_live" ] || ui_drawn=$BANANA_DRAWN ;;
	esac
	unset BANANA_DRAWN
	[ -z "$ui_live" ] || printf '%s' "${ESC}[?25l${ESC}[?7l" >&7
}

# The phases, all still to come. Drawn by the first ui_phase, so a hand-over does not flash.
ui_phases() {
	local i=0
	ui_p_label=("$@")
	ui_keys_off
	while [ "$i" -lt "$#" ]; do
		ui_p_state[i]=wait ui_p_detail[i]="" ui_p_notes[i]=""
		i=$((i + 1))
	done
}

# Starts the phase with this label, with an optional detail.
ui_phase() {
	local i=0
	while [ "$i" -lt "${#ui_p_label[@]}" ] && [ "${ui_p_label[i]}" != "$1" ]; do i=$((i + 1)); done
	if [ "$i" -ge "${#ui_p_label[@]}" ]; then
		ui_restore
		printf 'ui_phase: there is no phase %s\n' "$1" >&7
		exit 70
	fi
	ui_cur=$i ui_bar="" ui_shown=0 ui_since=$SECONDS
	ui_p_state[ui_cur]=busy ui_p_detail[ui_cur]=${2:-} ui_p_notes[ui_cur]=""
	ui_draw
}

# Inside a job (BANANA_PROGRESS is set), these three report on the progress channel instead.
ui_doing() {
	[ -z "${BANANA_PROGRESS:-}" ] || { ui_report "doing $*"; return 0; }
	ui_bar="" ui_p_detail[ui_cur]=$*
	ui_draw
}
ui_act() { ui_p_notes[ui_cur]="${ui_p_notes[ui_cur]}act|$*$NL"; ui_draw; }

# Ends the current phase: ok, warn or bad, with its result in a few words.
ui_end() {
	ui_bar=""
	ui_p_state[ui_cur]=$1 ui_p_detail[ui_cur]=${2:-}
	ui_draw
}

# The last lines: "Done in m:ss" or "Stopped", then a tail after a dot: the log path (dim) or,
# with a third argument "act", words to read (not dim). Lines to act on (ui_foot_act) and plain
# lines (ui_foot_note) go right under it.
ui_finish() {
	ui_foot=$1 ui_foot_tail=${2:-} ui_foot_colour=$c_dim
	[ "${3:-}" != act ] || ui_foot_colour=""
	[ -n "$ui_live" ] || return 0
	ui_draw
	printf '%s' "${ESC}[?7h${ESC}[?25h" >&7
}

# A stop: the phase gets ×, its detail, one sentence on what to do, and the run ends.
ui_stop() {
	ui_act "$2"
	ui_end bad "$1"
	ui_finish "Stopped" "$ui_help"
}

# Reads what the job reports on its progress channel: "count <n> <total> <item>",
# "pct <n> <item>" or "doing <text>", one per line. A line cut short waits for its end.
ui_read_progress() {
	local line kind n
	while IFS= read -r -u 9 line; do
		line="$ui_partial$line" ui_partial=""
		kind=${line%% *} line=${line#* }
		case "$kind" in
			count)
				n=${line%% *} line=${line#* }
				[ "$ui_bar" = count ] || ui_shown=0
				ui_bar=count ui_n=$n ui_total=${line%% *} ui_item=${line#* }
				;;
			pct)
				n=${line%% *}
				[ "$ui_bar" = pct ] && [ "$n" -ge "$ui_n" ] || ui_shown=0
				ui_bar=pct ui_n=$n ui_total=100 ui_item=${line#* }
				;;
			doing) ui_bar="" ui_p_detail[ui_cur]=$line ;;
		esac
	done
	ui_partial="$ui_partial$line"
}

# What a job calls to report its progress.
ui_report() { [ -z "${BANANA_PROGRESS:-}" ] || printf '%s\n' "$*" >>"$BANANA_PROGRESS"; }

# Runs one command in the background, in its own process group, with no keyboard and its output
# in the log ($ui_log), and turns the spinner in the foreground until it ends. With no terminal it
# runs the command as it is. Wrap commands, not whole steps: the job is a subshell, so the
# variables it sets are lost, and an exit in it ends only the job. A job never asks the person
# anything: git gets GIT_TERMINAL_PROMPT=0 here, anything else that may ask runs through
# ui_prompt, and a job that a read from the terminal stops anyway is ended (ui_watch). The job
# reports progress with ui_report (or ui_count, ui_percent, ui_doing); $ui_hook, when set, also
# runs on every frame (for a tool with its own progress format, like the Unity CLI).
ui_run() {
	local rc pid
	[ -n "$ui_live" ] || {
		"$@"
		return
	}
	ui_partial=""
	if [ -n "$ui_progress" ]; then
		: >"$ui_progress"
		exec 9<"$ui_progress"
	fi
	set -m
	BANANA_PROGRESS=$ui_progress GIT_TERMINAL_PROMPT=0 GIT_SSH_COMMAND="${GIT_SSH_COMMAND:-ssh} -o BatchMode=yes" \
		"$@" >>"$ui_log" 2>&1 </dev/null 7>&- 8<&- 9<&- &
	pid=$!
	ui_job=$pid
	set +m
	ui_reading=1
	ui_watch "$pid"
	ui_reading=""
	wait "$pid"
	rc=$?
	ui_job=""
	[ -z "$ui_progress" ] || {
		ui_read_progress
		exec 9<&-
	}
	[ -z "$ui_hook" ] || "$ui_hook"
	return "$rc"
}

# The draw loop: a frame every 80 ms until process $1 ends. About every two seconds it also asks
# whether the job is stopped, which a tool that reads the terminal from a background job is (ssh
# asking about a host key, sudo asking for a password): that job is ended rather than left to hang
# the run. Not on Windows, where ps cannot tell.
ui_watch() {
	local polls=0
	while kill -0 "$1" 2>/dev/null; do
		[ -z "$ui_reading" ] || ui_read_progress
		[ -z "$ui_hook" ] || "$ui_hook"
		ui_draw
		if [ "$polls" -lt 3 ]; then
			polls=$((polls + 1))
			LC_ALL=C sleep 0.02
			continue
		fi
		polls=4
		LC_ALL=C sleep 0.08
		ui_tick=$((ui_tick + 1))
		if [ -n "$ui_job" ] && [ $((ui_tick % 25)) -eq 0 ]; then
			case "${OSTYPE:-}" in msys* | cygwin*) continue ;; esac
			if ps -A -o pgid= -o stat= 2>/dev/null | awk -v g="$ui_job" '$1 == g && $2 ~ /^T/ { f = 1 } END { exit !f }'; then
				printf 'A program wanted to ask something on the terminal while it ran in the background, so it was stopped.\n' >>"$ui_log"
				ui_stop_job
				return 0
			fi
		fi
	done
}

# Runs a tool that talks to the person (a sign-in, a password) in the foreground, in the
# alternate screen: the block at the top, what to do under the current row, the tool's own prompt
# under them. Afterwards the screen comes back as it was, and the rows go on.
ui_prompt() {
	local rc
	[ -n "$ui_live" ] || {
		"$@"
		return
	}
	ui_kept=$ui_drawn
	ui_p_state[ui_cur]=ask
	ui_alt=1
	printf '%s' "${ESC}[?1049h${ESC}[H${ESC}[2J" >&7
	ui_drawn=0
	ui_draw
	printf '%s' "${ESC}[?7h${ESC}[?25h" >&7
	ui_keys_on
	"$@" </dev/tty >&7 2>&7
	rc=$?
	ui_keys_off
	printf '%s' "${ESC}[?1049l${ESC}[?25l${ESC}[?7l" >&7
	ui_alt=""
	ui_drawn=$ui_kept
	ui_p_state[ui_cur]=busy ui_p_notes[ui_cur]=""
	ui_draw
	return "$rc"
}

# ----- the starter -------------------------------------------------------------------------------

# The record of the run, in the file tools/setup.sh writes after it: every step and every stop,
# with the time. In the temporary folder: Git Bash maps /tmp to %LOCALAPPDATA%\Temp, and macOS
# sets TMPDIR per user.
log_dir=${TMPDIR:-/tmp}
log_file="${log_dir%/}/banana.log"
log() { [ -n "$*" ] && printf '%s %s\n' "$(date '+%Y-%m-%d %H:%M:%S')" "$*" >>"$log_file" 2>/dev/null || true; }

# With the look, the screen shows only the block: these lines go to the record alone.
say() {
	[ -n "$ui_live" ] || printf '%s\n' "$*"
	log "$*"
}

step() {
	[ -n "$ui_live" ] || printf '\n==> %s\n' "$*"
	log "==> $*"
}

# With the look, a stop is the current row with a cross and a few words, and one sentence to act
# on: a first sentence of at most 40 characters gives the words, the rest of the message the
# sentence. A longer first sentence gives "stopped", and the whole message is the sentence.
fail() {
	local message=$* first rest
	log "STOPPED: $message"
	if [ -n "$ui_live" ] && [ "${#ui_p_label[@]}" -gt 0 ]; then
		log "$CONTACT"
		first=${message%%. *}
		if [ "$first" = "$message" ]; then
			first=${message%.} rest=""
		else
			rest=${message#*. }
		fi
		if [ "${#first}" -le 40 ]; then
			ui_stop "$first" "${rest:-Run banana again.}"
		else
			ui_stop "stopped" "$message"
		fi
		exit 1
	fi
	printf '\n%s\n%s\n' "$message" "$CONTACT" >&2
	exit 1
}

# True when what gh printed ($1) says that GitHub is down or limits requests, not that the account
# cannot see the repository: an HTTP 5xx or 429 ("HTTP 503 (https://api.github.com/graphql)" from
# gh repo view, "gh: HTTP 503" from gh api), a rate limit ("GraphQL: API rate limit exceeded for
# user ID 1.", "gh: API rate limit exceeded ... (HTTP 403)", a secondary rate limit), or no
# connection. src/lib/run.sh of Super-Banana-Studios/setup has the same function: keep both alike.
github_down() {
	printf '%s\n' "$1" | grep -Eiq 'HTTP (5[0-9][0-9]|429)|rate limit|error connecting to|timeout|connection (reset|refused)'
}

usage() {
	printf '%s\n' \
		"Usage: setup.sh <owner>/<repo> [--branch <branch>] [--path <directory>]" \
		"" \
		"  <owner>/<repo>   the repository whose tools/setup.sh runs next, for example Super-Banana-Studios/setup" \
		"  --branch         passed on to that script" \
		"  --path           passed on to that script"
}

admin_notice() {
	if [ "$admin_notice_shown" = no ]; then
		admin_notice_shown=yes
		say ""
		say "Some of this installs software, which needs administrator rights on this machine."
		say "You will be asked for your password or to approve a prompt. That is expected."
	fi
}

while [ $# -gt 0 ]; do
	case "$1" in
		--branch)
			[ $# -ge 2 ] || fail "--branch needs a branch name after it."
			branch=$2
			shift 2
			;;
		--path)
			[ $# -ge 2 ] || fail "--path needs a directory after it."
			checkout=$2
			shift 2
			;;
		-h | --help)
			usage
			exit 0
			;;
		-*)
			usage >&2
			fail "$1 is not an option this line knows."
			;;
		*)
			if [ -n "$repo" ]; then
				usage >&2
				fail "Only one repository can be given, and it already is $repo."
			fi
			repo=$1
			shift
			;;
	esac
done

if [ -z "$repo" ]; then
	say "This line needs to know which project to set up, and it was pasted without that part."
	say ""
	usage
	fail "Ask the person who onboarded you for the full line - theirs already carries the project."
fi

case "$repo" in
	*/*/* | */ | /* | *" "*) fail "\"$repo\" is not a repository name. It looks like owner/repository, for example my-org/my-project." ;;
	*/*) ;;
	*) fail "\"$repo\" is not a repository name. It looks like owner/repository, for example my-org/my-project." ;;
esac

kernel=$(uname -s)
machine=$(uname -m)

case "$kernel" in
	Darwin) os=macos ;;
	MINGW* | MSYS* | CYGWIN*) os=windows ;;
	Linux) os=linux ;;
	*) os=$kernel ;;
esac

# The record as the person reads it, for the footer of a stop: a Windows path on Windows.
log_shown=$log_file
if [ "$os" = windows ]; then
	log_shown=$(cygpath -w "$log_file" 2>/dev/null) || log_shown=$log_file
fi

# The files of this run: the progress channel of the look and the answers of commands that run as
# jobs. Gone when the run ends here or hands over.
work=$(mktemp -d) || fail "A temporary file could not be created."
starter_cleanup() {
	[ -z "$work" ] || rm -rf "${work:?}"
	[ -z "$script" ] || rm -f "${script:?}"
}
ui_init "$log_shown" "$work/progress"
ui_log=$log_file
ui_atexit=starter_cleanup
ui_traps

# The look is drawn for the studio's own setup repository only, and only when the record can be
# written: with the look, everything the starter and its tools print goes there, so nothing can
# write over the block, and nothing can wait on a prompt nobody sees.
case "$(printf '%s' "$repo" | tr '[:upper:]' '[:lower:]')" in
	super-banana-studios/setup) ;;
	*) ui_live="" ;;
esac
if [ -n "$ui_live" ] && ! { : >>"$log_file"; } 2>/dev/null; then
	ui_live=""
fi
if [ -n "$ui_live" ]; then
	exec >>"$log_file" 2>&1 </dev/null
fi

log "----- the starter started on $kernel $machine: setup.sh $repo${branch:+ --branch $branch}${checkout:+ --path $checkout}"

# The rows of the mode banana runs in: BANANA_MODE and BANANA_PROJECT come from the banana command,
# and the setup line itself sets neither, which is an update whose header says that it sets this
# computer up. banana open names in BANANA_OPENING the project it opens after an update. banana get
# with no project shows the list of projects, which has one row.
first_phase=Apps
first_since=0
if [ -n "$ui_live" ]; then
	mode=$(printf '%s' "${BANANA_MODE:-update}" | tr '[:upper:]' '[:lower:]')
	project=${BANANA_PROJECT:-}
	head_mode=$mode
	[ -n "${BANANA_MODE:-}" ] || head_mode=first
	ui_begin "$head_mode" "${BANANA_OPENING:-$project}"
	if [ "$mode" = get ] && [ -z "$project" ]; then
		first_phase=Projects
		ui_phases Projects
	elif [ "$mode" = get ]; then
		ui_phases Apps Sign-in Download AI Editors
	else
		ui_phases Apps Sign-in Projects AI Editors
	fi
	ui_phase "$first_phase" checking
fi

# The GitHub sign-in and the access stop belong to the Sign-in row. While Sign-in is the current
# row, Apps waits again. The list of projects has only its one row, which shows them itself.
accounts_row() {
	if [ "$first_phase" = Apps ]; then
		first_since=$ui_since
		ui_p_state[ui_cur]=wait ui_p_detail[ui_cur]=""
		ui_phase Sign-in "$1"
	else
		ui_doing "$1"
	fi
}

first_row_again() {
	if [ "$first_phase" = Apps ]; then
		ui_p_state[ui_cur]=wait ui_p_detail[ui_cur]=""
		ui_phase Apps checking
		ui_since=$first_since
	else
		ui_doing checking
	fi
}

unsupported() {
	fail "This line supports Windows 10 version 21H1 or newer and Windows 11 (x64), Macs with Apple Silicon and Linux (x64). Your machine is $*."
}

log "==> Checking this machine"

case "$os" in
	macos)
		[ "$machine" = arm64 ] || unsupported "a Mac with an Intel processor ($machine)"
		[ "$(id -u)" != 0 ] || fail "Run this line as yourself, without sudo. It will ask for your password when it needs it."
		;;
	windows)
		[ "$machine" = x86_64 ] || unsupported "Windows on $machine"
		;;
	linux)
		[ "$machine" = x86_64 ] || unsupported "Linux on $machine"
		[ "$(id -u)" != 0 ] || fail "Run this line as yourself, without sudo. It will ask for your password when it needs it."
		;;
	*)
		unsupported "$kernel $machine"
		;;
esac

case "$os" in
	macos) say "Setting up $repo on macOS ($machine)." ;;
	linux) say "Setting up $repo on Linux ($machine)." ;;
	*) say "Setting up $repo on Windows ($machine)." ;;
esac
say "You need administrator rights on this machine and a GitHub account in the organization."

# Homebrew's installer asks for Enter and the password itself, so it runs as a prompt.
install_homebrew() {
	/bin/bash -c "$(curl -fsSL https://raw.githubusercontent.com/Homebrew/install/HEAD/install.sh)"
}

if [ "$os" = macos ]; then
	if [ ! -x /opt/homebrew/bin/brew ]; then
		admin_notice
		step "Installing Homebrew, which also installs Apple's command line tools (they carry git)"
		if [ -n "$ui_live" ]; then
			ui_doing "installing Homebrew"
			ui_act "Homebrew installs first. Press Enter when it asks, and type the password you use to unlock this Mac. It stays hidden while you type."
		fi
		ui_prompt install_homebrew ||
			fail "Homebrew did not install, so git, git-lfs and gh cannot be installed either."
		[ -z "$ui_live" ] || ui_doing checking
	fi
	[ -x /opt/homebrew/bin/brew ] || fail "Homebrew is not at /opt/homebrew/bin/brew after installing it."
	eval "$(/opt/homebrew/bin/brew shellenv)"

	if ! ui_run brew list --formula git-lfs >/dev/null 2>&1; then
		admin_notice
		step "Installing Git LFS"
		ui_run brew install git-lfs || fail "Git LFS did not install."
	fi
	if ! ui_run brew list --formula gh >/dev/null 2>&1; then
		admin_notice
		step "Installing the GitHub CLI"
		ui_run brew install gh || fail "The GitHub CLI did not install."
	fi
fi

# With the look, the package manager runs as a job with no keyboard, so the password is asked
# first, as a prompt, and the job uses the time sudo then keeps it ("sudo -n").
ask_password() {
	[ -n "$ui_live" ] || return 0
	sudo -n true 2>/dev/null && return 0
	ui_doing "asking for your password"
	ui_act "Type the password you use to unlock this computer. It stays hidden while you type."
	ui_prompt sudo -v ||
		fail "The password was not accepted. Run banana again and type the password you use to unlock this computer."
	ui_doing checking
}

as_root() {
	if [ -n "$ui_live" ]; then
		sudo -n "$@"
	else
		sudo "$@"
	fi
}

# Arch names the GitHub CLI github-cli.
install_with_pacman() { as_root pacman -S --needed --noconfirm $(printf '%s\n' $missing | sed 's/^gh$/github-cli/'); }
install_with_apt() { as_root apt-get update && as_root apt-get install -y $missing; }
install_with_dnf() { as_root dnf install -y $missing; }

# Linux: the system package manager installs whichever of the three is missing - pacman on Arch
# and its derivatives, apt on Debian and Ubuntu, dnf on Fedora. A tool that is already there stays
# as it is, whoever installed it, and is updated with the rest of the system.
if [ "$os" = linux ]; then
	missing=""
	command -v git >/dev/null 2>&1 || missing="$missing git"
	git lfs version >/dev/null 2>&1 || missing="$missing git-lfs"
	command -v gh >/dev/null 2>&1 || missing="$missing gh"
	if [ -n "$missing" ]; then
		admin_notice
		step "Installing$missing"
		if command -v pacman >/dev/null 2>&1; then
			manager=pacman
		elif command -v apt-get >/dev/null 2>&1; then
			manager=apt
		elif command -v dnf >/dev/null 2>&1; then
			manager=dnf
		else
			fail "This Linux has none of pacman, apt or dnf. Install$missing yourself, then run the line again."
		fi
		ask_password
		ui_run "install_with_$manager" || fail "$manager did not install$missing."
	fi
fi

command -v git >/dev/null 2>&1 || fail "git is still not there after the install step."
if ! command -v gh >/dev/null 2>&1; then
	if [ "$os" = windows ]; then
		fail "The GitHub CLI is missing. On Windows, run this line in PowerShell instead: $POWERSHELL_LINE"
	fi
	fail "The GitHub CLI is still not there after the install step."
fi

# A redirection after ui_run is for the plain lines only: with the look, the job's output goes to
# the record.
ui_run git lfs install >/dev/null || fail "git lfs install failed, so large files would not be downloaded."

step "Checking the GitHub sign-in"
# GH_TOKEN and GITHUB_TOKEN beat a stored sign-in at everything, and while either is set the
# GitHub tool refuses to sign anyone in at all - "The value of the GITHUB_TOKEN environment
# variable is being used for authentication". A machine with a stale one in its shell profile
# therefore stops here: measured on a colleague's Mac on 2026-09-15. A stale token also makes
# the access check below fail on an account that can read the repository. The project's own
# script drops the two the same way, but this step runs first, so it has to do it too; exec
# below carries the cleared environment on. With the look, the screen says nothing here:
# BANANA_TOKEN_IGNORED tells tools/setup.sh to say it in its Sign-in row, with the profile file
# that sets the token, or "-" when none was found.
if [ -n "${GH_TOKEN:-}" ] || [ -n "${GITHUB_TOKEN:-}" ]; then
	unset GH_TOKEN GITHUB_TOKEN
	say "Your shell sets a GitHub token in GH_TOKEN or GITHUB_TOKEN, and GitHub's tool uses it"
	say "instead of your account. It is ignored for this run, and you sign in as yourself below."
	token_profile=-
	for profile in "$HOME/.zshrc" "$HOME/.zprofile" "$HOME/.bashrc" "$HOME/.bash_profile" "$HOME/.profile"; do
		if [ -f "$profile" ] && grep -q "GH_TOKEN\|GITHUB_TOKEN" "$profile" 2>/dev/null; then
			say "It is set in $profile and comes back in every new terminal - take it out there."
			token_profile=$profile
			break
		fi
	done
	[ -z "$ui_live" ] || export BANANA_TOKEN_IGNORED="$token_profile"
fi
# A GitHub outage or a rate limit is not a missing access: the person waits and runs it again.
# $1 what gh printed, $2 what it was doing.
stop_on_github_down() {
	local again="the line"
	github_down "$1" || return 0
	[ -z "${BANANA_MODE:-}" ] ||
		again="banana $(printf '%s' "$BANANA_MODE" | tr '[:upper:]' '[:lower:]')${BANANA_PROJECT:+ $BANANA_PROJECT}"
	if [ -n "$ui_live" ]; then
		log "STOPPED: GitHub did not answer $2"
		accounts_row ""
		ui_stop "GitHub is not answering" "Wait a few minutes, then run $again again."
		exit 1
	fi
	fail "GitHub did not answer $2: it is down or busy for now ($(printf '%s\n' "$1" | head -n 1)). Run $again again in a few minutes."
}

# In a full GitHub outage gh auth status fails as for a bad sign-in: "The token in keyring is
# invalid", with no "HTTP 503" that github_down reads. One request with the stored sign-in tells
# them apart: a bad sign-in gets "Bad credentials (HTTP 401)", no sign-in exit 4, an outage what
# github_down reads. tools/setup.sh does the same.
check_sign_in() { gh api user --jq .login >/dev/null 2>"$work/sign-in"; }

if ui_run gh auth status --hostname github.com >/dev/null 2>&1; then
	if [ -n "$ui_live" ]; then
		log "Already signed in to GitHub."
	else
		say "Already signed in as $(gh api user --jq .login 2>/dev/null)."
	fi
else
	if ! ui_run check_sign_in; then
		log "gh: $(cat "$work/sign-in" 2>/dev/null)"
		stop_on_github_down "$(cat "$work/sign-in" 2>/dev/null)" "the check of your GitHub sign-in"
	fi
	say "The GitHub tool asks two things first: whether git may use this sign-in too - answer Y - and"
	say "then shows a code and waits for Enter. Enter opens the browser: sign in with your GitHub"
	say "account there, type the code, then come back here."
	if [ -n "$ui_live" ]; then
		accounts_row "your GitHub account"
		ui_act "Answer Y, then press Enter. Your browser opens: sign in and type the code shown below, then come back here."
	fi
	ui_prompt gh auth login --hostname github.com --web --git-protocol https ||
		fail "The GitHub sign-in did not finish, so nothing further can be downloaded."
	[ -z "$ui_live" ] || first_row_again
fi
ui_run gh auth setup-git --hostname github.com >/dev/null 2>&1 || fail "git could not be pointed at your GitHub sign-in."

github_login() { gh api user --jq .login >"$work/login"; }
check_access() { gh repo view "$repo" --json name >/dev/null 2>"$work/access"; }

step "Checking access"
ui_run check_access
access=$?
if [ "$access" -ne 0 ]; then
	if [ "$access" -eq 4 ]; then
		fail "You are not signed in to GitHub, so your access to $repo cannot be checked. Run the line again."
	fi
	log "gh: $(cat "$work/access" 2>/dev/null)"
	stop_on_github_down "$(cat "$work/access" 2>/dev/null)" "the check of your access to $repo"
	ui_run github_login 2>/dev/null
	who=$(cat "$work/login" 2>/dev/null)
	if [ -n "$ui_live" ]; then
		log "STOPPED: no access to $repo for ${who:-unknown}"
		accounts_row ""
		ui_stop "no access to the studio on GitHub" "Ask Nikolay to add your GitHub account (${who:-unknown}) to the studio, then run banana update again."
		exit 1
	fi
	fail "Your GitHub account (${who:-unknown}) cannot see $repo, so it is either not there or not yours to read yet. You are probably not in the Super Banana dev team."
fi
say "You can read $repo."

download_setup_script() {
	gh api "repos/$repo/contents/tools/setup.sh" -H "Accept: application/vnd.github.raw" >"$script" 2>"$work/download"
}

log "==> Downloading the setup script"
script=$(mktemp) || fail "A temporary file could not be created."
if ! ui_run download_setup_script; then
	log "gh: $(cat "$work/download" 2>/dev/null)"
	stop_on_github_down "$(cat "$work/download" 2>/dev/null)" "the download of tools/setup.sh from $repo"
	fail "$repo has no tools/setup.sh on its main branch, so there is nothing to run after this point."
fi
[ -s "$script" ] || fail "tools/setup.sh came back empty from $repo."

set -- "$repo"
[ -n "$branch" ] && set -- "$@" --branch "$branch"
[ -n "$checkout" ] && set -- "$@" --path "$checkout"

# The hand-over: tools/setup.sh draws over the lines of the block (BANANA_DRAWN, the header
# included). The cursor, autowrap and the echo of keys come back in case it never starts, and it
# gets the terminal as stdin, stdout and stderr again. stdin comes in a second exec: when /dev/tty
# cannot be opened, a failed redirection undoes the whole exec, and stdout would stay in the record.
#
# The starter waits for tools/setup.sh instead of an exec, so that it removes the downloaded copy
# when the run ends. tools/setup.sh draws the end of the block and every stop, so the starter's
# own end is off. The signals get a handler that does nothing: bash runs it only after
# tools/setup.sh has ended, and a signal ignored with '' would stay ignored in tools/setup.sh too.
step "Handing over to the setup script of $repo"
export BANANA_DRAWN=$ui_drawn
rm -rf "${work:?}"
work=""
ui_keys_on
if [ -n "$ui_live" ]; then
	printf '%s' "${ESC}[?7h${ESC}[?25h" >&7
	exec >&7 2>&7 7>&-
	exec </dev/tty
else
	exec 7>&-
fi
trap - EXIT
trap : INT TERM HUP
bash "$script" "$@"
script_status=$?
rm -f "${script:?}"
exit "$script_status"
