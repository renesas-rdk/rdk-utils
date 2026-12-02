# shellcheck shell=bash
# R-Car V4H Sparrow Hawk hooks, sourced after board.conf.

# Install the PCIe PHY firmware and its licence into <dir>/usr/lib/firmware.
# Used for both the module tree and the initramfs staging tree.
install_pcie_firmware() {
	local dir="$1" fw lic

	install -d "${dir}/usr/lib/firmware" || return 1
	fw="$(fetch_file "${PCIE_FW_URL}" "${PCIE_FW_SHA256}" rcar_gen4_pcie.bin)" || return 1
	install -m 644 "${fw}" "${dir}/usr/lib/firmware/rcar_gen4_pcie.bin" || return 1
	echo "  usr/lib/firmware/rcar_gen4_pcie.bin"

	# The firmware is redistributable but its licence has to travel with it.
	lic="$(fetch_file "${PCIE_FW_LIC_URL}" "${PCIE_FW_LIC_SHA256}" LICENCE.r8a779g_pcie_phy)" || return 1
	install -m 644 "${lic}" "${dir}/usr/lib/firmware/LICENCE.r8a779g_pcie_phy" || return 1
	echo "  usr/lib/firmware/LICENCE.r8a779g_pcie_phy"
}

# After 'make modules_install' into <dest>/usr/lib/modules/<release>.
hook_kernel_installed() {
	local dest="$1"

	# uio_pdrv_genirq's only OF match entry comes from of_id: without it no
	# "generic-uio" node binds.
	install -d "${dest}/usr/lib/modules-load.d" "${dest}/usr/lib/modprobe.d" || return 1
	echo "uio_pdrv_genirq" > "${dest}/usr/lib/modules-load.d/uio_pdrv_genirq.conf"
	echo 'options uio_pdrv_genirq of_id="generic-uio"' > "${dest}/usr/lib/modprobe.d/uio_pdrv_genirq.conf"

	# pcie-rcar-gen4.ko requests this firmware on every probe.
	install_pcie_firmware "${dest}"
}

# LEGACY: run an unported boot-chain script of local-build-scripts/.
rcar_legacy() {
	local script="$1"
	shift
	( cd "${BOARD_DIR}/local-build-scripts" && "./${script}" "$@" )
}
