# shellcheck shell=bash
# The interactive menu, drawn with dialog and organised by task for someone
# new to the repository. It has no build logic. Every entry assembles a
# build.sh command, shows it, runs it behind a progress screen and comes back.
# The output of the run goes to workspace/<board>/logs/.
#
# workspace/.last, readable by its owner only, remembers the answers between
# runs. It holds the board and, per board, the kernel type, the options, the
# board address and the reboot answer. It holds the password only when the
# user agrees. MENU_DRY_RUN=1 prints the commands instead of running them.
#
# Every dialog is MENU_W wide and as high as its text. This file folds the
# text at word boundaries, so dialog never breaks a line itself. A field is a
# "Label:" in a column MENU_KW wide. Paths are relative to the repository,
# which the line above the dialog names.

# The remembered answers are next to the workspaces. MENU_LAST=<file> is for
# tests.
MENU_LAST="${MENU_LAST:-${WORKSPACE_ROOT:-${RDK_ROOT}/workspace}/.last}"
# Arguments appended after --variant, such as --reboot for install.
MENU_EXTRA=()

# menu_command <board> <target> <sub> <variant> [VAR=value...]
# Set MENU_ENV, MENU_ARGS and MENU_LINE, the equivalent command line, and print
# it. An empty <sub> or <variant> is left out, and SSHPASS is not shown.
menu_command() {
	local board="$1" target="$2" sub="$3" variant="$4" a line=""
	shift 4
	MENU_ENV=("$@")
	MENU_ARGS=("${board}" "${target}")
	[ -z "${sub}" ] || MENU_ARGS+=("${sub}")
	[ -z "${variant}" ] || MENU_ARGS+=(--variant "${variant}")
	MENU_ARGS+=("${MENU_EXTRA[@]}")
	for a in "${MENU_ENV[@]}"; do
		case "${a%%=*}" in
			SSHPASS) line+="SSHPASS=*** " ;;
			*)       line+="${a%%=*}=$(printf '%q' "${a#*=}") " ;;
		esac
	done
	line+="./build.sh"
	for a in "${MENU_ARGS[@]}"; do line+=" $(printf '%q' "${a}")"; done
	MENU_LINE="${line}"
	echo "${line}"
}

menu_last_get() {
	local line
	[ -f "${MENU_LAST}" ] || return 0
	# The value is everything after the first "=", also a "=" at its end.
	while IFS= read -r line; do
		[ "${line%%=*}" = "$1" ] && { echo "${line#*=}"; return 0; }
	done < "${MENU_LAST}"
}

menu_last_set() {
	local tmp="${MENU_LAST}.tmp"
	mkdir -p "$(dirname "${MENU_LAST}")" || return 0
	( umask 077
	  { [ ! -f "${MENU_LAST}" ] || awk -v k="$1=" 'index($0, k) != 1' "${MENU_LAST}"; echo "$1=$2"; } > "${tmp}" ) &&
		mv "${tmp}" "${MENU_LAST}"
}

menu_last_del() {
	local tmp="${MENU_LAST}.tmp"
	[ -f "${MENU_LAST}" ] || return 0
	( umask 077; awk -v k="$1=" 'index($0, k) != 1' "${MENU_LAST}" > "${tmp}" ) && mv "${tmp}" "${MENU_LAST}"
}

MENU_W=76
MENU_KW=14

# The menu uses the terminal's alternate screen, so the shell's own screen and
# scrollback are unchanged when the menu ends. dialog on its own would switch
# back between two boxes or, as it does by default in an xterm, draw on the
# shell's screen. So dialog gets a terminal description without the two switch
# sequences, in MENU_TI, and the menu switches screens itself.
menu_screen() {
	MENU_TI="$(mktemp -d 2>/dev/null)" || MENU_TI=""
	[ -n "${MENU_TI}" ] || return 0
	if ! infocmp -x 2>/dev/null | sed -E 's/(^|[[:space:]])(smcup|rmcup)=[^,]*,//g' |
		tic -x -o "${MENU_TI}" - 2>/dev/null; then
		rm -rf "${MENU_TI}"
		MENU_TI=""
	fi
}

menu_dialog() {
	if [ -n "${MENU_TI:-}" ]; then
		printf '\033[?1049h' > /dev/tty
		TERMINFO="${MENU_TI}" dialog "$@"
	else
		dialog "$@"
	fi
}

# Run dialog with its answer on stdout. MENU_TITLE names the screen. dialog
# shows the text as passed and keeps line breaks and runs of spaces.
menu_dlg() {
	menu_dialog --title " ${MENU_TITLE:-rdk-utils} " --backtitle "rdk-utils in ${RDK_ROOT}   (keys or mouse)" \
		--cr-wrap --no-collapse --colors "$@" 3>&1 1>&2 2>&3
}

# Go back to the shell's screen. Without the alternate screen, dialog drew its
# backdrop there, so erase it from the home position with the colours reset.
# "Erase display" alone leaves coloured blank lines behind in terminals that
# scroll the screen away instead, such as xterm.js.
menu_clear() {
	# This also runs after an interrupted dialog, so turn mouse reporting off and
	# restore the tty settings.
	printf '\033[?1000l\033[?1006l\033[0m'
	if [ -n "${MENU_TI:-}" ]; then
		printf '\033[?1049l'
	else
		printf '\033[H\033[J'
	fi
	[ -z "${MENU_STTY:-}" ] || stty "${MENU_STTY}" 2>/dev/null
}

