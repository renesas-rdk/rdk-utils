# shellcheck shell=bash
# Interactive menu (whiptail). No build logic: it assembles a build.sh command
# from board.conf, prints it and runs it. Last board/variant: workspace/.last.

MENU_LAST="${RDK_ROOT}/workspace/.last"

# menu_command <board> <target> <sub> <variant> [VAR=value...]
# Set MENU_ENV (VAR=value words), MENU_ARGS (build.sh arguments) and MENU_LINE,
# the equivalent command line, and print MENU_LINE. Empty <sub> or <variant> are left out.
menu_command() {
	local board="$1" target="$2" sub="$3" variant="$4" a line=""
	shift 4
	MENU_ENV=("$@")
	MENU_ARGS=("${board}" "${target}")
	[ -z "${sub}" ] || MENU_ARGS+=("${sub}")
	[ -z "${variant}" ] || MENU_ARGS+=(--variant "${variant}")
	for a in "${MENU_ENV[@]}"; do
		line+="${a%%=*}=$(printf '%q' "${a#*=}") "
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

menu_last_save() {
	mkdir -p "$(dirname "${MENU_LAST}")" &&
		printf 'board=%s\nvariant=%s\n' "$1" "$2" > "${MENU_LAST}"
}

# whiptail with its answer on stdout.
menu_wt() { whiptail --title "rdk-utils" "$@" 3>&1 1>&2 2>&3; }

menu_run() {
	local items=() b t s v o name choices cur last_board last_variant board target sub="" variant="" env=() subs
	local IFS_save="${IFS}"

	command -v whiptail >/dev/null || die "the menu needs whiptail (apt install whiptail); or run './build.sh help'"
	last_board="$(menu_last_get board)"
	last_variant="$(menu_last_get variant)"

	for b in $(board_names); do items+=("${b}" "$(board_description "${b}")"); done
	board="$(menu_wt ${last_board:+--default-item "${last_board}"} \
		--menu "Board" 20 78 10 "${items[@]}")" || exit 1

	board_load "${board}"
	items=()
	for t in $(target_names); do items+=("${t}" "$(target_desc "${t}")"); done
	target="$(menu_wt --default-item all --menu "Target for ${board}" 20 78 12 "${items[@]}")" || exit 1

	subs="$(target_subs "${target}")"
	# shellcheck disable=SC2086
	set -- ${subs}
	if [ $# -gt 1 ]; then
		items=()
		for s in "$@"; do items+=("${s}" ""); done
		sub="$(menu_wt --menu "${target}: sub-command" 20 60 12 "${items[@]}")" || exit 1
	fi

	if [ "${#VARIANTS[@]}" -gt 0 ] && [ "${target}" != clean ]; then
		items=(none "standard kernel")
		for v in "${VARIANTS[@]}"; do items+=("$(rec_field "${v}" 1)" "$(rec_field "${v}" 3)"); done
		[ "${last_board}" = "${board}" ] || last_variant=""
		variant="$(menu_wt --default-item "${last_variant:-none}" \
			--menu "Kernel variant" 16 78 6 "${items[@]}")" || exit 1
		[ "${variant}" != none ] || variant=""
	fi

	for o in "${OPTIONS[@]}"; do
		name="$(rec_field "${o}" 1)"
		cur="${!name:-$(rec_field "${o}" 3)}"
		items=()
		IFS=','
		for choices in $(rec_field "${o}" 4); do items+=("${choices}" ""); done
		IFS="${IFS_save}"
		v="$(menu_wt --default-item "${cur}" --menu "${name}: $(rec_field "${o}" 2)" 16 78 6 "${items[@]}")" || exit 1
		[ "${v}" = "$(rec_field "${o}" 3)" ] || env+=("${name}=${v}")
	done

	menu_last_save "${board}" "${variant}"
	clear 2>/dev/null || true
	menu_command "${board}" "${target}" "${sub}" "${variant}" "${env[@]}" >/dev/null
	echo "Running: ${MENU_LINE}"
	echo
	exec env "${MENU_ENV[@]}" "${RDK_ROOT}/build.sh" --no-menu "${MENU_ARGS[@]}"
}
