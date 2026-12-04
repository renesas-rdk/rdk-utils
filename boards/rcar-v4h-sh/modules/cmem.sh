# shellcheck shell=bash
# cmemdrv: contiguous memory allocator used by the R-Car V4H accelerators.
MOD_SRC=git
MOD_URL=https://github.com/renesas-rcar/cmem.git
MOD_REV=e67f473cddb089f71abead8bf18f618d42f515da
MOD_INSTALL_DIR=updates

# rootfs/usr/lib/modprobe.d/cmemdrv.conf sets the size it reserves.

mod_install_extra() {
	local dest="$1"
	# Public header for applications using the driver.
	install -Dm 644 "${MOD_SRC_DIR}/cmemdrv.h" "${dest}/usr/include/linux/cmemdrv.h" || return 1
	echo "  usr/include/linux/cmemdrv.h"
}