# Print <path> relative to the repository when it is inside it.
menu_path() {
	case "$1" in
		"${RDK_ROOT}"/*) echo "${1#"${RDK_ROOT}"/}" ;;
		*)               echo "$1" ;;
	esac
}

# menu_kv <label> <value> prints one field. A long value continues in its column.
menu_kv() {
	local label="$1:" line
	while IFS= read -r line; do
		printf "%-${MENU_KW}s%s\n" "${label}" "${line}"
		label=""
	done < <(printf '%s\n' "$2" | fold -s -w $((MENU_W - 6 - MENU_KW)) | sed 's/ *$//')
}

# menu_fit <text> <rows around the text> [<list rows>]
# Fold <text> into MENU_T and size the dialog. It is MENU_H high and has a
# list of MENU_N rows. Both shrink to fit the terminal, and the list then scrolls.
menu_fit() {
	local around="$2" list="${3:-0}" rows lines
	MENU_T="$(printf '%b' "$1" | fold -s -w $((MENU_W - 6)) | sed 's/ *$//')"
	lines="$(printf '%s\n' "${MENU_T}" | wc -l)"
	rows="$(tput lines 2>/dev/null)" || rows=24
	MENU_N="${list}"
	MENU_H=$((lines + around + list))
	if [ "${MENU_H}" -gt $((rows - 3)) ]; then
		MENU_N=$((list - (MENU_H - (rows - 3))))
		[ "${MENU_N}" -ge 3 ] || MENU_N=3
		[ "${list}" -gt 0 ] || MENU_N=0
		MENU_H=$((rows - 3))
	fi
}

# menu_msg <text> shows a message. menu_ask <text> [dialog options] asks yes or no.
menu_msg() { menu_fit "$1" 4; menu_dlg --msgbox "${MENU_T}" "${MENU_H}" "${MENU_W}"; }
menu_ask() {
	local text="$1"
	shift
	menu_fit "${text}" 4
	menu_dlg "$@" --yesno "${MENU_T}" "${MENU_H}" "${MENU_W}"
}

# menu_list <text> [dialog options] -- <tag> <item>...
# The list fills the width of the dialog, whatever the length of its entries.
menu_list() {
	local text="$1" opts=() items=() tagw=0 notags=0 i w
	shift
	while [ $# -gt 0 ] && [ "$1" != -- ]; do
		[ "$1" != --no-tags ] || notags=1
		opts+=("$1")
		shift
	done
	shift
	items=("$@")
	if [ "${notags}" = 0 ]; then
		for ((i = 0; i < ${#items[@]}; i += 2)); do
			[ "${#items[i]}" -le "${tagw}" ] || tagw="${#items[i]}"
		done
		tagw=$((tagw + 1))
	fi
	w=$((MENU_W - 8 - tagw))
	for ((i = 1; i < ${#items[@]}; i += 2)); do
		[ "${#items[i]}" -le "${w}" ] || items[i]="${items[i]:0:w-3}..."
		items[i]="$(printf "%-${w}s" "${items[i]}")"
	done
	menu_fit "${text}" 6 $((${#items[@]} / 2))
	menu_dlg "${opts[@]}" --menu "${MENU_T}" "${MENU_H}" "${MENU_W}" "${MENU_N}" "${items[@]}"
}

# What a sub-command of the "Reset" list does.
declare -gA MENU_SUB_DESC=(
	[reset-src]="Discard your changes to the source files"
	[defconfig]="Reset the kernel configuration to the board default"
	[force]="Discard your changes to the source files, then build"
)
# The sub-commands that discard something, which "Reset" lists.
MENU_RESET_SUBS="defconfig reset-src force"

# The stages of <target> for the progress screen.
menu_stages() {
	case "$1" in
		all) printf '%s\n' "${ALL_TARGETS[@]}" ;;
		*)   echo "$1" ;;
	esac | grep .
}

menu_time() { printf '%d min %02d s' $(($1 / 60)) $(($1 % 60)); }

# The progress screen is one dialog --progressbox, fed on fd MENU_PFD. A new
# dialog for every update clears the screen each time, which flickers. The
# progressbox shows the last lines it read, so every update is one screen of
# exactly MENU_PARGS[0] lines. Its keyboard is a pipe that stays empty, so a
# key or a click reaches menu_run_bg and not dialog. MENU_PARGS holds the
# number of lines and the dialog options.
menu_progress_open() {
	exec {MENU_PFD}> >(
		trap '' INT
		exec 4< <(exec sleep infinity)
		hold=$!
		menu_dialog "${MENU_PARGS[@]:1}" --input-fd 4 \
			--progressbox $((MENU_PARGS[0] + 2)) "${MENU_W}" > /dev/tty 2>&1
		kill "${hold}" 2>/dev/null
	)
	MENU_PPID=$!
}

# menu_progress <text> shows a new screen. "\n" in <text> ends a line. It
# opens the screen when it is not open, or no longer.
menu_progress() {
	[ -n "${MENU_PPID:-}" ] && kill -0 "${MENU_PPID}" 2>/dev/null || { menu_progress_close; menu_progress_open; }
	printf '%b\n' "$1" >&"${MENU_PFD}" 2>/dev/null
}

menu_progress_close() {
	[ -n "${MENU_PPID:-}" ] || return 0
	exec {MENU_PFD}>&-
	wait "${MENU_PPID}" 2>/dev/null
	MENU_PPID=""
}

# Run the command behind a progress screen, with its output in <log>. The
# screen lists every stage with its state and time, and the last log line, so
# the user sees that a long stage is still running. A line
# "==> <board>: <stage>" in the log starts a stage. A key or a mouse click
# asks whether to stop the run. Sets MENU_TIME and MENU_STOPPED.
menu_run_bg() {
	local log="$1" pid n i=0 j name last src now text key ask start="${SECONDS}" stages=() began=() w=$((MENU_W - 6))
	shift
	stages=("$@")
	n="${#stages[@]}"
	began[0]="${start}"
	MENU_STOPPED=0
	mkdir -p "$(dirname "${log}")" || return 1
	# The run gets its own session. Ctrl-C then reaches only the menu, which
	# asks first, and the menu can stop the whole run as one process group.
	setsid env "${MENU_ENV[@]}" "${RDK_ROOT}/build.sh" --no-menu "${MENU_ARGS[@]}" > "${log}" 2>&1 < /dev/null &
	pid=$!
	ask=0
	trap 'ask=1' INT
	MENU_PPID=""
	# The lines of the text below.
	MENU_PARGS=($((n + 6)) --title " ${MENU_TITLE}: running "
		--backtitle "rdk-utils in ${RDK_ROOT}   (to stop: Esc, or click anywhere)")
	# A write to a progress screen that ended fails, and does not end the menu.
	trap '' PIPE
	while kill -0 "${pid}" 2>/dev/null; do
		now="${SECONDS}"
		name="$(grep -a "^==> ${BOARD}: " "${log}" 2>/dev/null | tail -n 1 | awk '{print $3}')"
		for ((j = i + 1; j < n; j++)); do
			[ "${stages[j]}" = "${name}" ] || continue
			# The stages in between ran too fast to show.
			while [ "${i}" -lt "${j}" ]; do i=$((i + 1)); began[i]="${now}"; done
		done
		text="\n"
		for ((j = 0; j < n; j++)); do
			if [ "${j}" -lt "${i}" ]; then
				text+="$(printf '  %-9s%-14s%s' done "${stages[j]}" "$(menu_time $((began[j + 1] - began[j])))")\n"
			elif [ "${j}" = "${i}" ]; then
				text+="$(printf '  %-9s%-14s%s' running "${stages[j]}" "$(menu_time $((now - began[j])))")\n"
			else
				text+="$(printf '  %-9s%s' waiting "${stages[j]}")\n"
			fi
		done
		last="$(tail -n 1 "${log}" 2>/dev/null | tr -cd '[:print:]' | sed 's/^ *//;s/\\/\\\\/g' | cut -c1-$((w - 2)))"
		src="$(grep -a '^Source: ' "${log}" 2>/dev/null | tail -n 1 | tr -cd '[:print:]' | sed 's/\\/\\\\/g' | cut -c1-$((w - 2)))"
		text+="\n  ${src}\n  ${last}\n\n  "
		# With one stage the total is the time of that stage, shown above.
		[ "${n}" -le 1 ] || text+="Total: $(menu_time $((now - start))).  "
		text+="To stop: press Esc, or click anywhere."
		menu_progress "${text}"
		# Mouse reporting, for a click. dialog does not ask for it.
		printf '\033[?1000h\033[?1006h' > /dev/tty
		# Wait one second. A key or a mouse click ends the wait and asks to stop.
		if IFS= read -rsn1 -t 1 key < /dev/tty; then
			while IFS= read -rsn1 -t 0.05 key < /dev/tty; do :; done
			ask=1
		fi
		[ "${ask}" = 1 ] && kill -0 "${pid}" 2>/dev/null || continue
		ask=0
		menu_progress_close
		if MENU_TITLE="${MENU_TITLE}: stop?" menu_ask "The run goes on while you decide.\n\nStop it now? What is built so far is kept, and a later run continues from there." \
			--yes-label "Stop" --no-label "Continue" --defaultno; then
			MENU_STOPPED=1
			kill -TERM -- "-${pid}" 2>/dev/null
			for ((j = 0; j < 50; j++)); do
				kill -0 -- "-${pid}" 2>/dev/null || break
				sleep 0.2
			done
			kill -KILL -- "-${pid}" 2>/dev/null
		fi
	done
	menu_progress_close
	trap - PIPE
	printf '\033[?1000l\033[?1006l' > /dev/tty
	trap 'exit 130' INT
	MENU_TIME="$(menu_time $((SECONDS - start)))"
	wait "${pid}"
}

