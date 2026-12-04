# shellcheck shell=bash
# hook_verify for the Sparrow Hawk, sourced by board.sh. Every check here is for
# a failure the build itself does not report, such as a stale fitImage, an
# overlay that no longer applies, an initramfs module of another kernel or a
# broken IPL.

# Kernel, ramdisk, overlays and BL31 of boot/fitImage.
rcar_verify_fit() {
	local dest="$1" rel="$2" want_rt="$3" fit="$1/boot/fitImage" listing n tmp idx

	verify_section "fitImage"
	if [ ! -f "${fit}" ]; then
		verify_fail "no boot/fitImage. Run: ./build.sh ${BOARD} fitimage${KERNEL_VARIANT:+ --variant ${KERNEL_VARIANT}}, then deploy"
		return
	fi
	if ! listing="$(mkimage -l "${fit}" 2>&1)"; then
		verify_fail "mkimage cannot parse boot/fitImage"
		return
	fi
	verify_ok "boot/fitImage parses ($(stat -c%s "${fit}") bytes)"
	# boot.cmd boots "#initramfs" when the rootfs is not on eMMC or SD.
	for n in kernel-1 fdt-1 atf-1 ramdisk-1 script; do
		grep -q "(${n})" <<<"${listing}" && verify_ok "image node ${n}" || verify_fail "image node ${n} missing"
	done
	n="$(grep -c '^ Configuration ' <<<"${listing}")"
	[ "${n}" -ge $((2 + ${#FIT_OVERLAY_CONFIGS[@]})) ] && verify_ok "${n} FIT configurations" ||
		verify_fail "only ${n} FIT configurations; overlays are missing"

	tmp="$(mktemp -d)" || return
	# The image index in the FIT is the order of the "Image <n> (<node>)" lines.
	idx="$(sed -n 's/^ Image \([0-9]*\) (kernel-1)$/\1/p' <<<"${listing}")"
	if [ -n "${idx}" ] && dumpimage -T flat_dt -p "${idx}" -o "${tmp}/Image" "${fit}" >/dev/null 2>&1; then
		verify_kernel_image "${tmp}/Image" "fitImage kernel" "${rel}" "${want_rt}"
	else
		verify_fail "cannot extract the kernel from boot/fitImage"
	fi
	# deploy copies the device trees next to the fitImage. They show whether the
	# FIT has the device tree of the current kernel build.
	idx="$(sed -n 's/^ Image \([0-9]*\) (fdt-1)$/\1/p' <<<"${listing}")"
	if [ -n "${idx}" ] && dumpimage -T flat_dt -p "${idx}" -o "${tmp}/dtb" "${fit}" >/dev/null 2>&1 &&
		cmp -s "${tmp}/dtb" "${dest}/boot/${FIT_BOARD_DTB}.dtb"; then
		verify_ok "fitImage device tree is boot/${FIT_BOARD_DTB}.dtb"
	else
		verify_fail "fitImage device tree differs from boot/${FIT_BOARD_DTB}.dtb (run: ./build.sh ${BOARD} fitimage, then deploy)"
	fi
	idx="$(sed -n 's/^ Image \([0-9]*\) (ramdisk-1)$/\1/p' <<<"${listing}")"
	if [ -n "${idx}" ] && dumpimage -T flat_dt -p "${idx}" -o "${tmp}/initramfs" "${fit}" >/dev/null 2>&1; then
		rcar_verify_initramfs "${tmp}/initramfs" "${rel}" "${tmp}"
	fi
	rm -rf "${tmp}"
}

# The initramfs exists to load pcie-rcar-gen4.ko, so the module's vermagic
# must be this kernel's.
rcar_verify_initramfs() {
	local cpio="$1" rel="$2" tmp="$3" listing f magic

	verify_section "Initramfs (in the fitImage)"
	if ! listing="$(zcat "${cpio}" | cpio -t --quiet 2>/dev/null)"; then
		verify_fail "cannot read the initramfs"
		return
	fi
	for f in init linuxrc pcie-rcar-gen4.ko usr/lib/firmware/rcar_gen4_pcie.bin; do
		grep -qx "${f}" <<<"${listing}" && verify_ok "contains ${f}" || verify_fail "missing ${f}"
	done
	( cd "${tmp}" && zcat "${cpio}" | cpio -id --quiet pcie-rcar-gen4.ko 2>/dev/null )
	magic="$(modinfo -F vermagic "${tmp}/pcie-rcar-gen4.ko" 2>/dev/null)"
	case "${magic}" in
		"${rel} "*) verify_ok "pcie-rcar-gen4.ko is built for ${rel}" ;;
		*) verify_fail "pcie-rcar-gen4.ko vermagic '${magic}'. Run: ./build.sh ${BOARD} fitimage${KERNEL_VARIANT:+ --variant ${KERNEL_VARIANT}}, then deploy" ;;
	esac
}

# A .dtbo that no longer applies only shows when the board boots with it.
rcar_verify_overlays() {
	local dest="$1" base="$1/boot/${FIT_BOARD_DTB}.dtb" tmp o err n=0 f stale=""
	local src="${KERNEL_DIR}/arch/arm64/boot/dts/renesas"

	verify_section "Device tree overlays"
	if [ ! -f "${base}" ]; then
		verify_fail "no boot/${FIT_BOARD_DTB}.dtb"
		return
	fi
	tmp="$(mktemp)" || return
	for o in "${dest}/boot/${FIT_BOARD_DTB}"-*.dtbo; do
		[ -e "${o}" ] || continue
		n=$((n + 1))
		if err="$(fdtoverlay -i "${base}" -o "${tmp}" "${o}" 2>&1)"; then
			verify_ok "applies: $(basename "${o}")"
		else
			verify_fail "does not apply: $(basename "${o}")"
			verify_note "${err}"
		fi
	done
	rm -f "${tmp}"
	# A device tree rebuilt after the fitImage is not in the fitImage.
	for f in "${base}" "${dest}/boot/${FIT_BOARD_DTB}"-*.dtbo; do
		[ -f "${src}/$(basename "${f}")" ] || continue
		cmp -s "${f}" "${src}/$(basename "${f}")" || stale+=" $(basename "${f}")"
	done
	if [ -d "${src}" ]; then
		[ -z "${stale}" ] && verify_ok "device trees are the ones of the kernel build" ||
			verify_fail "older than the kernel build:${stale} (run: ./build.sh ${BOARD} fitimage, then deploy)"
	fi
	[ "${n}" = "${#FIT_OVERLAY_IMAGES[@]}" ] || verify_fail "${n} overlays in boot/, FIT_OVERLAY_IMAGES has ${#FIT_OVERLAY_IMAGES[@]}"
}

rcar_verify_rootfs_files() {
	local dest="$1" rel="$2" f fw="$1/usr/lib/firmware/rcar_gen4_pcie.bin"

	verify_section "Out-of-tree modules and firmware"
	for f in updates/cmemdrv.ko extra/qos.ko extra/pvrsrvkm.ko; do
		[ -f "${dest}/usr/lib/modules/${rel}/${f}" ] && verify_ok "${f}" || verify_fail "${f} missing (run: ./build.sh ${BOARD} modules)"
	done
	# pcie-rcar-gen4 requests it on every probe, and the distro linux-firmware
	# does not have it.
	if [ -f "${fw}" ] && [ "$(sha256sum "${fw}" | cut -d' ' -f1)" = "${PCIE_FW_SHA256}" ]; then
		verify_ok "PCIe PHY firmware (pinned checksum)"
	else
		verify_fail "usr/lib/firmware/rcar_gen4_pcie.bin missing or not the pinned one"
	fi
	# pvrsrvkm refuses firmware of another DDK release.
	if compgen -G "${dest}/usr/lib/firmware/rgx.fw.*" >/dev/null; then
		verify_ok "GPU firmware $(basename "$(compgen -G "${dest}/usr/lib/firmware/rgx.fw.*" | head -1)")"
	else
		verify_fail "no GPU firmware usr/lib/firmware/rgx.fw.*"
	fi
	for f in modules-load.d/cmemdrv.conf modules-load.d/pvrsrvkm.conf modules-load.d/uio_pdrv_genirq.conf \
		modprobe.d/cmemdrv.conf modprobe.d/uio_pdrv_genirq.conf; do
		[ -f "${dest}/usr/lib/${f}" ] && verify_ok "usr/lib/${f}" || verify_fail "usr/lib/${f} missing"
	done
}

# The IPL package is not deployed. It is checked when it is built.
rcar_verify_ipl() {
	local out="${IPL_OUTPUT_DIR}" flash="${IPL_OUTPUT_DIR}/flash.bin" f missing=0 size tmp listing n v d fw

	verify_section "IPL burning package"
	if [ ! -d "${out}" ]; then
		verify_note "not built (only needed to write the QSPI flash)"
		return
	fi
	for f in burn.py ipl_burning.py ipl_burning.json run.sh run.bat flash.bin \
		Flash_writer_sparrow_hawk_CR52.mot rcar_gen4_pcie.bin LICENSE-index.txt \
		License/LICENSE.MIT License/LICENSE.BSD-3-Clause License/LICENCE.r8a779g_pcie_phy \
		License/u-boot_licenses/README License/u-boot_licenses/generic_GPL-2.0-or-later \
		python-embed-amd64/python.exe python-embed-amd64/get-pip.py; do
		[ -f "${out}/${f}" ] || { verify_fail "missing ${f}"; missing=1; }
	done
	[ "${missing}" = 1 ] || verify_ok "all package files present"
	[ -f "${flash}" ] || return

	size="$(stat -c%s "${flash}")"
	[ "${size}" -le $((IPL_PCIE_FW_FLASH_OFFSET)) ] && verify_ok "flash.bin (${size} bytes) ends below the PCIe firmware" ||
		verify_fail "flash.bin (${size} bytes) overlaps the PCIe firmware at ${IPL_PCIE_FW_FLASH_OFFSET}"
	if [ -f "${UBOOT_OUTPUT_DIR}/flash.bin" ]; then
		cmp -s "${UBOOT_OUTPUT_DIR}/flash.bin" "${flash}" && verify_ok "flash.bin is the current U-Boot build" ||
			verify_fail "flash.bin differs from ${UBOOT_OUTPUT_DIR}/flash.bin (run: ./build.sh ${BOARD} ipl)"
	fi

	# SPL loads this FIT from CONFIG_SYS_SPI_U_BOOT_OFFS. Without it the board
	# stops after SPL.
	tmp="$(mktemp)" || return
	tail -c +$((0x80001)) "${flash}" > "${tmp}"
	if listing="$(mkimage -l "${tmp}" 2>&1)"; then
		for n in uboot fdt-1; do
			grep -q "(${n})" <<<"${listing}" && verify_ok "U-Boot FIT at 0x80000 has ${n}" ||
				verify_fail "U-Boot FIT at 0x80000 has no ${n}"
		done
	else
		verify_fail "no U-Boot FIT at offset 0x80000 of flash.bin"
	fi
	rm -f "${tmp}"

	# Without this environment the board cannot find the fitImage or uEnv.txt.
	for v in bootcmd= autoconf_mmc= renesas_rcar_gen4_load_firmware= load_uenv=; do
		grep -aqF "${v}" "${flash}" && verify_ok "environment has ${v%=}" || verify_fail "environment has no ${v%=}"
	done
	for d in mmc nvme usb; do
		LC_ALL=C grep -aqE "autoconf_${d}=[^[:cntrl:]]*run load_uenv" "${flash}" &&
			verify_ok "autoconf_${d} reads /boot/uEnv.txt" || verify_fail "autoconf_${d} does not run load_uenv"
	done

	# U-Boot reads a fixed 0x8000 bytes of it.
	fw="${out}/rcar_gen4_pcie.bin"
	if [ -f "${fw}" ]; then
		[ "$(sha256sum "${fw}" | cut -d' ' -f1)" = "${PCIE_FW_SHA256}" ] && [ "$(stat -c%s "${fw}")" = $((0x8000)) ] &&
			verify_ok "PCIe firmware: pinned checksum, 0x8000 bytes" || verify_fail "rcar_gen4_pcie.bin is not the pinned 0x8000-byte blob"
	fi
	grep -q '^import site' "${out}"/python-embed-amd64/*._pth 2>/dev/null && verify_ok "embedded Python has site enabled" ||
		verify_fail "embedded Python ._pth does not enable site; run.bat cannot install pip"
}

hook_verify() {
	local dest="$1" rel="$2" want_rt="$3"

	if [ -n "${rel}" ]; then
		rcar_verify_fit "${dest}" "${rel}" "${want_rt}"
		rcar_verify_rootfs_files "${dest}" "${rel}"
	fi
	rcar_verify_overlays "${dest}"
	# install does not copy the IPL package, so its state does not hold an install back.
	[ "${VERIFY_FOR_INSTALL:-0}" = 1 ] || rcar_verify_ipl
}
