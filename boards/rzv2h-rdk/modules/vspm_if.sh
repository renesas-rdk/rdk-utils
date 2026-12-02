# shellcheck shell=bash
# vspm_if.ko: VSPM interface.
MOD_SRC=git
MOD_URL=https://github.com/renesas-rcar/vspmif_drv.git
MOD_REV=2fdb2838a5625e4231f1cff5d10079acc4954952
MOD_BUILD_DIR=vspm_if-module/files/vspm_if/drv
# make install puts the public headers into INCSHARED for the modules built
# after this one; Module.symvers goes to the kernel tree for the same reason.
MOD_MAKE_INSTALL=1
MOD_EXPORT_SYMVERS=1
MOD_DEPENDS=(vspm)
export INCSHARED="${INCSHARED:-${EXT_MODULES_SRC_DIR}/staging/include}"
mkdir -p "${INCSHARED}"
