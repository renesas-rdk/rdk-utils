# shellcheck shell=bash
# IPL (BL2 + FIP with BL31/U-Boot) for the boards in IPL_BOARDS, built by
# ipl/build_ipl.sh. TF-A and U-Boot are pinned in board.conf, patches in patches/.
#   IPL_WORK_DIR       sources (default: workspace/rzv2h-rdk/ipl-work)
#   IPL_OUT_DIR        output (default: workspace/rzv2h-rdk/ipl-out)
#   IPL_FEATURES_FILE  multi-OS options file (default: ipl/machine-features.conf)
#   IPL_FEATURES       the options themselves, overriding the file

IPL_WORK_DIR="$(abspath "${IPL_WORK_DIR:-${WORKSPACE_DIR}/ipl-work}")"
IPL_OUT_DIR="$(abspath "${IPL_OUT_DIR:-${WORKSPACE_DIR}/ipl-out}")"

# all: check out, patch, build; stops if IPL_WORK_DIR has local changes.
# keep: rebuild IPL_WORK_DIR as it is. force: discard local changes first.
# clean: remove IPL_OUT_DIR, the sources are kept.
target_ipl() {
	local opts=()

	[ -z "${IPL_FEATURES_FILE:-}" ] || opts+=(-c "$(abspath "${IPL_FEATURES_FILE}")")
	[ -z "${IPL_FEATURES:-}" ] || opts+=(-f "${IPL_FEATURES}")
	case "${1:-all}" in
		all)   ;;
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
