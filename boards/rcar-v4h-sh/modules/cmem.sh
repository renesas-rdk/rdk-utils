# shellcheck shell=bash
# cmemdrv: contiguous memory allocator used by the R-Car V4H accelerators.
MOD_SRC=git
MOD_URL=https://github.com/renesas-rcar/cmem.git
MOD_REV=e67f473cddb089f71abead8bf18f618d42f515da
MOD_INSTALL_DIR=updates

# The size cmemdrv reserves, written as "options cmemdrv bsize=...". Use
# 0x1f000000 when RGID_ON=1.
CMEM_BSIZE="${CMEM_BSIZE:-0x20000000}"

mod_install_extra() {
	local dest="$1"
	install -d "${dest}/usr/lib/modules-load.d" "${dest}/usr/lib/modprobe.d" || return 1
	echo "cmemdrv" > "${dest}/usr/lib/modules-load.d/cmemdrv.conf"
	echo "options cmemdrv bsize=${CMEM_BSIZE}" > "${dest}/usr/lib/modprobe.d/cmemdrv.conf"
	echo "  usr/lib/modules-load.d/cmemdrv.conf"
	echo "  usr/lib/modprobe.d/cmemdrv.conf"
	# Public header for applications using the driver.
	install -Dm 644 "${MOD_SRC_DIR}/cmemdrv.h" "${dest}/usr/include/linux/cmemdrv.h" || return 1
	echo "  usr/include/linux/cmemdrv.h"
}
