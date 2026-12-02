# shellcheck shell=bash
# The IPL burning package. It holds flash.bin from the uboot target, the flash
# writer, the PCIe firmware, the licences, and the tools from ipl/ that write
# them to the QSPI flash over the serial console, on Linux or Windows. This
# target only builds the package and writes nothing to a board.

ipl_package() {
	local out="${IPL_OUTPUT_DIR}" ipl="${BOARD_DIR}/ipl" flash="${UBOOT_OUTPUT_DIR}/flash.bin" f fw lic py pip size

	[ -f "${flash}" ] || die "${flash} was not produced"
	size="$(stat -c%s "${flash}")"
	[ "${size}" -le $((IPL_PCIE_FW_FLASH_OFFSET)) ] ||
		die "flash.bin is ${size} bytes and would overwrite the PCIe firmware at QSPI offset ${IPL_PCIE_FW_FLASH_OFFSET}"

	banner "Install the IPL package"
	fw="$(fetch_file "${PCIE_FW_URL}" "${PCIE_FW_SHA256}" rcar_gen4_pcie.bin)" || exit 1
	lic="$(fetch_file "${PCIE_FW_LIC_URL}" "${PCIE_FW_LIC_SHA256}" LICENCE.r8a779g_pcie_phy)" || exit 1
	py="$(fetch_file "${PYTHON_EMBED_URL}" "${PYTHON_EMBED_SHA256}")" || exit 1
	pip="$(fetch_file "${GET_PIP_URL}" "${GET_PIP_SHA256}" get-pip.py)" || exit 1

	install -d "${out}/License/u-boot_licenses" "${out}/python-embed-amd64" || exit 1
	for f in "${ipl}"/burning/*; do
		install -m 644 "${f}" "${out}/" || exit 1
	done
	chmod 755 "${out}/run.sh"
	install -m 644 "${flash}" "${out}/" || exit 1
	install -m 644 "${fw}" "${out}/rcar_gen4_pcie.bin" || exit 1

	install -m 644 "${ipl}/License/LICENSE.MIT" "${ipl}/License/LICENSE.BSD-3-Clause" "${out}/License/" &&
		install -m 644 "${lic}" "${out}/License/LICENCE.r8a779g_pcie_phy" &&
		install -m 644 "${UBOOT_SRC_DIR}/Licenses/README" "${out}/License/u-boot_licenses/" &&
		install -m 644 "${ipl}/License/generic_GPL-2.0-or-later" "${out}/License/u-boot_licenses/" || exit 1
	printf 'LICENSE: GPL-2.0-or-later\nPR: r0\nPV: %s\n' "${UBOOT_PV}" > "${out}/License/u-boot_licenses/recipeinfo"

	# run.bat installs pip and pyserial into the embedded Python, which needs
	# "import site" for that.
	unzip -qo "${py}" -d "${out}/python-embed-amd64" || die "cannot unpack ${py}"
	sed -i -e 's/.*import site/import site/' "${out}"/python-embed-amd64/*._pth
	install -m 644 "${pip}" "${out}/python-embed-amd64/get-pip.py" || exit 1

	ls -l "${out}/flash.bin" "${out}/rcar_gen4_pcie.bin"
	echo "IPL package: ${out}"
}

target_ipl() {
	echo "Output directory: ${IPL_OUTPUT_DIR}"
	case "${1:-all}" in
		all)
			command -v unzip >/dev/null 2>&1 || die "'unzip' not found: sudo apt install unzip"
			run_target uboot all || exit 1
			ipl_package
			;;
		# Remove only the package. 'uboot clean' cleans the U-Boot build.
		clean)
			if [ -d "${IPL_OUTPUT_DIR}" ]; then
				echo "Removing ${IPL_OUTPUT_DIR}"
				rm -rf "${IPL_OUTPUT_DIR:?}"
			fi
			;;
		*) die "ipl: unknown sub-command '$1' (one of: all clean)" ;;
	esac
}
