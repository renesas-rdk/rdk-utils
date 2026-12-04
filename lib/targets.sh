# shellcheck shell=bash
# Runs targets. A target is a file boards/<board>/targets/<name>.sh that
# defines target_<name>, or one of the built-in targets below. The file wins.

# run_target <target> [sub] [args...]
run_target() {
	local t="$1" sub="${2:-all}" file fn
	shift; shift || true

	board_has_target "${t}" || die "board ${BOARD} has no target '${t}'. Targets: $(target_names | tr "\n" " ")install"
	# The editor of the menu draws on this screen next.
	[ "${RDK_MENUCONFIG:-}" = edit ] ||
		log "${BOARD}: ${t} ${sub}${KERNEL_VARIANT:+ (variant ${KERNEL_VARIANT})}"
	file="${BOARD_DIR}/targets/${t}.sh"
	if [ -f "${file}" ]; then
		fn="target_${t//-/_}"
		(
			# shellcheck disable=SC1090
			source "${file}" || exit 1
			declare -F "${fn}" >/dev/null || die "${file} does not define ${fn}"
			"${fn}" "${sub}" "$@"
		)
		return
	fi
	case "${t}" in
		kernel)  ( target_kernel "${sub}" "$@" ) ;;
		modules) ( target_modules "${sub}" "$@" ) ;;
		deploy)  ( target_deploy_or_clean "${sub}" ) ;;
		boot)    target_boot "${sub}" ;;
		all)     target_all "${sub}" ;;
		clean)   target_clean "${sub}" ;;
		verify)  ( target_verify "${sub}" ) ;;
		install) ( target_install "${sub}" "$@" ) ;;
		*)       die "target '${t}' is listed in board.conf but ${file} does not exist" ;;
	esac
}

target_deploy_or_clean() {
	if [ "$1" = clean ]; then
		if [ -f "${DEPLOY_DIR}/${DEPLOY_MARKER}" ]; then
			echo "Removing ${DEPLOY_DIR}"
			rm -rf "${DEPLOY_DIR}"
		fi
		return 0
	fi
	target_deploy "$1"
}

# boot runs every target of BOOT_TARGETS, in order.
target_boot() {
	local sub="${1:-all}" t
	if [ "${#BOOT_TARGETS[@]}" = 0 ]; then
		echo "Board ${BOARD} has no boot chain targets"
		return 0
	fi
	for t in "${BOOT_TARGETS[@]}"; do
		run_target "${t}" "${sub}" || return 1
	done
}

# all runs every target of ALL_TARGETS, in order, and stops at the first failure.
target_all() {
	local t
	[ -z "${1:-}" ] || [ "$1" = all ] || die "all takes no sub-command"
	# A missing host tool fails here, not hours later at the last target.
	doctor_ensure --brief "${BOARD}" ||
		die "${BOARD}: host tools missing for 'all' (see ./build.sh doctor ${BOARD}); build single targets meanwhile"
	# Each target that builds sources the user changed adds a line here.
	mkdir -p "${WORKSPACE_DIR}" || exit 1
	export RDK_NOTES="${WORKSPACE_DIR}/.modified" RDK_IMPORTANT="${WORKSPACE_DIR}/.important"
	: > "${RDK_NOTES}"
	: > "${RDK_IMPORTANT}"
	for t in "${ALL_TARGETS[@]}"; do
		run_target "${t}" all || die "${BOARD}: '${t}' failed; the targets after it did not run"
	done
	log "${BOARD}: all done. Deploy tree: ${DEPLOY_DIR}"
	[ "${#BOOT_TARGETS[@]}" = 0 ] ||
		echo "Not built by 'all', because the board boots without them: ${BOOT_TARGETS[*]} (./build.sh ${BOARD} boot)"
	if [ -s "${RDK_NOTES}" ]; then
		echo
		echo "This build used sources you changed in the workspace:"
		sort -u "${RDK_NOTES}" | sed 's/^/  /'
	fi
	if [ -s "${RDK_IMPORTANT}" ]; then
		echo
		echo "Important:"
		awk '!seen[$0]++' "${RDK_IMPORTANT}" | sed 's/^/  /'
	fi
}

# clean runs 'clean' on every target of ALL_TARGETS, last first. It keeps the
# kernel's .config and the downloaded sources.
target_clean() {
	local i rc=0 t
	[ "${1:-all}" = all ] || die "clean takes no sub-command. It cleans every target. For one target: ./build.sh ${BOARD} <target> clean"
	for ((i = ${#ALL_TARGETS[@]} - 1; i >= 0; i--)); do
		run_target "${ALL_TARGETS[i]}" clean || rc=1
	done
	# The boot chain targets that 'all' leaves out.
	for t in "${BOOT_TARGETS[@]}"; do
		case " ${ALL_TARGETS[*]} " in *" ${t} "*) ;; *) run_target "${t}" clean || rc=1 ;; esac
	done
	return "${rc}"
}