# The "Output directory:" lines that <target> printed in <log>, not those of the
# targets it ran on the way.
menu_output_dirs() {
	awk -v board="${BOARD}:" -v target="$2" '
		$1 == "==>" && $2 == board { current = $3; next }
		current == target && sub(/^Output directory: /, "") && !seen[$0]++' "$1"
}

# menu_check_build <log> runs verify after "Build the kernel", with its output
# in a log next to <log>, and prints the line for the result screen.
menu_check_build() {
	local vlog="${1%.log}-verify.log" res fails
	menu_dialog --title " ${MENU_TITLE} " --infobox "\n  Checking the build..." 5 "${MENU_W}" > /dev/tty
	if "${RDK_ROOT}/build.sh" --no-menu "${MENU_ARGS[0]}" verify > "${vlog}" 2>&1 < /dev/null; then
		menu_kv Check "OK, $(grep -a -A1 '^Result$' "${vlog}" | tail -n 1 | sed 's/^ *//')"
		return 0
	fi
	res="$(grep -a -A1 '^Result$' "${vlog}" | tail -n 1 | sed 's/^ *//')"
	fails="$(grep -a '^  FAIL  ' "${vlog}" | head -n 3 | sed 's/^  FAIL  /  /' | tr -cd '[:print:]\n' | sed 's/\\/\\\\/g')"
	printf '%s\n%s\n%s' "$(menu_kv Check "\\Zb\\Z1FAILED\\Zn, ${res:-see the log}")" "${fails}" "$(menu_kv "Check log" "$(menu_path "${vlog}")")"
}

