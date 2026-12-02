# shellcheck shell=bash
# hook_verify for the RZ/V2H RDK, sourced by board.sh.

# Checks the device trees of both boards, the overlays U-Boot applies,
# uEnv.txt and the out-of-tree modules.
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
	# install never copies this template, and the other IPL modes leave the
	# overlay off, so its setting is reported and is not a failure.
	if [ ! -f "${dest}/boot/uEnv.txt" ]; then
		verify_fail "boot/uEnv.txt missing"
	elif grep -q '^enable_overlay_remoteproc=1' "${dest}/boot/uEnv.txt"; then
		verify_ok "boot/uEnv.txt template enables the remoteproc overlay"
	else
		verify_ok "boot/uEnv.txt template"
		verify_note "enable_overlay_remoteproc=1 is not set: right for every IPL mode but remoteproc"
	fi
	[ -n "${rel}" ] || return 0
	for m in "${MODULES[@]}"; do
		[ -f "${dest}/usr/lib/modules/${rel}/extra/${m}.ko" ] &&
			verify_ok "extra/${m}.ko" || verify_fail "extra/${m}.ko not built (./build.sh ${BOARD} modules)"
	done
}
