# shellcheck shell=bash
# TF-A BL31 (bl31-sparrow-hawk.{bin,elf,srec}), loaded by every FIT configuration.

bl31_fetch() {
	if [ ! -d "${TFA_SRC_DIR}/.git" ]; then
		echo "Cloning ${TFA_URL} -> ${TFA_SRC_DIR}"
		mkdir -p "$(dirname "${TFA_SRC_DIR}")" || return 1
		git clone -q "${TFA_URL}" "${TFA_SRC_DIR}" || return 1
	fi
	if ! git -C "${TFA_SRC_DIR}" cat-file -e "${TFA_SRCREV}^{commit}" 2>/dev/null; then
		git -C "${TFA_SRC_DIR}" fetch -q --all --tags || return 1
	fi
	echo "Checking out arm-trusted-firmware at ${TFA_SRCREV}"
	git -C "${TFA_SRC_DIR}" checkout -q -f "${TFA_SRCREV}" &&
		git -C "${TFA_SRC_DIR}" clean -qxfd
}

bl31_build() {
	local rel="${TFA_SRC_DIR}/build/${TFA_PLAT}/release" f
	local opt=(PLAT="${TFA_PLAT}" SPD=none MBEDTLS_COMMON_MK=1 "${TFA_OPT[@]}")

	# Only re-fetch when missing or on another revision.
	if [ "$(git -C "${TFA_SRC_DIR}" rev-parse HEAD 2>/dev/null)" = "${TFA_SRCREV}" ]; then
		echo "arm-trusted-firmware: already at ${TFA_SRCREV}"
	else
		bl31_fetch || die "arm-trusted-firmware fetch failed"
	fi

	(
		# TF-A sets up its own flags; host flags or a host CC break the build.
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
