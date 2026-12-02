# shellcheck shell=bash
# qos: R-Car bus QoS driver.
MOD_SRC=git
MOD_URL=https://github.com/renesas-rcar/qos_drv.git
MOD_REV=72a861aab57e0529b0f24ea2febdaa7afce52fda
MOD_BUILD_DIR=qos-module/files/qos/drv

mod_install_extra() {
	# Public header for applications using the driver.
	install -Dm 644 "${MOD_SRC_DIR}/${MOD_BUILD_DIR}/qos_public_common.h" \
		"$1/usr/include/qos_public_common.h" || return 1
	echo "  usr/include/qos_public_common.h"
}