# Tell the user how a background run ended. On failure, offer the log.
menu_result() {
	local rc="$1" log="$2" step view why text mod imp cc dir dirs=""
	step="$(grep -a "^==> ${BOARD}: " "${log}" | tail -n 1 | awk '{print $3}')"
	# Sources the user changed in the workspace, which this run built.
	mod="$(grep -a '^Modified source: ' "${log}" | sed 's/^Modified source: //; s/: .*//' | sort -u | paste -sd, | sed 's/,/, /g')"
	[ -z "${mod}" ] || mod="$(menu_kv "Modified" "${mod} (built with your changes)")\n"
	# What the user has to do after this build, in bold red.
	imp="$(grep -a '^Important: ' "${log}" | awk '!seen[$0]++' | tr -cd '[:print:]\n' | sed 's/\\/\\\\/g; s/^Important: /\\\\Zb\\\\Z1Important:\\\\Zn /')"
	[ -z "${imp}" ] || mod+="\n${imp}\n\n"
	if [ "${MENU_STOPPED:-0}" = 1 ]; then
		text="Stopped by you.\n\n$(menu_kv Command "${MENU_LINE}")\n"
		[ -z "${step}" ] || text+="$(menu_kv "Stopped in" "${step}")\n"
		text+="$(menu_kv Time "${MENU_TIME}")\n$(menu_kv Log "$(menu_path "${log}")")"
		MENU_TITLE="${MENU_TITLE}: stopped" menu_msg "${text}"
		return 0
	fi
	if [ "${rc}" = 0 ]; then
		text="Finished.\n\n$(menu_kv Command "${MENU_LINE}")\n"
		case "${MENU_ARGS[1]}" in
			install)
				# Where the backup is, and what the board runs after the reboot.
				text+="$(grep -a -E '^Backup: |^  (ok|FAIL)  ' "${log}" | sed 's/ (.* backups use.*//' | tr -cd '[:print:]\n' | sed 's/\\/\\\\/g')\n\n"
				;;
			all | deploy)
				[ -z "$(menu_built)" ] || text+="$(menu_kv Built "$(menu_built)")\n$(menu_kv Output "$(menu_path "${DEPLOY_DIR}")")\n"
				# "Build the kernel" checks its result, as install does.
				[ "${MENU_ARGS[1]}" != all ] || text+="$(menu_check_build "${log}")\n"
				;;
			*)
				# One part, such as the IPL: where its files are.
				case "${MENU_ARGS[2]:-all}" in
					all | force)
						while IFS= read -r dir; do
							dirs+="${dirs:+$'\n'}$(menu_path "${dir}")"
						done < <(menu_output_dirs "${log}" "${MENU_ARGS[1]}")
						[ -z "${dirs}" ] || text+="$(menu_kv Output "${dirs}")\n"
						;;
				esac
				;;
		esac
		text+="${mod}$(menu_kv Time "${MENU_TIME}")\n$(menu_kv Log "$(menu_path "${log}")")"
		MENU_TITLE="${MENU_TITLE}: finished" menu_msg "${text}"
		return 0
	fi
	# Show the error in full. An error of this tool may go on in indented lines,
	# which are joined here. 'all' adds an error of its own after the one of the
	# target, so the last two show. Without an error line, show the end of the log.
	why="$(awk '/^Error:/ { prev = blk; blk = $0; on = 1; next }
		on && /^[ \t]+[^ \t]/ { sub(/^[ \t]+/, ""); blk = blk " " $0; next }
		{ on = 0 }
		END { if (prev != "") print prev "\n"; print blk }' "${log}" | tr -cd '[:print:]\n')"
	# The error of a compiler or of make says more than "build failed".
	cc="$(grep -a -E '^ERROR:|: error:|\*\*\* ' "${log}" | tail -n 2 | tr -cd '[:print:]\n')"
	if [ -z "${why}" ]; then why="${cc}"; elif [ -n "${cc}" ]; then why="${cc}"$'\n\n'"${why}"; fi
	[ -n "${why}" ] || why="$(tail -n 6 "${log}" | tr -cd '[:print:]\n')"
	why="${why//"${RDK_ROOT}/"/}"
	why="${why//\\/\\\\}"
	text="Failed.\n\n${why}\n\n$(menu_kv Command "${MENU_LINE}")\n"
	[ -z "${step}" ] || text+="$(menu_kv Step "${step}")\n"
	text+="${mod}$(menu_kv "Exit code" "${rc}")\n$(menu_kv Time "${MENU_TIME}")\n$(menu_kv Log "$(menu_path "${log}")")"
	if MENU_TITLE="${MENU_TITLE}: failed" menu_ask "${text}" --yes-label "View log" --no-label "Back"; then
		view="$(mktemp)"
		tail -n 500 "${log}" | tr -cd '[:print:]\n\t' > "${view}"
		menu_dialog --title " ${log##*/} (end of the log) " --exit-label "Back" --tailbox "${view}" \
			$(($(tput lines 2>/dev/null || echo 24) - 2)) $(($(tput cols 2>/dev/null || echo 80) - 2))
		rm -f "${view}"
	fi
}

# menu_go <term|bg> <title> <why> shows what will run and why, and runs it
# once the user confirms. MENU_NOASK=1 runs it without asking.
# MENU_AGAIN="<target>|<sub>" makes it the command of "Run again".
# term runs the command in the terminal, for commands that ask questions or
# draw their own screen. bg runs it behind a progress screen and logs the output
# under workspace/<board>/logs/.
menu_go() {
	local mode="$1" why="$3" rc log rule stages=()
	local MENU_TITLE="$2"
	[ "${MENU_NOASK:-0}" = 1 ] ||
		menu_ask "${why}\n\n$(menu_kv Command "${MENU_LINE}")" --yes-label "Run" --no-label "Back" || return 1
	if [ "${MENU_DRY_RUN:-0}" = 1 ]; then
		menu_msg "Dry run, not started.\n\n$(menu_kv Command "${MENU_LINE}")"
		return 0
	fi
	# "Run again" repeats this target and sub-command.
	[ -z "${MENU_AGAIN:-}" ] || menu_last_set "again.${BOARD}" "${MENU_AGAIN}"
	if [ "${mode}" = bg ]; then
		log="${WORKSPACE_DIR}/logs/$(date +%Y%m%d-%H%M%S)-${MENU_ARGS[1]}.log"
		mapfile -t stages < <(menu_stages "${MENU_ARGS[1]}")
		menu_run_bg "${log}" "${stages[@]}"
		rc=$?
		menu_result "${rc}" "${log}"
		return "${rc}"
	fi
	menu_clear
	rule="$(printf '%*s' "${MENU_W}" '' | tr ' ' '-')"
	echo "${MENU_TITLE}"
	menu_kv Command "${MENU_LINE}"
	echo "${rule}"
	# Ctrl-C stops the command and not the menu.
	trap : INT
	env "${MENU_ENV[@]}" "${RDK_ROOT}/build.sh" --no-menu "${MENU_ARGS[@]}"
	rc=$?
	trap 'exit 130' INT
	echo "${rule}"
	if [ "${rc}" = 0 ]; then
		echo "${MENU_TITLE}: finished."
	else
		echo "${MENU_TITLE}: failed (exit code ${rc}). The error is in the lines above."
	fi
	read -r -p "Press Enter to return to the menu. " _ || true
	return "${rc}"
}

