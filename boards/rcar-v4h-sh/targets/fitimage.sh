# shellcheck shell=bash
# The U-Boot FIT image, fitImage. It holds the kernel, the base DTB, BL31, an
# optional initramfs and boot/boot.cmd. Every overlay of FIT_OVERLAY_IMAGES is
# a configuration of its own, which boot.cmd selects at run time. The image is
# assembled from the current kernel build.

FIT_DTS_DIR=arch/arm64/boot/dts/renesas
FIT_BL31_FILE="${BL31_NAME}.bin"

# An unset blob comes from this build, and is built when it is missing. A set
# blob comes from elsewhere and is never built here.
fit_ensure_bl31() {
	if [ -n "${BL31_BIN}" ]; then
		[ -f "${BL31_BIN}" ] || die "BL31_BIN=${BL31_BIN} not found (a blob from another build is not built here)"
		return 0
	fi
	BL31_BIN="${TFA_OUTPUT_DIR}/${FIT_BL31_FILE}"
	if [ -f "${BL31_BIN}" ]; then
		echo "BL31: reusing ${BL31_BIN}"
		return 0
	fi
	run_target bl31 all || exit 1
}

fit_ensure_initramfs() {
	if [ -n "${INITRAMFS_CPIO}" ]; then
		[ -f "${INITRAMFS_CPIO}" ] || die "INITRAMFS_CPIO=${INITRAMFS_CPIO} not found (an image from another build is not built here)"
		return 0
	fi
	INITRAMFS_CPIO="${INITRAMFS_OUTPUT_DIR}/${INITRAMFS_NAME}"
	# The initramfs carries a module of this kernel build and the init script.
	if [ ! -f "${INITRAMFS_CPIO}" ]; then
		:
	elif [ "${KERNEL_DIR}/${INITRAMFS_PCIE_MODULE}" -nt "${INITRAMFS_CPIO}" ] ||
		[ "${BOARD_DIR}/boot/initramfs/init" -nt "${INITRAMFS_CPIO}" ]; then
		echo "initramfs: older than the kernel's PCIe module or the init script, building it again"
	else
		echo "initramfs: reusing ${INITRAMFS_CPIO}"
		return 0
	fi
	run_target initramfs all || exit 1
}

# Copy everything the .its refers to into FIT_OUTPUT_DIR. Sets FIT_WITH_INITRAMFS.
fit_stage() {
	local out="${FIT_OUTPUT_DIR}" src="${KERNEL_DIR}/${FIT_DTS_DIR}" e label dtbo missing=0

	banner "Stage FIT image inputs"
	mkdir -p "${out}" || exit 1
	# Stale overlays from an earlier build must not look like part of this FIT.
	find "${out}" -maxdepth 1 -type f -name "${FIT_BOARD_DTB}-*.dtbo" -delete || exit 1

	[ -f "${KERNEL_DIR}/arch/arm64/boot/Image" ] ||
		die "kernel image not found in ${KERNEL_DIR}; build it first: ./build.sh ${BOARD} kernel"
	install -m 644 "${KERNEL_DIR}/arch/arm64/boot/Image" "${out}/Image" || exit 1
	[ -f "${src}/${FIT_BOARD_DTB}.dtb" ] || die "base device tree not found: ${src}/${FIT_BOARD_DTB}.dtb"
	install -m 644 "${src}/${FIT_BOARD_DTB}.dtb" "${out}/" || exit 1

	for e in "${FIT_OVERLAY_IMAGES[@]}"; do
		label="${e%%|*}" dtbo="${e##*|}"
		if [ ! -f "${src}/${dtbo}" ]; then
			echo "Error: overlay not built: ${src}/${dtbo} (FIT node ${label})" >&2
			missing=1
			continue
		fi
		install -m 644 "${src}/${dtbo}" "${out}/" || exit 1
	done
	[ "${missing}" = 0 ] || die "make sure the kernel tree lists the overlays in ${FIT_DTS_DIR}/Makefile"

	install -m 644 "${BL31_BIN}" "${out}/${FIT_BL31_FILE}" || exit 1

	FIT_WITH_INITRAMFS=0
	if [ -f "${INITRAMFS_CPIO}" ]; then
		install -m 644 "${INITRAMFS_CPIO}" "${out}/${INITRAMFS_NAME}" || exit 1
		FIT_WITH_INITRAMFS=1
	else
		warn "no initramfs (${INITRAMFS_CPIO}): the fitImage has no 'initramfs' configuration and only boots a rootfs on eMMC/SD"
	fi
	install -m 644 "${BOARD_DIR}/boot/boot.cmd" "${out}/boot.cmd" || exit 1
}

# Print one image node with a crc32 hash. Further arguments are extra properties.
fit_its_image() {
	local node="$1" desc="$2" data="$3" type="$4" p
	shift 4
	printf '\t\t%s {\n' "${node}"
	printf '\t\t\tdescription = "%s";\n' "${desc}"
	printf '\t\t\tdata = /incbin/("./%s");\n' "${data}"
	printf '\t\t\ttype = "%s";\n' "${type}"
	printf '\t\t\tarch = "arm64";\n'
	for p in "$@"; do printf '\t\t\t%s;\n' "${p}"; done
	printf '\t\t\thash-1 {\n\t\t\t\talgo = "crc32";\n\t\t\t};\n\t\t};\n'
}

