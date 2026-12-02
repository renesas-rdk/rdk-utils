# shellcheck shell=bash
# vspm.ko: VSP manager.
MOD_SRC=git
MOD_URL=https://github.com/renesas-rcar/vspm_drv.git
MOD_REV=07787fc1168e7fe37c305aca151a6f756f35874f
MOD_BUILD_DIR=vspm-module/files/vspm/drv
# make install puts the public headers into INCSHARED for the modules built
# after this one; Module.symvers goes to the kernel tree for the same reason.
MOD_MAKE_INSTALL=1
MOD_EXPORT_SYMVERS=1
export INCSHARED="${INCSHARED:-${EXT_MODULES_SRC_DIR}/staging/include}"
mkdir -p "${INCSHARED}"
