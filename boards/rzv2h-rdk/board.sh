# shellcheck shell=bash
# RZ/V2H RDK hooks, sourced after board.conf.

# The U-Boot environment that the IPL imports from /boot. In the remoteproc
# IPL mode, which is the default, it enables the remoteproc overlay.
hook_deploy() {
	local dest="$1" rel="$2" m

	install -m 644 "${BOARD_DIR}/boot/uEnv.txt" "${dest}/boot/uEnv.txt" || return 1
	[ -n "${rel}" ] && [ -d "${dest}/usr/lib/modules/${rel}" ] || return 0
	for m in "${MODULES[@]}"; do
		[ -f "${dest}/usr/lib/modules/${rel}/extra/${m}.ko" ] ||
			echo "Skip: modules: ${m}.ko not built (./build.sh ${BOARD} modules)" >&2
	done
}

# shellcheck source=boards/rzv2h-rdk/verify.sh
source "${BOARD_DIR}/verify.sh"