# True when all host tools of <board> are there. Asks to install them if not.
menu_tools_ok() {
	"${RDK_ROOT}/build.sh" --no-menu doctor "$1" > /dev/null 2>&1 < /dev/null && return 0
	MENU_ENV=() MENU_ARGS=(doctor "$1") MENU_LINE="./build.sh doctor $1"
	menu_go term "Check this PC" "This PC is missing tools the build needs. The next screen lists the packages and asks before installing them." || true
	"${RDK_ROOT}/build.sh" --no-menu doctor "$1" > /dev/null 2>&1 < /dev/null && return 0
	menu_msg "Tools are still missing, so the build cannot start. Run \"Check this PC\" to see them."
	return 1
}

# The release in the deploy tree. Empty when nothing is built.
menu_built() {
	[ -f "${DEPLOY_DIR}/deploy-info.txt" ] || return 0
	awk '$1 == "release:" && $2 != "not" {print $2; exit}' "${DEPLOY_DIR}/deploy-info.txt"
}

menu_pick_board() {
	local items=() b
	for b in $(board_names); do items+=("${b}" "$(board_description "${b}")"); done
	MENU_TITLE="Board" menu_list "Which board are you building for?" ${1:+--default-item "$1"} --cancel-label "Back" -- "${items[@]}"
}

menu_pick_variant() {
	local items=(none "Standard kernel") v
	for v in "${VARIANTS[@]}"; do items+=("$(rec_field "${v}" 1)" "$(rec_field "${v}" 3)"); done
	MENU_TITLE="Kernel type" menu_list "Kernel type for the next build" --no-tags --default-item "${1:-none}" --cancel-label "Back" -- "${items[@]}"
}

# True when the board has <target>.
menu_has_target() { target_names | grep -qx "$1"; }

# menu_pick_reset asks what to discard and prints "<target> <sub>". It lists
# the sub-commands of MENU_RESET_SUBS of every target.
menu_pick_reset() {
	local items=() t s
	for t in $(target_names); do
		for s in $(target_subs "${t}"); do
			case " ${MENU_RESET_SUBS} " in *" ${s} "*) ;; *) continue ;; esac
			items+=("${t}:${s}" "$(printf '%-22s%s' "${t} ${s}" "${MENU_SUB_DESC[${s}]}")")
		done
	done
	[ "${#items[@]}" -gt 0 ] || { menu_msg "This board has nothing to reset."; return 1; }
	s="$(MENU_TITLE="Reset" menu_list "What do you want to reset? The next screen asks before anything is discarded." \
		--no-tags --cancel-label "Back" -- "${items[@]}")" || return 1
	echo "${s%%:*} ${s#*:}"
}

