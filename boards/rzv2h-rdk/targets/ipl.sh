# shellcheck shell=bash
# The IPL for the boards in IPL_BOARDS, which is BL2 and a FIP with BL31 and
# U-Boot. ipl/build_ipl.sh builds it. board.conf pins TF-A and U-Boot, and
# their patches are in patches/.
#   IPL_WORK_DIR       sources, by default workspace/rzv2h-rdk/ipl-work
#   IPL_OUT_DIR        output, by default workspace/rzv2h-rdk/ipl-out
#   IPL_FEATURES_FILE  multi-OS options file, by default ipl/machine-features.conf
#   IPL_FEATURES       the options themselves, which override the file

IPL_WORK_DIR="$(abspath "${IPL_WORK_DIR:-${WORKSPACE_DIR}/ipl-work}")"
IPL_OUT_DIR="$(abspath "${IPL_OUT_DIR:-${WORKSPACE_DIR}/ipl-out}")"

# all checks out, patches and builds. A source tree with local changes is
# built as it is, and the run says so.
# keep rebuilds IPL_WORK_DIR as it is. force discards local changes first.
# clean removes IPL_OUT_DIR and keeps the sources.
target_ipl() {
	local opts=()

	[ $# -le 1 ] || die "ipl takes no further arguments; choose the boards with IPL_BOARDS, as in IPL_BOARDS=\"ver1 ver101\" ./build.sh ${BOARD} ipl"

	[ -z "${IPL_FEATURES_FILE:-}" ] || opts+=(-c "$(abspath "${IPL_FEATURES_FILE}")")
	[ -z "${IPL_FEATURES:-}" ] || opts+=(-f "${IPL_FEATURES}")
	case "${1:-all}" in
		all)   opts+=(-a) ;;
		keep)  opts+=(-k) ;;
		force) opts+=(-F) ;;
		clean)
			echo "Removing IPL output ${IPL_OUT_DIR} (sources in ${IPL_WORK_DIR} are kept)"
			rm -rf "${IPL_OUT_DIR}"
			return 0
			;;
		*) die "ipl: unknown sub-command '$1' (one of: all keep force clean)" ;;
	esac
	# shellcheck disable=SC2086
	WORK_DIR="${IPL_WORK_DIR}" OUT_DIR="${IPL_OUT_DIR}" \
		IPL_HINT_KEEP="./build.sh ${BOARD} ipl keep" IPL_HINT_FORCE="./build.sh ${BOARD} ipl force" \
		IPL_HINT_ALL="./build.sh ${BOARD} ipl" \
		TFA_URL="${TFA_URL}" TFA_REV="${TFA_REV}" UBOOT_URL="${UBOOT_URL}" UBOOT_REV="${UBOOT_REV}" \
		"${BOARD_DIR}/ipl/build_ipl.sh" "${opts[@]}" ${IPL_BOARDS}
}

deploy_ipl() {
	local dest="$1" board out
	for board in ${IPL_BOARDS}; do
		out="${IPL_OUT_DIR}/rzv2h-rdk-${board}"
		if [ -f "${out}/bl2_bp_esd-rzv2h-rdk-${board}.bin" ] && [ -f "${out}/fip-rzv2h-rdk-${board}.bin" ]; then
			install -m 644 "${out}/bl2_bp_esd-rzv2h-rdk-${board}.bin" \
				"${out}/fip-rzv2h-rdk-${board}.bin" "${dest}/boot/" || return 1
		else
			echo "Skip: IPL ${board}: not built in ${out}" >&2
		fi
	done
}
