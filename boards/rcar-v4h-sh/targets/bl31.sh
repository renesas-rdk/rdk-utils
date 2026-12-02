# shellcheck shell=bash
# TF-A BL31 (bl31-sparrow-hawk.{bin,elf,srec}), loaded by every FIT configuration.

# Fetches only the pinned commit by default, and the full history with
# GIT_SHALLOW=0.
bl31_fetch() {
	git_ensure_rev "${TFA_SRC_DIR}" "${TFA_URL}" "" "${TFA_SRCREV}" arm-trusted-firmware TFA_SRCREV
}

bl31_build() {
	local rel="${TFA_SRC_DIR}/build/${TFA_PLAT}/release" f
	local opt=(PLAT="${TFA_PLAT}" SPD=none MBEDTLS_COMMON_MK=1 "${TFA_OPT[@]}")

	bl31_fetch || die "arm-trusted-firmware fetch failed"
	[ -z "${TFA_PV:-}" ] || opt+=(BUILD_STRING="${TFA_PV}")

	(
		# TF-A sets up its own flags. Host flags or a host CC break the build.
		unset CFLAGS CPPFLAGS CXXFLAGS LDFLAGS AS LD CC
		[ -z "${TFA_CC_FLAGS}" ] || export CC="${CROSS_COMPILE}gcc ${TFA_CC_FLAGS}"
		echo "Compiler: ${CC:-${CROSS_COMPILE}gcc}"
		banner "Build ARM Trusted Firmware"
		make -C "${TFA_SRC_DIR}" distclean >/dev/null &&
			make -C "${TFA_SRC_DIR}" clean_srecord "${opt[@]}" >/dev/null &&
			make -C "${TFA_SRC_DIR}" -j"$(jobs_count)" bl31 rcar_srecord "${opt[@]}"
	) || die "TF-A build failed"
	[ -f "${rel}/bl31.bin" ] || die "${rel}/bl31.bin was not produced"

	banner "Install BL31 artifacts"
	install -d "${TFA_OUTPUT_DIR}" || exit 1
	for f in bin elf srec; do
		case "${f}" in
			elf) install -m 644 "${rel}/bl31/bl31.elf" "${TFA_OUTPUT_DIR}/${BL31_NAME}.elf" ;;
			*)   install -m 644 "${rel}/bl31.${f}" "${TFA_OUTPUT_DIR}/${BL31_NAME}.${f}" ;;
		esac || exit 1
		echo "  ${BL31_NAME}.${f}"
	done
	ls -l "${TFA_OUTPUT_DIR}/${BL31_NAME}.bin"
}

bl31_clean() {
	if [ -d "${TFA_SRC_DIR}" ]; then
		echo "Cleaning ${TFA_SRC_DIR}"
		make -C "${TFA_SRC_DIR}" distclean >/dev/null 2>&1
	fi
	if [ -d "${TFA_OUTPUT_DIR}" ]; then
		echo "Removing ${TFA_OUTPUT_DIR}"
		rm -rf "${TFA_OUTPUT_DIR}"
	fi
	return 0
}

target_bl31() {
	echo "Source directory: ${TFA_SRC_DIR}"
	echo "Output directory: ${TFA_OUTPUT_DIR}"
	case "${1:-all}" in
		all)   bl31_build ;;
		fetch) bl31_fetch || die "arm-trusted-firmware fetch failed" ;;
		clean) bl31_clean ;;
		*)     die "bl31: unknown sub-command '$1' (one of: all fetch clean)" ;;
	esac
}