# Ask where the board is and try the login. Sets MENU_HOST and MENU_REMOTE,
# and MENU_ENV, MENU_ARGS and MENU_LINE for install.
menu_ask_install() {
	local board="$1" variant="$2" host pass out hint saved first=1 no=() form=()
	local MENU_TITLE="Put the build on a board"
	host="$(menu_last_get "host.${board}")"
	saved="$(menu_last_get "pass.${board}")"
	while :; do
		# A retry starts from what was typed, to correct it. The remembered
		# password is offered once, for the address it belongs to.
		pass=""
		[ "${first}" = 0 ] || [ "${host}" != "$(menu_last_get "host.${board}")" ] || pass="${saved}"
		first=0
		hint="Leave the password empty to log in with your ssh key."
		[ -z "${pass}" ] || hint="The remembered password is filled in."
		menu_fit "Where is the board? It must be on and reachable over ssh.\n\nAddress is <user>@<ip>, for example ubuntu@192.168.1.20. The password is also used for sudo. ${hint}" 7 2
		mapfile -t form < <(menu_dlg --cancel-label "Back" --insecure --mixedform "${MENU_T}" "${MENU_H}" "${MENU_W}" 2 \
			"Address:" 1 1 "${host}" 1 "${MENU_KW}" $((MENU_W - 10 - MENU_KW)) 200 0 \
			"Password:" 2 1 "${pass}" 2 "${MENU_KW}" $((MENU_W - 10 - MENU_KW)) 200 1)
		[ "${#form[@]}" -gt 0 ] || return 1
		host="${form[0]//[[:space:]]/}"
		pass="${form[1]:-}"
		[ -n "${host}" ] || return 1
		if ! [[ "${host}" =~ ^[A-Za-z_][A-Za-z0-9._-]*@[A-Za-z0-9][A-Za-z0-9.:-]*$ ]]; then
			menu_msg "\"${host}\" is not an address of a board.\n\nWrite the user name on the board, an @, then the IP address or host name of the board, for example ubuntu@192.168.1.20."
			continue
		fi
		# Try the login and sudo now, not after the questions and the packing.
		[ "${MENU_DRY_RUN:-0}" = 1 ] ||
			menu_dlg --infobox "Checking login and sudo on ${host}..." 3 "${MENU_W}"
		if [ "${MENU_DRY_RUN:-0}" = 1 ]; then
			MENU_REMOTE="not checked (dry run)"
			break
		elif out="$(SSHPASS="${pass}" "${RDK_ROOT}/build.sh" --no-menu "${board}" install "${host}" --check 2>&1 < /dev/null)"; then
			MENU_REMOTE="$(printf '%s\n' "${out}" | sed -n 's/^Board runs //p')"
			break
		fi
		out="$(printf '%s\n' "${out}" | sed -n 's/^Error: //p' | tail -n 1)"
		case "${out}" in
			*"Permission denied"*) hint="The board answers, but refuses the login. Check the user name (${host%%@*}) and the password." ;;
			*"sudo failed"*)       hint="The login works, but that user cannot become root on the board." ;;
			*"sshpass"*)           hint="Leave the menu and install it, or leave the password empty to log in with an ssh key." ;;
			*)                     hint="No answer from ${host#*@}. Check the IP address, the network cable and that the board has booted." ;;
		esac
		menu_ask "The board cannot be used yet. Nothing was copied.\n\n${out:-The check failed.}\n\n${hint}" \
			--yes-label "Try again" --no-label "Back" || return 1
	done
	MENU_HOST="${host}"
	if [ "${MENU_DRY_RUN:-0}" != 1 ]; then
		menu_last_set "host.${board}" "${host}"
		if [ -z "${pass}" ]; then
			menu_last_del "pass.${board}"
		elif [ "${pass}" != "${saved}" ]; then
			if menu_ask "Login and sudo on ${host} work.\n\nRemember this password for the next time?\n\nIt is then kept on this PC in $(menu_path "${MENU_LAST}"). The file is not encrypted and only you can read it. With \"No\" you type it every time." \
				--defaultno; then
				menu_last_set "pass.${board}" "${pass}"
			else
				menu_last_del "pass.${board}"
			fi
		fi
	fi
	MENU_EXTRA=()
	[ "$(menu_last_get "reboot.${board}")" != no ] || no=(--defaultno)
	if menu_ask "$(menu_kv "Board" "${host}")\n$(menu_kv "Board runs" "${MENU_REMOTE}")\n\nReboot the board after installing, so the new kernel runs?" "${no[@]}"; then
		MENU_EXTRA=(--reboot)
		menu_last_set "reboot.${board}" yes
	else
		menu_last_set "reboot.${board}" no
	fi
	if [ -n "${pass}" ]; then
		menu_command "${board}" install "${host}" "${variant}" "SSHPASS=${pass}" >/dev/null
	else
		menu_command "${board}" install "${host}" "${variant}" >/dev/null
	fi
	MENU_EXTRA=()
}

# Change the kernel options without leaving the menu. The preparation runs
# behind the progress screen, the editor takes the whole screen, and the menu
# comes back when it ends. Returns 20 when the user wants to build now.
menu_config() {
	local board="$1" variant="$2" log err rc before after env=()
	local MENU_TITLE="Change kernel options"
	# The options of Settings, such as one that adds a kernel patch.
	env=("${@:3}")
	menu_command "${board}" kernel menuconfig "${variant}" "${env[@]}" >/dev/null
	menu_ask "Open the kernel configuration editor. Later builds keep your changes. \"Reset > kernel defconfig\" goes back to the board default.\n\n$(menu_kv Command "${MENU_LINE}")" \
		--yes-label "Open" --no-label "Back" || return 1
	if [ "${MENU_DRY_RUN:-0}" = 1 ]; then
		menu_msg "Dry run, not started.\n\n$(menu_kv Command "${MENU_LINE}")"
		return 0
	fi
	log="${WORKSPACE_DIR}/logs/$(date +%Y%m%d-%H%M%S)-menuconfig.log"
	MENU_ENV+=(RDK_MENUCONFIG=prepare)
	menu_run_bg "${log}" menuconfig
	rc=$?
	if [ "${rc}" != 0 ] || [ "${MENU_STOPPED:-0}" = 1 ]; then
		menu_result "${rc}" "${log}"
		return 1
	fi
	before="$(sha256sum "${KERNEL_DIR}/.config" 2>/dev/null)"
	err="$(mktemp)"
	menu_command "${board}" kernel menuconfig "${variant}" "${env[@]}" >/dev/null
	# The editor reads every Kconfig file before it draws.
	menu_dialog --title " ${MENU_TITLE} " --infobox "\n  Opening the editor..." 5 "${MENU_W}"
	# Ctrl-C stops the editor and not the menu.
	trap : INT
	env "${MENU_ENV[@]}" RDK_MENUCONFIG=edit "${RDK_ROOT}/build.sh" --no-menu "${MENU_ARGS[@]}" > /dev/tty 2> "${err}"
	rc=$?
	trap 'exit 130' INT
	[ -z "${MENU_STTY:-}" ] || stty "${MENU_STTY}" 2>/dev/null
	if [ "${rc}" != 0 ]; then
		after="$(tail -n 6 "${err}" | tr -cd '[:print:]\n')"
		rm -f "${err}"
		menu_msg "The editor failed.\n\n${after//\\/\\\\}"
		return 1
	fi
	rm -f "${err}"
	after="$(sha256sum "${KERNEL_DIR}/.config" 2>/dev/null)"
	if [ "${before}" = "${after}" ]; then
		menu_msg "No kernel option changed."
		return 0
	fi
	menu_ask "The kernel options changed, and later builds keep them.\n\nBuild the kernel now with the new options?" \
		--yes-label "Build" --no-label "Later" || return 0
	return 20
}

