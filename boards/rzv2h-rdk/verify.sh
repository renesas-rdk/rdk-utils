# shellcheck shell=bash
# hook_verify for the RZ/V2H RDK, sourced by board.sh.

# Checks the device trees of both boards, the overlays U-Boot applies and
# the out-of-tree modules.
hook_verify() {
	local dest="$1" rel="$2" d f m fast ipl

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
	# The CA55 OPP table has to match the PLL setting of the IPL.
	f="${dest}/boot/dtb/renesas/rzv2h-rdk-ver101.dtb"
	if [ -f "${f}" ]; then
		fast=0
		! fdtget -l "${f}" /opp-table-0 2>/dev/null | grep -qx 'opp-1800000000' || fast=1
		[ "${fast}" = 0 ] && verify_ok "device trees have the CA55 OPPs for 1.7GHz" ||
			verify_ok "device trees have the CA55 OPPs for 1.8GHz (IPL mode ca55-1.8ghz)"
		for ipl in "${IPL_OUT_DIR}"/rzv2h-rdk-*/features.txt; do
			[ -f "${ipl}" ] || continue
			d="$(basename "$(dirname "${ipl}")")"
			case " $(cat "${ipl}") " in *" RZ_CA55_CPU_CLOCKUP "*) m=1 ;; *) m=0 ;; esac
			[ "${m}" = "${fast}" ] && verify_ok "the IPL built for ${d} runs the CA55 at that clock" ||
				verify_fail "the IPL built for ${d} runs the CA55 at $([ "${m}" = 1 ] && echo 1.8 || echo 1.7)GHz. Build the kernel and the IPL with one IPL_MODE"
		done
	fi
	[ -n "${rel}" ] || return 0
	for m in "${MODULES[@]}"; do
		if [ -f "${dest}/usr/lib/modules/${rel}/extra/${m}.ko" ]; then
			verify_ok "extra/${m}.ko"
		elif deploy_left_out "${m}"; then
			verify_skip "extra/${m}.ko is not in this build, because the vendor tarball is missing"
		else
			verify_fail "extra/${m}.ko not built. Run: ./build.sh ${BOARD} modules${KERNEL_VARIANT:+ --variant ${KERNEL_VARIANT}}, then deploy"
		fi
	done
}
