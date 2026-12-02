# shellcheck shell=bash
# The early-boot initramfs, uInitramfs.cpio.gz. It holds a static busybox,
# pcie-rcar-gen4.ko from this kernel build, the PCIe PHY firmware and
# boot/initramfs/init. The module's vermagic must match the fitImage kernel.
# With it the board can boot a rootfs behind PCIe.

INITRAMFS_BUSYBOX_DIR="${INITRAMFS_SRC_DIR}/busybox"
INITRAMFS_STAGE_DIR="${INITRAMFS_SRC_DIR}/rootfs"
# Holds BUSYBOX_SHA256 of the tarball a checked busybox was built from.
INITRAMFS_BUSYBOX_STAMP="${INITRAMFS_BUSYBOX_DIR}/.rdk-built"

# Prints what is wrong with the busybox binary and fails, or prints nothing.
# A host binary would only fail as /init on the board.
initramfs_busybox_check() {
	local desc
	desc="$(file -b "$1")"
	grep -q "statically linked" <<<"${desc}" || { echo "is not statically linked; install libc6-dev-arm64-cross"; return 1; }
	grep -q "ARM aarch64" <<<"${desc}" || { echo "was not built for arm64 (${desc}); CROSS_COMPILE=${CROSS_COMPILE}"; return 1; }
}

initramfs_busybox() {
	local tarball why bb="${INITRAMFS_BUSYBOX_DIR}"

	command -v file >/dev/null 2>&1 || die "'file' not found: sudo apt install file"
	# The stamp is written after the checks, so a binary that failed them, or one
	# of another BUSYBOX_SHA256, is built again.
	if [ -x "${bb}/busybox" ] && [ "$(cat "${INITRAMFS_BUSYBOX_STAMP}" 2>/dev/null)" = "${BUSYBOX_SHA256}" ] &&
		initramfs_busybox_check "${bb}/busybox" >/dev/null; then
		echo "busybox: already built"
		return 0
	fi
	tarball="$(fetch_file "${BUSYBOX_URL}" "${BUSYBOX_SHA256}")" || exit 1

	banner "Build busybox"
	rm -rf "${bb}"
	mkdir -p "${bb}" || exit 1
	tar xf "${tarball}" -C "${bb}" --strip-components=1 || exit 1
	make -C "${bb}" defconfig >/dev/null || exit 1
	# Build it static. tc does not build against current kernel headers and the
	# initramfs does not need it.
	sed -i -e 's/^# CONFIG_STATIC is not set/CONFIG_STATIC=y/' \
		-e 's/^CONFIG_TC=y/# CONFIG_TC is not set/' "${bb}/.config" || exit 1
	# busybox' kconfig predates olddefconfig.
	make -C "${bb}" silentoldconfig </dev/null >/dev/null || exit 1
	grep -q '^CONFIG_STATIC=y' "${bb}/.config" || die "could not enable CONFIG_STATIC in the busybox config"
	make -C "${bb}" -j"$(jobs_count)" || die "busybox build failed"

	why="$(initramfs_busybox_check "${bb}/busybox")" || die "${bb}/busybox ${why}"
	echo "${BUSYBOX_SHA256}" > "${INITRAMFS_BUSYBOX_STAMP}"
}

initramfs_stage() {
	local ko="${KERNEL_DIR}/${INITRAMFS_PCIE_MODULE}" st="${INITRAMFS_STAGE_DIR}"

	[ -f "${ko}" ] || die "${ko} not found; build the kernel modules first: ./build.sh ${BOARD} kernel"

	banner "Stage the initramfs tree"
	rm -rf "${st}"
	mkdir -p "${st}" || exit 1
	# Create the applet links from busybox.links, without running the arm64 binary.
	make -C "${INITRAMFS_BUSYBOX_DIR}" CONFIG_PREFIX="${st}" install >/dev/null || exit 1
	install -d "${st}/proc" "${st}/dev" "${st}/sys" "${st}/mnt" "${st}/usr/lib/firmware" || exit 1
	# The firmware loader only searches /lib/firmware.
	ln -sfn usr/lib "${st}/lib"
	echo "  lib -> usr/lib"
	install -m 644 "${ko}" "${st}/$(basename "${ko}")" || exit 1
	echo "  $(basename "${ko}")"
	install_pcie_firmware "${st}" || exit 1
	install -m 755 "${BOARD_DIR}/boot/initramfs/init" "${st}/init" || exit 1
	echo "  init"
}

initramfs_image() {
	local out="${INITRAMFS_OUTPUT_DIR}/${INITRAMFS_NAME}"

	banner "Build the initramfs"
	mkdir -p "${INITRAMFS_OUTPUT_DIR}" || exit 1
	# Owned by root in the image although the build is not.
	( cd "${INITRAMFS_STAGE_DIR}" && find . | cpio -o -H newc --quiet --owner=0:0 | gzip -9 ) > "${out}" ||
		die "cannot write ${out}"
	echo "initramfs: ${out}"
	ls -l "${out}"
}

initramfs_clean() {
	local d
	for d in "${INITRAMFS_BUSYBOX_DIR}" "${INITRAMFS_STAGE_DIR}"; do
		[ -d "${d}" ] || continue
		echo "Removing ${d}"
		rm -rf "${d}"
	done
	rm -f "${INITRAMFS_OUTPUT_DIR}/${INITRAMFS_NAME}"
}

target_initramfs() {
	echo "Source directory: ${INITRAMFS_SRC_DIR}"
	echo "Output directory: ${INITRAMFS_OUTPUT_DIR}"
	case "${1:-all}" in
		all|image) require_kernel_tree; initramfs_busybox; initramfs_stage; initramfs_image ;;
		busybox)   initramfs_busybox ;;
		clean)     initramfs_clean ;;
		*)         die "initramfs: unknown sub-command '$1' (one of: all image busybox clean)" ;;
	esac
}
