# shellcheck shell=bash
# uvcs_drv.ko is the UVCS video codec driver. It builds from the proprietary
# Renesas UVCS kernel package that vendor/README.md describes. UVCS_TAR=<path>
# uses another copy.
UVCS_TAR="${UVCS_TAR:-${BOARD_DIR}/vendor/uvcs_kernel_package_v4.3.4.0.tar.bz2}"
MOD_SRC=tar
MOD_URL="${UVCS_URL:-file://${UVCS_TAR}}"
MOD_SHA256="${UVCS_SHA256:-a719268bbab3ce13f078158d3ee9b3e7ad1d86c7c04ab8e8ff776e540ecb0738}"
MOD_PATCH_ROOT=uvcs_kernel_package
MOD_BUILD_DIR=uvcs_kernel_package/src/makefile
MOD_JOBS=1

export UVCS_SRC="${MOD_SRC_DIR}/uvcs_kernel_package/src"
export UVCS_INC="${MOD_SRC_DIR}/uvcs_kernel_package"
export VCP4_SRC="${MOD_SRC_DIR}/uvcs_kernel_package/src"
