# shellcheck shell=bash
# Interactive menu (whiptail), organised by task for someone new to the repo.
# No build logic: every entry assembles a build.sh command, shows it, runs it
# and comes back. Remembered between runs in workspace/.last: board, kernel
# type per board, last board address. MENU_DRY_RUN=1 prints instead of running.

MENU_LAST="${RDK_ROOT}/workspace/.last"
# Arguments appended after --variant (install: --reboot).
MENU_EXTRA=()

# menu_command <board> <target> <sub> <variant> [VAR=value...]
# Set MENU_ENV, MENU_ARGS and MENU_LINE, the equivalent command line, and print
# it. Empty <sub> or <variant> are left out; SSHPASS is not shown.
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
	local k v
	[ -f "${MENU_LAST}" ] || return 0
	while IFS='=' read -r k v; do
		[ "${k}" = "$1" ] && { echo "${v}"; return 0; }
	done < "${MENU_LAST}"
}

menu_last_set() {
	local tmp="${MENU_LAST}.tmp"
	mkdir -p "$(dirname "${MENU_LAST}")" || return 0
	{ [ ! -f "${MENU_LAST}" ] || grep -v "^$1=" "${MENU_LAST}"; echo "$1=$2"; } > "${tmp}" &&
		mv "${tmp}" "${MENU_LAST}"
}

# whiptail with its answer on stdout.
menu_wt() { whiptail --title "rdk-utils" --backtitle "${MENU_BACKTITLE:-rdk-utils}" "$@" 3>&1 1>&2 2>&3; }

# What a sub-command does, for the "one part" list.
declare -gA MENU_SUB_DESC=(
	[all]="Build it"
	[build]="Build without installing"
	[clean]="Delete its build output"
	[distclean]="Delete its build output and the kernel configuration"
	[fetch]="Download the source again (local changes are lost)"
	[reset-src]="Discard local changes in the source"
	[defconfig]="Reset the kernel configuration to the board default"
	[menuconfig]="Edit the kernel configuration"
	[image]="Kernel image only"
	[dtbs]="Device trees only"
	[modules]="Kernel image, device trees and in-tree modules"
	[install]="Build and stage the in-tree modules"
	[keep]="Rebuild the sources as they are, with local changes"
	[force]="Discard local changes in the sources, then build"
	[busybox]="Build busybox only"
)

# Show what will run and why; run it once confirmed, then wait for Enter.
menu_go() {
	local why="$1" rc
	menu_wt --yes-button "Run" --no-button "Back" \
		--yesno "${why}\n\nThis runs:\n  ${MENU_LINE}" 18 78 || return 0
	clear 2>/dev/null || true
	echo "Running: ${MENU_LINE}"
	echo
	if [ "${MENU_DRY_RUN:-0}" = 1 ]; then
		return 0
	fi
	env "${MENU_ENV[@]}" "${RDK_ROOT}/build.sh" --no-menu "${MENU_ARGS[@]}"
	rc=$?
	echo
	if [ "${rc}" = 0 ]; then
		echo "Finished."
	else
		echo "Failed (exit code ${rc}). The error is in the lines above."
	fi
	read -r -p "Press Enter to return to the menu. " _ || true
}

# Release in the deploy tree, empty when nothing is built.
menu_built() {
	[ -f "${DEPLOY_DIR}/deploy-info.txt" ] || return 0
	awk '$1 == "release:" {print $2; exit}' "${DEPLOY_DIR}/deploy-info.txt"
}

# Kernel type of the deploy tree: check and install act on what is built, not
# on the setting for the next build.
menu_built_variant() {
	[ -f "${DEPLOY_DIR}/deploy-info.txt" ] || return 0
	awk '$1 == "variant:" && $2 != "none" {print $2; exit}' "${DEPLOY_DIR}/deploy-info.txt"
}

menu_pick_board() {
	local items=() b
	for b in $(board_names); do items+=("${b}" "$(board_description "${b}")"); done
	menu_wt ${1:+--default-item "$1"} --cancel-button "Back" \
		--menu "Which board are you building for?" 16 78 8 "${items[@]}"
}

menu_pick_variant() {
	local items=(none "Standard kernel") v
	for v in "${VARIANTS[@]}"; do items+=("$(rec_field "${v}" 1)" "$(rec_field "${v}" 3)"); done
	menu_wt --notags --default-item "${1:-none}" --cancel-button "Back" \
		--menu "Kernel type for the next build" 14 78 5 "${items[@]}"
}

# menu_pick_part: target and sub-command of one part; "<target> <sub>" on stdout.
menu_pick_part() {
	local items=() t s target subs
	for t in $(target_names); do
		case "${t}" in all | clean | verify) continue ;; esac
		items+=("${t}" "$(target_desc "${t}")")
	done
	target="$(menu_wt --cancel-button "Back" --menu "Which part?" 20 78 11 "${items[@]}")" || return 1
	subs="$(target_subs "${target}")"
	# shellcheck disable=SC2086
	set -- ${subs}
	if [ $# -le 1 ]; then
		echo "${target} ${1:-}"
		return 0
	fi
	items=()
	for s in "$@"; do items+=("${s}" "${MENU_SUB_DESC[${s}]:-}"); done
	s="$(menu_wt --cancel-button "Back" --menu "${target}: what to do?" 20 78 11 "${items[@]}")" || return 1
	echo "${target} ${s}"
}

