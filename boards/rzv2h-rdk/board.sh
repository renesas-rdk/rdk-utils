# shellcheck shell=bash
# RZ/V2H RDK hooks, sourced after board.conf.

# The U-Boot environment the IPL imports from /boot; in the remoteproc IPL
# mode (default) it enables the remoteproc overlay.
hook_deploy() {
	local dest="$1" rel="$2" m

	install -m 644 "${BOARD_DIR}/ipl/uEnv.txt" "${dest}/boot/uEnv.txt" || return 1
	[ -n "${rel}" ] && [ -d "${dest}/usr/lib/modules/${rel}" ] || return 0
	for m in "${MODULES[@]}"; do
		[ -f "${dest}/usr/lib/modules/${rel}/extra/${m}.ko" ] ||
			echo "Skip: modules: ${m}.ko not built (./build.sh ${BOARD} modules)" >&2
	done
}

# verify: device trees of both boards, the overlays U-Boot applies, uEnv.txt
# and the out-of-tree modules.
hook_verify() {
	local dest="$1" rel="$2" d f m

	verify_section "RZ/V2H RDK"
	for d in ver1 ver101; do
		f="${dest}/boot/dtb/renesas/rzv2h-rdk-${d}.dtb"
		if [ ! -f "${f}" ]; then
			verify_fail "no boot/dtb/renesas/rzv2h-rdk-${d}.dtb"
		elif fdtget -l "${f}" /__symbols__ >/dev/null 2>&1 || grep -qa __symbols__ "${f}"; then
			verify_ok "rzv2h-rdk-${d}.dtb, with __symbols__ for the overlays"
		else
			verify_fail "rzv2h-rdk-${d}.dtb has no __symbols__: U-Boot cannot apply overlays"
		fi
	done
	for f in audio-codec can ext-spi remoteproc; do
		[ -f "${dest}/boot/dtb/renesas/overlays/rzv2h-rdk-${f}.dtbo" ] &&
			verify_ok "overlay rzv2h-rdk-${f}.dtbo" || verify_fail "overlay rzv2h-rdk-${f}.dtbo missing"
	done
	grep -q '^enable_overlay_remoteproc=1' "${dest}/boot/uEnv.txt" 2>/dev/null &&
		verify_ok "boot/uEnv.txt enables the remoteproc overlay" ||
		verify_fail "boot/uEnv.txt missing or without enable_overlay_remoteproc=1"
	[ -n "${rel}" ] || return 0
	for m in "${MODULES[@]}"; do
		[ -f "${dest}/usr/lib/modules/${rel}/extra/${m}.ko" ] &&
			verify_ok "extra/${m}.ko" || verify_fail "extra/${m}.ko not built (./build.sh ${BOARD} modules)"
	done
}
