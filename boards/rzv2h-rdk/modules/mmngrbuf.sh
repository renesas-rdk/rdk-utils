# shellcheck shell=bash
# mmngrbuf.ko: dmabuf companion of mmngr.
MOD_SRC=git
MOD_URL=https://github.com/renesas-rcar/mmngr_drv.git
MOD_REV=2439802426474136312bd10bc4c143fbf1c84850
MOD_BUILD_DIR=mmngr_drv/mmngrbuf/mmngrbuf-module/files/mmngrbuf/drv
# make install puts the public headers into INCSHARED for the modules built
# after this one; Module.symvers goes to the kernel tree for the same reason.
MOD_MAKE_INSTALL=1
MOD_EXPORT_SYMVERS=1
export INCSHARED="${INCSHARED:-${EXT_MODULES_SRC_DIR}/staging/include}"
mkdir -p "${INCSHARED}"
