# shellcheck shell=bash
# The IPL for the boards in IPL_BOARDS, which is BL2 and a FIP with BL31 and
# U-Boot. ipl/build_ipl.sh builds it. board.conf pins TF-A and U-Boot, and
# their patches are in patches/. IPL_MODE chooses the options, see
# rz_ipl_features in board.sh.
#
# The sources are in workspace/rzv2h-rdk/ipl-work. The IPL stays in
# workspace/rzv2h-rdk/ipl-out. You write it to the boot media, so it is not
# part of the deploy tree.

IPL_WORK_DIR="${WORKSPACE_DIR}/ipl-work"

# all checks out, patches and builds. A source tree with local changes is
# built as it is, and the run says so. force discards local changes first.
# clean removes the output and keeps the sources.
target_ipl() {
	local opts=() features

	[ $# -le 1 ] || die "ipl takes no further arguments; choose the boards with IPL_BOARDS, as in IPL_BOARDS=\"ver1 ver101\" ./build.sh ${BOARD} ipl"

	case "${1:-all}" in
		all)   ;;
		force) opts+=(-F) ;;
		clean)
			echo "Removing IPL output ${IPL_OUT_DIR} (sources in ${IPL_WORK_DIR} are kept)"
			rm -rf "${IPL_OUT_DIR}"
			return 0
			;;
		*) die "ipl: unknown sub-command '$1' (one of: all force clean)" ;;
	esac
	features="$(rz_ipl_features)" || exit 1
	echo "IPL mode: ${IPL_MODE} (${features})"
	# shellcheck disable=SC2086
	WORK_DIR="${IPL_WORK_DIR}" OUT_DIR="${IPL_OUT_DIR}" \
		TFA_URL="${TFA_URL}" TFA_REV="${TFA_REV}" UBOOT_URL="${UBOOT_URL}" UBOOT_REV="${UBOOT_REV}" \
		"${BOARD_DIR}/ipl/build_ipl.sh" -f "${features}" "${opts[@]}" ${IPL_BOARDS} || return 1
	local b
	for b in ${IPL_BOARDS}; do echo "Output directory: ${IPL_OUT_DIR}/rzv2h-rdk-${b}"; done
	rz_ipl_important
}
