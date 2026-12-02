# shellcheck shell=bash
# mali_kbase.ko is the Mali-G31 GPU driver. It builds from the proprietary
# Renesas Mali DDK tarball that vendor/README.md describes. MALI_DDK_TAR=<path>
# uses another copy.
MALI_DDK_TAR="${MALI_DDK_TAR:-${BOARD_DIR}/vendor/mali-g31_km_v1.3.0.tar.gz}"
MOD_SRC=tar
MOD_URL="${MALI_DDK_URL:-file://${MALI_DDK_TAR}}"
MOD_SHA256="${MALI_DDK_SHA256:-30d9625e33ab4a52ab9c995bf0e218d65cc909c320bf85c0e60f3572962fb389}"
MOD_BUILD_DIR=mali_km/drivers/gpu/arm/midgard
# The patches of meta-rz-graphics apply to a deep path inside the tarball.
MOD_PATCH_ROOT="${MOD_BUILD_DIR}"
MOD_PATCH_STRIP=5
# Build with the DDK's own Makefile, not directly with the kernel's Kbuild,
# because that Makefile turns CONFIG_MALI_* into the driver's -D flags.
MOD_MAKE_ARGS=(BUILD=release CONFIG_MALI_PLATFORM_NAME=devicetree CONFIG_MALI_MIDGARD=m
	CONFIG_MALI_DEVFREQ=n CONFIG_MALI_REAL_HW=y)

# Page migration is disabled for kernel 6.18, where address_space_operations
# changed. The callers do not guard with #ifdef, so the stubs need real bodies.
mod_post_fetch() {
	cat > "${MOD_SRC_DIR}/${MOD_BUILD_DIR}/mali_kbase_mem_migrate.c" <<'STUB'
// SPDX-License-Identifier: GPL-2.0
/* Page migration disabled for kernel 6.18+; real stub bodies since callers don't guard with #ifdef. */
#include <mali_kbase.h>
#include "mali_kbase_mem_migrate.h"

bool kbase_is_page_migration_enabled(void)
{
	return false;
}

bool kbase_alloc_page_metadata(struct kbase_device *kbdev, struct page *p, dma_addr_t dma_addr,
			       u8 group_id)
{
	return false;
}

void kbase_free_page_later(struct kbase_device *kbdev, struct page *p)
{
}

void kbase_mem_migrate_init(struct kbase_device *kbdev)
{
}

void kbase_mem_migrate_term(struct kbase_device *kbdev)
{
}
STUB
}
