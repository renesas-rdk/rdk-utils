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

	# The only OF match entry of uio_pdrv_genirq comes from of_id. Without it
	# no "generic-uio" node binds.
	install -d "${dest}/usr/lib/modules-load.d" "${dest}/usr/lib/modprobe.d" || return 1
	echo "uio_pdrv_genirq" > "${dest}/usr/lib/modules-load.d/uio_pdrv_genirq.conf"
	echo 'options uio_pdrv_genirq of_id="generic-uio"' > "${dest}/usr/lib/modprobe.d/uio_pdrv_genirq.conf"

	# pcie-rcar-gen4.ko requests this firmware on every probe.
	install_pcie_firmware "${dest}"
}

# The settings template that U-Boot imports from /boot. install never replaces
# the board's own copy, because INSTALL_EXCLUDE names it.
hook_deploy() {
	install -m 644 "${BOARD_DIR}/boot/uEnv.txt" "$1/boot/uEnv.txt"
}

# The boot chain directories. They are under WORKSPACE_DIR unless the
# environment sets them.
TFA_SRC_DIR="$(abspath "${TFA_SRC_DIR:-${WORKSPACE_DIR}/arm-trusted-firmware}")"
TFA_OUTPUT_DIR="$(abspath "${TFA_OUTPUT_DIR:-${TFA_SRC_DIR}/release}")"
UBOOT_SRC_DIR="$(abspath "${UBOOT_SRC_DIR:-${WORKSPACE_DIR}/u-boot}")"
UBOOT_BUILD_DIR="$(abspath "${UBOOT_BUILD_DIR:-${WORKSPACE_DIR}/u-boot-build}")"
UBOOT_OUTPUT_DIR="$(abspath "${UBOOT_OUTPUT_DIR:-${WORKSPACE_DIR}/u-boot-release}")"
INITRAMFS_SRC_DIR="$(abspath "${INITRAMFS_SRC_DIR:-${WORKSPACE_DIR}/initramfs}")"
INITRAMFS_OUTPUT_DIR="$(abspath "${INITRAMFS_OUTPUT_DIR:-${INITRAMFS_SRC_DIR}}")"
FIT_OUTPUT_DIR="$(abspath "${FIT_OUTPUT_DIR:-${WORKSPACE_DIR}/fitimage}")"
IPL_OUTPUT_DIR="$(abspath "${IPL_OUTPUT_DIR:-${WORKSPACE_DIR}/ipl-burning}")"
INITRAMFS_NAME=uInitramfs.cpio.gz
# The module the initramfs carries, in the kernel tree. CONFIG_PCIE_DW_HOST is
# built in, so this is the only one needed.
INITRAMFS_PCIE_MODULE=drivers/pci/controller/dwc/pcie-rcar-gen4.ko

require_kernel_tree() {
	kernel_tree_valid || die "no kernel tree at ${KERNEL_DIR}. Build it first: ./build.sh ${BOARD} kernel"
}

# shellcheck source=boards/rcar-v4h-sh/verify.sh
source "${BOARD_DIR}/verify.sh"