# The settings of the board menu, which are the board, the kernel type and the
# board options. Changes the caller's variant and opt. Returns 10 to switch board.
menu_settings() {
	local items pick o name v choices=() descs=() many i
	many="$(board_names | wc -l)"
	while :; do
		items=()
		[ "${many}" -le 1 ] || items+=(board "$(menu_kv Board "${DESCRIPTION}")")
		[ "${#VARIANTS[@]}" = 0 ] || items+=(variant "$(menu_kv "Kernel type" "${variant:-standard}")")
		for o in "${OPTIONS[@]}"; do
			name="$(rec_field "${o}" 1)"
			items+=("opt:${name}" "$(menu_kv "${name}" "${opt[${name}]}")")
		done
		[ "${#items[@]}" -gt 0 ] || { menu_msg "This board has no settings."; return 0; }
		pick="$(MENU_TITLE="Settings" menu_list "They apply to the next build and are remembered." \
			--no-tags --ok-label "Change" --cancel-label "Back" -- "${items[@]}")" || return 0
		case "${pick}" in
			board)
				return 10
				;;
			variant)
				v="$(menu_pick_variant "${variant}")" || continue
				[ "${v}" != none ] || v=""
				variant="${v}"
				menu_last_set "variant.${BOARD}" "${variant}"
				;;
			opt:*)
				name="${pick#opt:}"
				for o in "${OPTIONS[@]}"; do
					[ "$(rec_field "${o}" 1)" = "${name}" ] || continue
					items=()
					IFS=',' read -r -a choices <<< "$(rec_field "${o}" 4)"
					IFS=',' read -r -a descs <<< "$(rec_field "${o}" 5)"
					for i in "${!choices[@]}"; do items+=("${choices[i]}" "${descs[i]:-}"); done
					v="$(MENU_TITLE="Settings: ${name}" menu_list "$(rec_field "${o}" 2)" --default-item "${opt[${name}]}" \
						--cancel-label "Back" -- "${items[@]}")" || continue
					opt["${name}"]="${v}"
					menu_last_set "opt.${BOARD}.${name}" "${v}"
				done
				;;
		esac
	done
}