fit_its() {
	local e label dtbo name comment
	local hash='\t\t\thash-1 {\n\t\t\t\talgo = "crc32";\n\t\t\t};\n'

	printf '/dts-v1/;\n\n/ {\n'
	printf '\tdescription = "Linux kernel and FDT blob for %s";\n\n' "${FIT_BOARD_DTB}"
	printf '\timages {\n'
	fit_its_image kernel-1 "Linux kernel" Image kernel 'os = "linux"' 'compression = "none"' \
		"load = <${FIT_KERNEL_LOADADDR}>" "entry = <${FIT_KERNEL_LOADADDR}>"
	fit_its_image fdt-1 "Flattened Device Tree blob" "${FIT_BOARD_DTB}.dtb" flat_dt 'compression = "none"'
	fit_its_image atf-1 "ARM Trusted Firmware" "${FIT_BL31_FILE}" tfa-bl31 'os = "arm-trusted-firmware"' \
		'compression = "none"' "load = <${FIT_ATF_LOADADDR}>" "entry = <${FIT_ATF_LOADADDR}>"
	if [ "${FIT_WITH_INITRAMFS}" = 1 ]; then
		fit_its_image ramdisk-1 "Initramfs for driver loading" "${INITRAMFS_NAME}" ramdisk \
			'os = "linux"' 'compression = "none"'
	fi
	fit_its_image script "Boot script for automatic applying dt-overlay " boot.cmd script \
		'os = "u-boot"' 'compression = "none"'
	for e in "${FIT_OVERLAY_IMAGES[@]}"; do
		label="${e%%|*}" dtbo="${e##*|}"
		fit_its_image "${label}" "Flattened Device Tree Overlay" "${dtbo}" flat_dt 'compression = "none"'
	done
	printf '\t};\n\n\tconfigurations {\n\t\tdefault = "default";\n'
	printf '\t\tdefault {\n\t\t\tdescription = "Boot Linux kernel with FDT blob";\n'
	printf '\t\t\tkernel = "kernel-1";\n\t\t\tfdt = "fdt-1";\n\t\t\tloadables = "atf-1";\n'
	printf "${hash}"'\t\t};\n'
	if [ "${FIT_WITH_INITRAMFS}" = 1 ]; then
		printf '\t\tinitramfs {\n\t\t\tdescription = "Boot Linux kernel with FDT blob/Initramfs";\n'
		printf '\t\t\tkernel = "kernel-1";\n\t\t\tfdt = "fdt-1";\n\t\t\tloadables = "atf-1";\n'
		printf '\t\t\tramdisk = "ramdisk-1";\n'
		printf "${hash}"'\t\t};\n'
	fi
	for e in "${FIT_OVERLAY_CONFIGS[@]}"; do
		IFS='|' read -r name label comment <<<"${e}"
		printf '\t\t%s {%s\n\t\t\tfdt = "%s";\n\t\t};\n' "${name}" "${comment}" "${label}"
	done
	printf '\t};\n};\n'
}

fitimage_build() {
	local its="${FIT_OUTPUT_DIR}/fit-image.its"

	require_kernel_tree
	fit_ensure_bl31
	fit_ensure_initramfs
	fit_stage
	if [ -n "${FIT_ITS}" ]; then
		echo "Using custom image tree source: ${FIT_ITS}"
		install -m 644 "${FIT_ITS}" "${its}" || exit 1
	else
		echo "Generating ${its}"
		fit_its > "${its}" || exit 1
	fi
	banner "Build FIT image"
	( cd "${FIT_OUTPUT_DIR}" && mkimage -f ./fit-image.its ./fitImage ) || die "mkimage failed"
	echo "fitImage: ${FIT_OUTPUT_DIR}/fitImage"
	ls -l "${FIT_OUTPUT_DIR}/fitImage"
}

target_fitimage() {
	echo "Output directory: ${FIT_OUTPUT_DIR}"
	case "${1:-all}" in
		# The kernel and modules targets run before boot in 'all'. Assemble from
		# that build instead of building it again.
		all|image) fitimage_build ;;
		clean)
			if [ -d "${FIT_OUTPUT_DIR}" ]; then
				echo "Removing ${FIT_OUTPUT_DIR}"
				rm -rf "${FIT_OUTPUT_DIR}"
			fi
			;;
		*) die "fitimage: unknown sub-command '$1' (one of: all clean)" ;;
	esac
}

# The board boots /boot/fitImage. The device trees go next to it.
deploy_fitimage() {
	local dest="$1" dir="${FIT_OUTPUT_DIR}" f
	if [ ! -f "${dir}/fitImage" ]; then
		echo "Skip: fitImage: not built in ${dir}" >&2
		return 0
	fi
	install -m 644 "${dir}/fitImage" "${dest}/boot/" || return 1
	for f in "${dir}"/*.dtb "${dir}"/*.dtbo; do
		[ -e "${f}" ] && { install -m 644 "${f}" "${dest}/boot/" || return 1; }
	done
	return 0
}
