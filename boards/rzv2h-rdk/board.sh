# shellcheck shell=bash
# RZ/V2H RDK hooks, sourced after board.conf.

# The IPL and uEnv.txt are not part of the deploy tree. The IPL goes to the
# boot media, and the board keeps its own uEnv.txt. boot/uEnv.txt in this
# directory is a template for it.
hook_deploy() {
	local dest="$1" rel="$2" m

	[ -n "${rel}" ] && [ -d "${dest}/usr/lib/modules/${rel}" ] || return 0
	for m in "${MODULES[@]}"; do
		[ -f "${dest}/usr/lib/modules/${rel}/extra/${m}.ko" ] ||
			echo "Skip: modules: ${m}.ko not built (./build.sh ${BOARD} modules)" >&2
	done
}

# shellcheck source=boards/rzv2h-rdk/verify.sh
source "${BOARD_DIR}/verify.sh"