# The menu of one board. Returns 10 to switch board.
menu_board() {
	local board="$1" variant task key=1 items o name v part built text kind out rest
	local -A tasks=([1]=build [2]=install [3]=ipl [4]=config [5]=reset [6]=clean [S]=settings [T]=doctor [R]=again)
	local again a_target a_sub a_how=""
	local -A opt=()
	local env=() exported

	trap 'exit 130' INT
	# board.conf sets the default of every option, so only a variable that was
	# exported before it loaded is the user's.
	exported="$(compgen -e)"
	board_load "${board}"
	variant="$(menu_last_get "variant.${board}")"
	variant_names | grep -qx "${variant:-none}" || variant=""
	for o in "${OPTIONS[@]}"; do
		name="$(rec_field "${o}" 1)"
		# Take the value from the environment, else the remembered choice if the
		# board still has it.
		v="$(menu_last_get "opt.${board}.${name}")"
		case ",$(rec_field "${o}" 4)," in *",${v:-?},"*) ;; *) v="" ;; esac
		if grep -qx "${name}" <<<"${exported}" && [ -n "${!name}" ]; then
			opt["${name}"]="${!name}"
		else
			opt["${name}"]="${v:-$(rec_field "${o}" 3)}"
		fi
	done

	while :; do
		env=()
		for o in "${OPTIONS[@]}"; do
			name="$(rec_field "${o}" 1)"
			[ "${opt[${name}]}" = "$(rec_field "${o}" 3)" ] || env+=("${name}=${opt[${name}]}")
		done
		kind="standard"
		[ -z "${variant}" ] || kind="${variant}"
		built="$(menu_built)"
		out="$(menu_path "${DEPLOY_DIR}")"
		text="$(menu_kv Board "${DESCRIPTION} (${board})")\n"
		[ "${#VARIANTS[@]}" = 0 ] || text+="$(menu_kv "Kernel type" "${kind}")\n"
		for o in "${OPTIONS[@]}"; do
			name="$(rec_field "${o}" 1)"
			text+="$(menu_kv "${name}" "${opt[${name}]}")\n"
		done
		text+="$(menu_kv Built "${built:-nothing yet}")\n$(menu_kv Output "${out}")"

		items=()
		again="$(menu_last_get "again.${board}")"
		# Only what this menu runs is run again. An older menu could remember
		# any target and sub-command.
		IFS='|' read -r a_target a_sub <<< "${again}"
		case "${a_target}:${a_sub}" in
			all: | install: | ipl: | ipl:all | ipl:force) ;;
			*:defconfig | *:reset-src | *:force) ;;
			*) again="" ;;
		esac
		if [ -n "${again}" ]; then
			case "${a_target}:${a_sub}" in
				install:*) a_how="asks for the board" ;;
				*:reset-src | *:clean | *:force | *:defconfig | clean:*) a_how="asks first" ;;
				*) a_how="starts at once" ;;
			esac
			case "${a_target}:${a_sub}" in
				all:*)     v="build the kernel" ;;
				install:*) v="put on a board" ;;
				ipl:force) v="build the IPL from clean sources" ;;
				ipl:*)     v="build the IPL" ;;
				*)         v="reset ${a_target} ${a_sub}" ;;
			esac
			items+=(R "$(printf '%-30s%s' "Run again" "${v}, ${a_how}")")
		fi
		items+=(
			1   "Build the kernel              Image, DTBs, modules, to install"
			2   "Put the build on a board      over the network"
		)
		! menu_has_target ipl || items+=(3 "Build the IPL                 boot loader, flashed separately")
		items+=(
			4   "Change kernel options         menuconfig"
			5   "Reset ...                     discard config or source changes"
			6   "Delete the build output       sources are kept"
			"-" "$(printf '%*s' $((MENU_W - 10)) '' | tr ' ' '-')"
			S   "Settings                      board, kernel type, options"
			T   "Check this PC                 install missing tools"
		)

		# The tags number the entries. The map below turns a tag into a task.
		key="$(MENU_TITLE="rdk-utils: ${board}" menu_list "${text}" --default-item "${key}" --ok-label "Select" \
			--cancel-label "Exit" -- "${items[@]}")" || return 0
		task="${tasks[${key}]:-}"
		MENU_AGAIN="" MENU_NOASK=0
		if [ "${task}" = again ]; then
			# A run that discards something asks again.
			[ "${a_how}" != "starts at once" ] || MENU_NOASK=1
			case "${a_target}:${a_sub}" in
				all:*)         task=build ;;
				install:*)     task=install ;;
				ipl: | ipl:all) task=ipl ;;
				*)             task=part ;;
			esac
		else
			a_target=""
		fi

		case "${task}" in
			build)
				menu_tools_ok "${board}" || continue
				menu_command "${board}" all "" "${variant}" "${env[@]}" >/dev/null
				rest="$(targets_outside_all | paste -sd' ' | sed 's/ /, /g')"
				# What each step builds, from the board's targets.
				part=""
				for o in "${ALL_TARGETS[@]}"; do v="$(target_desc "${o}")"; part+="$(menu_kv "${o}" "${v//<board>/${board}}")\n"; done
				MENU_AGAIN="all|" menu_go bg "Build the kernel" "Build the ${kind} kernel of the ${DESCRIPTION}, in these steps:\n\n${part}\n${out} then holds the kernel, the device trees and the modules, which \"Put the build on a board\" copies. After a change, only what changed is built again.${rest:+\n\n$(menu_kv "Not built" "${rest}, not needed to boot a new kernel. \"Build the IPL\" builds the boot loader.")}\n\nThe first run downloads several GB of sources. The output goes to a log, and this screen shows the progress." && key=2
				;;
			install)
				if [ -z "${built}" ]; then
					menu_msg "Nothing is built yet. Choose \"Build the kernel\" first."
					key=1
					continue
				fi
				menu_ask_install "${board}" "" || continue
				MENU_AGAIN="install|" menu_go bg "Put the build on a board" "Copy ${built} to ${MENU_HOST}, which now runs ${MENU_REMOTE}. The build is checked first, and the files it replaces are saved on this PC, in $(menu_path "${WORKSPACE_DIR}/backup"). './build.sh ${board} install <user>@<ip> --restore --reboot' puts them back."
				;;
			doctor)
				MENU_ENV=() MENU_ARGS=(doctor "${board}") MENU_LINE="./build.sh doctor ${board}"
				menu_go term "Check this PC" "List the tools this PC needs to build for the ${DESCRIPTION}. If some are missing, you see the package list and the menu asks before it installs them."
				;;
			ipl)
				menu_tools_ok "${board}" || continue
				menu_command "${board}" ipl "" "${variant}" "${env[@]}" >/dev/null
				MENU_AGAIN="ipl|" menu_go bg "Build the IPL" "$(target_desc ipl).\n\nThe IPL is the boot loader in the flash of the board. A new kernel does not need it. This only builds it: \"Put the build on a board\" does not copy it, and a wrong IPL can leave the board unable to boot. docs/boards/${board}.md says how to write it."
				;;
			reset | part)
				# part: "Run again" of a reset.
				if [ "${task}" = part ]; then
					part="${a_target} ${a_sub}"
				else
					part="$(menu_pick_reset)" || continue
				fi
				# shellcheck disable=SC2086
				set -- ${part}
				# "ipl force" builds after the reset.
				[ "$2" != force ] || menu_tools_ok "${board}" || continue
				menu_command "${board}" "$1" "$2" "${variant}" "${env[@]}" >/dev/null
				rest=""
				[ "$2" != defconfig ] || rest="\n\nThe next \"Build the kernel\" builds with the board default."
				MENU_AGAIN="$1|$2" menu_go bg "Reset: $1 $2" "${MENU_SUB_DESC[$2]:-} ($1). Your changes are lost.${rest}"
				key=R
				;;
			config)
				menu_config "${board}" "${variant}" "${env[@]}"
				if [ $? = 20 ] && menu_tools_ok "${board}"; then
					menu_command "${board}" all "" "${variant}" "${env[@]}" >/dev/null
					MENU_NOASK=1 MENU_AGAIN="all|" menu_go bg "Build the kernel" "" && key=2
				fi
				;;
			clean)
				menu_command "${board}" clean "" "" >/dev/null
				menu_go bg "Delete the build output" "Delete the build output of the ${DESCRIPTION}. The downloaded sources and your kernel configuration are kept."
				;;
			settings)
				menu_settings || return 10
				;;
		esac
	done
}

# The menu needs dialog, which Ubuntu does not install by default, so offer
# to install it.
menu_need_dialog() {
	command -v dialog >/dev/null 2>&1 && return 0
	echo "The menu needs the package 'dialog', which is not installed."
	DOCTOR_PKGS=(dialog)
	doctor_install && command -v dialog >/dev/null 2>&1 && return 0
	die "no menu without dialog (sudo apt install dialog); './build.sh help' lists the commands"
}

menu_run() {
	local board next rc

	menu_need_dialog
	# On Ctrl-C the board menu, a subshell, decides what to do. This shell cleans
	# up after it.
	MENU_STTY="$(stty -g 2>/dev/null)"
	export DIALOGRC="${DIALOGRC:-${RDK_ROOT}/lib/dialogrc}"
	trap ':' INT
	menu_screen
	trap 'menu_clear; [ -z "${MENU_TI}" ] || rm -rf "${MENU_TI}"' EXIT
	board="$(menu_last_get board)"
	if ! board_exists "${board}"; then
		if [ "$(board_names | wc -l)" = 1 ]; then
			board="$(board_names)"
		else
			board="$(menu_pick_board "")" || exit 0
		fi
	fi
	while :; do
		menu_last_set board "${board}"
		# Use one subshell per board, because board_load exports that board's paths.
		(menu_board "${board}")
		rc=$?
		[ "${rc}" = 10 ] || exit "${rc}"
		next="$(menu_pick_board "${board}")" && board="${next}"
	done
}
