#!/bin/bash
# LEGACY: paths and helpers for the unported build_*.sh boot-chain scripts here
# (run by ../targets/*.sh). Delete with the last of them.

COMMON_SH_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# build_uboot.sh refuses this directory as a build directory.
RCAR_UTILS_DIR="$(cd "${COMMON_SH_DIR}/.." && pwd)"
RDK_ROOT="${RDK_ROOT:-$(cd "${RCAR_UTILS_DIR}/../.." && pwd)}"

export ARCH="${ARCH:-arm64}"
export CROSS_COMPILE="${CROSS_COMPILE:-aarch64-linux-gnu-}"

WORKSPACE_DIR="${WORKSPACE_DIR:-${RDK_ROOT}/workspace/rcar-v4h-sh}"
KERNEL_DIR="${KERNEL_DIR:-${WORKSPACE_DIR}/linux}"
KERNEL_MODULES_OUTPUT_DIR="${KERNEL_MODULES_OUTPUT_DIR:-${WORKSPACE_DIR}/kernel-modules}"
DOWNLOAD_DIR="${DOWNLOAD_DIR:-${WORKSPACE_DIR}/downloads}"
TFA_SRC_DIR="${TFA_SRC_DIR:-${WORKSPACE_DIR}/arm-trusted-firmware}"
TFA_OUTPUT_DIR="${TFA_OUTPUT_DIR:-${TFA_SRC_DIR}/release}"
UBOOT_SRC_DIR="${UBOOT_SRC_DIR:-${WORKSPACE_DIR}/u-boot}"
UBOOT_BUILD_DIR="${UBOOT_BUILD_DIR:-${WORKSPACE_DIR}/u-boot-build}"
UBOOT_OUTPUT_DIR="${UBOOT_OUTPUT_DIR:-${WORKSPACE_DIR}/u-boot-release}"
INITRAMFS_SRC_DIR="${INITRAMFS_SRC_DIR:-${WORKSPACE_DIR}/initramfs}"
INITRAMFS_OUTPUT_DIR="${INITRAMFS_OUTPUT_DIR:-${INITRAMFS_SRC_DIR}}"
FIT_OUTPUT_DIR="${FIT_OUTPUT_DIR:-${WORKSPACE_DIR}/fitimage}"
IPL_OUTPUT_DIR="${IPL_OUTPUT_DIR:-${WORKSPACE_DIR}/ipl-burning}"

# fetch_file and install_pcie_firmware, shared with build.sh.
# shellcheck disable=SC1091
source "${RDK_ROOT}/lib/common.sh"
# shellcheck disable=SC1091
source "${RCAR_UTILS_DIR}/board.sh"

show_help() {
	echo "Error: invalid sub-command. See: ./build.sh help rcar-v4h-sh" >&2
	exit 1
}

ensure_kernel_dir() {
	if [ ! -f "${KERNEL_DIR}/Makefile" ] || [ ! -d "${KERNEL_DIR}/arch/arm64" ]; then
		echo "Error: no kernel tree at ${KERNEL_DIR}. Build it first: ./build.sh rcar-v4h-sh kernel"
		return 1
	fi
}
