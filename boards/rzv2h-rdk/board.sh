# shellcheck shell=bash
# RZ/V2H RDK hooks, sourced after board.conf.

# The U-Boot environment the IPL imports from /boot; in the remoteproc IPL
# mode (default) it enables the remoteproc overlay.
hook_deploy() {
	install -m 644 "${BOARD_DIR}/ipl/uEnv.txt" "$1/boot/uEnv.txt"
}