# Ask where the board is; set MENU_ENV/MENU_ARGS/MENU_LINE for install.
menu_ask_install() {
	local board="$1" variant="$2" host pass
	host="$(menu_wt --cancel-button "Back" --inputbox \
		"Address of the board, as <user>@<ip>.\nThe board must be on and reachable over ssh." \
		11 70 "$(menu_last_get host)")" || return 1
	[ -n "${host}" ] || return 1
	menu_last_set host "${host}"
	pass="$(menu_wt --cancel-button "Back" --passwordbox \
		"Password of ${host} (also used for sudo).\nLeave empty to use your ssh key. It is not saved." \
		11 70)" || return 1
	MENU_EXTRA=()
	if menu_wt --yesno "Reboot the board after installing, so the new kernel runs?" 8 70; then
		MENU_EXTRA=(--reboot)
	fi
	if [ -n "${pass}" ]; then
		menu_command "${board}" install "${host}" "${variant}" "SSHPASS=${pass}" >/dev/null
	else
		menu_command "${board}" install "${host}" "${variant}" >/dev/null
	fi
	MENU_EXTRA=()
}

# Menu of one board. Returns 10 to switch board.
menu_board() {
	local board="$1" variant task="build" items o name v part built text many kind
	local -A opt=()
	local env=() choices=()

	board_load "${board}"
	many="$(board_names | wc -l)"
	variant="$(menu_last_get "variant.${board}")"
	variant_names | grep -qx "${variant:-none}" || variant=""
	for o in "${OPTIONS[@]}"; do
		name="$(rec_field "${o}" 1)"
		opt["${name}"]="${!name:-$(rec_field "${o}" 3)}"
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
		text="Board:  ${DESCRIPTION} (${board})\nBuilt:  ${built:-nothing yet}\nOutput: ${DEPLOY_DIR}"

		items=(
			build   "1. Build everything              (start here)"
			install "2. Put the build on a board      (over the network)"
			doctor  "   Check this PC, install missing tools"
			verify  "   Check the build"
			part    "   Rebuild one part only..."
			config  "   Change kernel options (menuconfig)"
			clean   "   Delete the build output"
		)
		[ "${#VARIANTS[@]}" = 0 ] || items+=(variant "   Setting: kernel type = ${kind}")
		for o in "${OPTIONS[@]}"; do
			name="$(rec_field "${o}" 1)"
			items+=("opt:${name}" "   Setting: ${name} = ${opt[${name}]}")
		done
		[ "${many}" -le 1 ] || items+=(switch "   Switch to another board")

		task="$(menu_wt --notags --default-item "${task}" --ok-button "Select" --cancel-button "Exit" \
			--menu "${text}" 24 78 13 "${items[@]}")" || return 0

		case "${task}" in
			build)
				menu_command "${board}" all "" "${variant}" "${env[@]}" >/dev/null
				menu_go "Build the ${kind} kernel, the extra modules and the boot files for the ${DESCRIPTION}, and collect them in:\n  ${DEPLOY_DIR}\n\nThe first run downloads the sources (several GB). Missing tools are listed first, and you are asked before anything is installed on this PC."
				task=install
				;;
			install)
				if [ -z "${built}" ]; then
					menu_wt --msgbox "Nothing is built yet. Choose \"Build everything\" first." 8 60
					task=build
					continue
				fi
				menu_ask_install "${board}" "$(menu_built_variant)" || continue
				menu_go "Copy ${built} to the board. The build is checked first; the files it replaces are saved on the board in ~/rdk-utils-backup/ with a restore.sh."
				;;
			doctor)
				MENU_ENV=() MENU_ARGS=(doctor "${board}") MENU_LINE="./build.sh doctor ${board}"
				menu_go "List the tools this PC needs to build for the ${DESCRIPTION}. If some are missing you see the package list and are asked before they are installed."
				;;
			verify)
				menu_command "${board}" verify "" "$(menu_built_variant)" >/dev/null
				menu_go "Check that the build in ${DEPLOY_DIR} is complete and consistent, without a board."
				;;
			part)
				part="$(menu_pick_part)" || continue
				# shellcheck disable=SC2086
				set -- ${part}
				menu_command "${board}" "$1" "${2:-}" "${variant}" "${env[@]}" >/dev/null
				menu_go "$(target_desc "$1")${2:+\n${2}: ${MENU_SUB_DESC[$2]:-}}"
				;;
			config)
				menu_command "${board}" kernel menuconfig "${variant}" >/dev/null
				menu_go "Open the kernel configuration editor. Later builds keep your changes; \"Rebuild one part > kernel > defconfig\" goes back to the board default."
				;;
			clean)
				menu_command "${board}" clean "" "" >/dev/null
				menu_go "Delete the build output of the ${DESCRIPTION}. The downloaded sources and your kernel configuration are kept."
				;;
			variant)
				v="$(menu_pick_variant "${variant}")" || continue
				[ "${v}" != none ] || v=""
				variant="${v}"
				menu_last_set "variant.${board}" "${variant}"
				;;
			opt:*)
				name="${task#opt:}"
				for o in "${OPTIONS[@]}"; do
					[ "$(rec_field "${o}" 1)" = "${name}" ] || continue
					items=()
					IFS=',' read -r -a choices <<< "$(rec_field "${o}" 4)"
					for v in "${choices[@]}"; do items+=("${v}" ""); done
					v="$(menu_wt --default-item "${opt[${name}]}" --cancel-button "Back" \
						--menu "${name}: $(rec_field "${o}" 2)" 14 78 5 "${items[@]}")" && opt["${name}"]="${v}"
				done
				;;
			switch)
				return 10
				;;
		esac
	done
}

menu_run() {
	local board next rc

	command -v whiptail >/dev/null || die "the menu needs whiptail (apt install whiptail); or run './build.sh help'"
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
		# A subshell per board: board_load exports that board's paths.
		(menu_board "${board}")
		rc=$?
		[ "${rc}" = 10 ] || { clear 2>/dev/null || true; exit "${rc}"; }
		next="$(menu_pick_board "${board}")" && board="${next}"
	done
}
