# shellcheck shell=bash
# RZ/V2H RDK hooks, sourced after board.conf.

# Print the options of ipl/build_ipl.sh for IPL_MODE. The mode of the Multi-OS
# package where U-Boot starts the cores builds the same IPL as remoteproc, so
# it has no name here. IPL_FEATURES overrides
# the mode. The mode custom reads IPL_FEATURES_FILE, by default
# ipl/machine-features.conf.
rz_ipl_features() {
	local file="${IPL_FEATURES_FILE:-${BOARD_DIR}/ipl/machine-features.conf}"
	case "${IPL_MODE}" in
		remoteproc)    echo "RZ_SRAM_REGION_ACCESS RZ_REMOTEPROC" ;;
		ca55-1.8ghz)   echo "RZ_CM33_FIRMWARE_LOAD RZ_CA55_CPU_CLOCKUP" ;;
		cm33-coldboot) echo "RZ_CM33_COLDBOOT" ;;
		custom)
			[ -z "${IPL_FEATURES:-}" ] || { echo "${IPL_FEATURES}"; return 0; }
			[ -f "${file}" ] || die "IPL options file ${file} not found"
			sed -n 's/^[[:space:]]*MACHINE_FEATURES:append[[:space:]]*=[[:space:]]*"\(.*\)".*/\1/p' "${file}" | xargs
			;;
		*) die "IPL_MODE: unknown mode '${IPL_MODE}' (one of: remoteproc ca55-1.8ghz cm33-coldboot custom)" ;;
	esac
}

[ -z "${IPL_FEATURES:-}${IPL_FEATURES_FILE:-}" ] || IPL_MODE=custom

rz_ipl_has() { case " $(rz_ipl_features) " in *" $1 "*) return 0 ;; esac; return 1; }

# With the CA55 at 1.8GHz the kernel needs the matching OPP table.
RZ_CLOCKUP_PATCH="${BOARD_DIR}/patches/kernel/0001-arm64-dts-renesas-r9a09g057-CA55-OPPs-for-1.8GHz-PLL.patch"
hook_kernel_patches() {
	rz_ipl_features >/dev/null || return 1
	! rz_ipl_has RZ_CA55_CPU_CLOCKUP || echo "${RZ_CLOCKUP_PATCH}"
}

# What the user has to do on the board for this IPL mode.
rz_ipl_important() {
	rz_ipl_features >/dev/null || return 1
	# Without the SRAM access the remoteproc driver cannot work. With it, the
	# driver attaches to cores that U-Boot started, so the overlay may stay.
	rz_ipl_has RZ_REMOTEPROC || rz_ipl_has RZ_SRAM_REGION_ACCESS ||
		note_important "The IPL mode '${IPL_MODE}' does not work with remoteproc. Turn the remoteproc overlay off on the board. To do that, remove enable_overlay_remoteproc=1 from /boot/uEnv.txt."
	! rz_ipl_has RZ_CA55_CPU_CLOCKUP ||
		note_important "This build is for the CA55 at 1.8GHz. Its device trees and its IPL belong together. Write this IPL to the board before you boot this kernel."
}

# Where the ipl target leaves the IPL of each board version.
IPL_OUT_DIR="${WORKSPACE_DIR}/ipl-out"

# The IPL and uEnv.txt are not part of the deploy tree. The IPL goes to the
# boot media, and the board keeps its own uEnv.txt. boot/uEnv.txt in this
# directory is a template for it.
hook_deploy() {
	local dest="$1" rel="$2" m

	rz_ipl_important || return 1
	[ -n "${rel}" ] && [ -d "${dest}/usr/lib/modules/${rel}" ] || return 0
	for m in "${MODULES[@]}"; do
		[ -f "${dest}/usr/lib/modules/${rel}/extra/${m}.ko" ] ||
			echo "Skip: modules: ${m}.ko not built (./build.sh ${BOARD} modules)" >&2
	done
}

# shellcheck source=boards/rzv2h-rdk/verify.sh
source "${BOARD_DIR}/verify.sh"
