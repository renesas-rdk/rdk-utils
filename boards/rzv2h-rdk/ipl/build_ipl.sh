#!/bin/bash
#
# Build the IPL (BL2 + FIP with BL31/U-Boot) for the RZ/V2H RDK ver1/ver101
# from source.
# The RDK has no eMMC: BL2 is built for xSPI flash boot and SD (eSD) boot.
#
# Usage: build_ipl.sh -f "<OPTION ...>" [-F] <ver1|ver101> ...
#
# targets/ipl.sh runs this script. It passes the options of the IPL mode in
# -f, and in the environment WORK_DIR, OUT_DIR, the pins TFA_URL, TFA_REV,
# UBOOT_URL and UBOOT_REV of board.conf, CROSS_COMPILE and JOBS.
#
# Each run checks out U-Boot and TF-A and applies the patches in
# ../patches/u-boot/ and ../patches/trusted-firmware-a/. A tree in WORK_DIR
# with changes made after it was patched is built as it is, and the run says
# so. -F discards those changes and checks out and patches again.
#
# Options:
#   RZ_SRAM_REGION_ACCESS  TF-A ENABLE_SRAM_REGION_ACCESS_MCPU=1
#   RZ_REMOTEPROC          no effect on the IPL. The kernel overlay
#                          rzv2h-rdk-remoteproc.dtbo goes with it
#   RZ_CM33_COLDBOOT       TF-A ENABLE_RZV2H_CM33_BOOT=1 (xSPI: BL2 0x100000, FIP 0x280000)
#   RZ_CM33_FIRMWARE_LOAD  TF-A ENABLE_CM33_FIRMWARE_LOAD=1 (xSPI: CM33 FW 0x202000)
#   RZ_CA55_CPU_CLOCKUP    TF-A ENABLE_CA55_CLOCKUP=1. The kernel needs
#                          kernel/0001-*-CA55-OPPs-for-1.8GHz-PLL.patch
#
# Host requirements: git, make, gcc, objcopy, OpenSSL headers (libssl-dev,
# for fiptool), and an AArch64 cross toolchain.

set -euo pipefail

SCRIPT_DIR=$(cd "$(dirname "$0")" && pwd)
# <component>/series + patches, next to the module patches
PATCH_DIR=$(cd "${SCRIPT_DIR}/../patches" && pwd)

CROSS_COMPILE=${CROSS_COMPILE:-aarch64-linux-gnu-}
JOBS=${JOBS:-$(nproc)}
for v in WORK_DIR OUT_DIR TFA_URL TFA_REV UBOOT_URL UBOOT_REV; do
	[ -n "${!v:-}" ] || { echo "Error: ${v} is not set. Run './build.sh rzv2h-rdk ipl'" >&2; exit 1; }
done

# BL2 load address and S-record base addresses
BL2_BASE_ADDR=0x08103000
BL2_ADJUST_VMA=0x08101E00
FIP_ADJUST_VMA=0x0
# No eMMC on the RDK
BL2_BOOT_TARGET="spi esd"

FEATURES=
FLASH_WRITER=${SCRIPT_DIR}/flash-writer/Flash_Writer_SCIF_RZV2H_DEV_INTERNAL_MEMORY.mot
# Kernel patch needed with RZ_CA55_CPU_CLOCKUP (CA55 OPPs for 1.8GHz)
CLOCKUP_KERNEL_PATCH=${PATCH_DIR}/kernel/0001-arm64-dts-renesas-r9a09g057-CA55-OPPs-for-1.8GHz-PLL.patch

die() { echo "Error: $*" >&2; exit 1; }
log() { echo; echo "==> $*"; }
usage() { sed -n '2,/^$/s/^# \{0,1\}//p' "$0"; exit "${1:-0}"; }

# Map the options to TF-A make options
tfa_options() {
	local f opts=
	for f in ${FEATURES}; do
		case "${f}" in
		RZ_SRAM_REGION_ACCESS) opts+=" ENABLE_SRAM_REGION_ACCESS_MCPU=1" ;;
		RZ_CM33_COLDBOOT)      opts+=" ENABLE_RZV2H_CM33_BOOT=1" ;;
		RZ_CM33_FIRMWARE_LOAD) opts+=" ENABLE_CM33_FIRMWARE_LOAD=1" ;;
		RZ_CA55_CPU_CLOCKUP)   opts+=" ENABLE_CA55_CLOCKUP=1" ;;
		RZ_REMOTEPROC)         ;; # kernel only
		*) die "unknown option '${f}'" ;;
		esac
	done
	echo "${opts# }"
}

has_feature() { [[ " ${FEATURES} " == *" $1 "* ]]; }

# Reject the combinations the Multi-OS Package does not support
check_features() {
	local f
	if has_feature RZ_REMOTEPROC; then
		for f in RZ_CM33_COLDBOOT RZ_CM33_FIRMWARE_LOAD RZ_CA55_CPU_CLOCKUP; do
			has_feature "${f}" && die "RZ_REMOTEPROC cannot be used with ${f}"
		done
	fi
	if has_feature RZ_CM33_COLDBOOT; then
		for f in RZ_CM33_FIRMWARE_LOAD RZ_CA55_CPU_CLOCKUP; do
			has_feature "${f}" && die "RZ_CM33_COLDBOOT cannot be used with ${f}"
		done
	fi
	if has_feature RZ_CA55_CPU_CLOCKUP && [ ! -f "${CLOCKUP_KERNEL_PATCH}" ]; then
		die "RZ_CA55_CPU_CLOCKUP: kernel patch ${CLOCKUP_KERNEL_PATCH} not found"
	fi
	if has_feature RZ_CA55_CPU_CLOCKUP && ! has_feature RZ_CM33_FIRMWARE_LOAD; then
		echo "Warning: RZ_CA55_CPU_CLOCKUP is normally used with RZ_CM33_FIRMWARE_LOAD" >&2
	fi
	# CM33 cold boot and CM33 firmware load work from xSPI only
	if has_feature RZ_CM33_COLDBOOT || has_feature RZ_CM33_FIRMWARE_LOAD; then
		BL2_BOOT_TARGET="spi"
	fi
	return 0
}

# Clone once, then check out a clean tree at the given revision. Only that
# commit is fetched.
checkout() {
	local url=$1 rev=$2 dir=$3
	if [ ! -d "${dir}/.git" ]; then
		git init -q "${dir}"
		git -C "${dir}" remote add origin "${url}"
	fi
	if ! git -C "${dir}" cat-file -e "${rev}^{commit}" 2>/dev/null; then
		git -C "${dir}" fetch --depth 1 origin "${rev}"
	fi
	git -C "${dir}" checkout -q -f "${rev}"
	git -C "${dir}" clean -q -fdx
}

# Commit made on top of the patched tree; changes after it are local edits
BASELINE_MSG="build_ipl.sh: patches from series"

baseline() {
	git -C "$1" rev-list -1 --fixed-strings --grep="${BASELINE_MSG}" HEAD 2>/dev/null
}

# What a patched tree is made from: the pinned commit and the patch files
source_key() { echo "$2 $(cat "${PATCH_DIR}/$1"/* 2>/dev/null | sha256sum | cut -c1-16)"; }

# True when the pin or the patches changed since the tree in <dir> was patched.
# A tree from before the key was recorded only shows a changed pin.
source_outdated() {
	local comp=$1 rev=$2 dir=$3 base was
	base=$(baseline "${dir}")
	was=$(git -C "${dir}" log -1 --format=%b "${base}" | sed -n 's/^source: //p')
	if [ -n "${was}" ]; then
		[ "${was}" != "$(source_key "${comp}" "${rev}")" ]
	else
		[ "$(git -C "${dir}" rev-parse -q --verify "${base}^" 2>/dev/null)" != "${rev}" ]
	fi
}

HINT_FORCE="./build.sh rzv2h-rdk ipl force"

# Print the changes made to the tree after it was patched
local_changes() {
	local dir=$1 base changes
	[ -d "${dir}/.git" ] && git -C "${dir}" rev-parse -q --verify HEAD >/dev/null || return 0
	changes=$(git -C "${dir}" status --porcelain)
	base=$(baseline "${dir}")
	if [ -z "${base}" ]; then
		changes="(patched by an older build_ipl.sh: the series patches and local changes"$'\n'"cannot be told apart)"$'\n'"${changes}"
	elif [ "${base}" != "$(git -C "${dir}" rev-parse HEAD)" ]; then
		changes="$(git -C "${dir}" log --format='commit %h %s' "${base}..HEAD")"$'\n'"${changes}"
	fi
	echo "${changes}" | sed '/^$/d'
}

# A tree that an older version of this script patched has no baseline commit,
# so its changes cannot be told from the patches. Stop instead of deleting them.
check_local_changes() {
	local dir=$1 changes
	changes=$(local_changes "${dir}")
	[ -n "${changes}" ] || return 0
	if [ "${FORCE}" = 1 ]; then
		echo "Warning: ${dir}: discarding local changes" >&2
		return 0
	fi
	die "${dir} has changes that a new checkout would delete. Save them, then discard them with: ${HINT_FORCE}"
}

src_step() {
	if [ "${FORCE}" = 0 ] && [ -n "$(baseline "$2")" ] && [ -n "$(local_changes "$2")" ]; then
		echo "keep local changes"
	else
		echo "checkout ${1:0:12} and patch"
	fi
}

# <commit> of <dir> as: a237453e735d "<subject, at most 60 characters>"
head_line() {
	echo "$(git -C "$1" rev-parse --short=12 "$2") \"$(git -C "$1" log -1 --format=%s "$2" | cut -c1-60)\""
}

# Say which commit of a tree is built. HEAD of an unchanged tree is the
# baseline commit of this script, so name the pinned commit below it instead.
show_source() {
	local comp=$1 dir=$2 base branch
	base=$(baseline "${dir}")
	if [ -n "${base}" ] && [ "${base}" = "$(git -C "${dir}" rev-parse HEAD)" ]; then
		echo "Source: ipl ${comp}: $(head_line "${dir}" "${base}^") (pinned, patched)"
		return 0
	fi
	branch=$(git -C "${dir}" symbolic-ref -q --short HEAD 2>/dev/null || true)
	[ -n "${branch}" ] && branch="branch ${branch}" || branch="no branch"
	echo "Source: ipl ${comp}: $(head_line "${dir}" HEAD) (${branch})"
}

# Check out and patch a tree. A tree with local changes is built as it is.
prepare_tree() {
	local comp=$1 url=$2 rev=$3 dir=$4
	if [ "${FORCE}" = 0 ] && [ -n "$(baseline "${dir}")" ] && [ -n "$(local_changes "${dir}")" ]; then
		local old=""
		# The kept tree does not get a newer pin or patch of this repository
		! source_outdated "${comp}" "${rev}" "${dir}" ||
			old=", WITHOUT the pin or patches that changed since (to get them and discard yours: ${HINT_FORCE})"
		echo "Modified source: ipl ${comp}: $(local_changes "${dir}" | wc -l) local change(s), built as they are${old}, in ${dir}"
		[ -z "${RDK_NOTES:-}" ] || echo "ipl ${comp}: local changes${old} in ${dir}" >> "${RDK_NOTES}"
		KEPT="${KEPT:+${KEPT}, }${comp}"
		show_source "${comp}" "${dir}"
		return 0
	fi
	check_local_changes "${dir}"
	checkout "${url}" "${rev}" "${dir}"
	apply_series "${comp}" "${dir}"
	git -C "${dir}" add -A
	git -C "${dir}" -c user.name=build_ipl -c user.email=build_ipl@localhost \
		-c commit.gpgsign=false commit -q --allow-empty -m "${BASELINE_MSG}" \
		-m "source: $(source_key "${comp}" "${rev}")"
	show_source "${comp}" "${dir}"
}

# Apply the patches listed in patches/<component>/series, in order
apply_series() {
	local comp=$1 dir=$2 p
	while read -r p; do
		case "${p}" in ''|'#'*) continue ;; esac
		echo "  apply ${comp}/${p}"
		git -C "${dir}" apply --whitespace=nowarn "${PATCH_DIR}/${comp}/${p}"
	done < "${PATCH_DIR}/${comp}/series"
}

# Print a space-separated list as Markdown code spans, or "none"
md_list() {
	local w r=
	for w in $1; do r+="${r:+, }\`${w}\`"; done
	echo "${r:-none}"
}

# Write the build configuration and flash layout next to the IPL files
# (Markdown)
write_info() {
	local out=$1 machine=$2 tfa_board=$3 tfa_opts=$4
	local spi_bl2=0 spi_fip=60000 t
	if has_feature RZ_CM33_COLDBOOT; then
		spi_bl2=100000
		spi_fip=280000
	fi
	{
		echo "# IPL for ${machine}"
		echo
		echo "| Item | Value |"
		echo "|---|---|"
		echo "| Board | \`${machine}\` |"
		echo "| TF-A \`BOARD\` | \`${tfa_board}\` |"
		echo "| Options | $(md_list "${FEATURES}") |"
		echo "| TF-A options | $(md_list "${tfa_opts}") |"
		echo "| TF-A | \`${TFA_REV}\` |"
		echo "| U-Boot | \`${UBOOT_REV}\` (\`${machine}_defconfig\`) |"
		if [ -n "${KEPT}" ]; then
			echo "| Sources | **local changes in ${KEPT}: work tree as is, differs from the patches** |"
		else
			echo "| Sources | release commits + \`series\` patches |"
		fi
		echo "| Built | $(date '+%Y-%m-%d %H:%M') |"
		echo
		echo "## xSPI flash boot"
		echo
		echo "Flash Writer \`XLS2\`, addresses in hex:"
		echo
		echo "| File | Program Top Address | Qspi Save Address |"
		echo "|---|---|---|"
		echo "| \`bl2_bp_spi-${machine}.srec\` | \`8101E00\` | \`${spi_bl2}\` |"
		echo "| \`fip-${machine}.srec\` | \`0\` | \`${spi_fip}\` |"
		if has_feature RZ_CM33_FIRMWARE_LOAD; then
			echo "| CM33 firmware (S-record) | \`0\` | \`202000\` |"
		fi
		if has_feature RZ_CM33_COLDBOOT; then
			echo
			echo "CM33 firmware: build and write it with the CM33 FSP project"
			echo "(Multi-OS Package Quick Start Guide, chapter 6.3)."
		fi
		if [[ " ${BL2_BOOT_TARGET} " == *" esd "* ]]; then
			echo
			echo "## SD boot"
			echo
			echo "Raw writes; keep the partition table in sector 0:"
			echo
			echo "\`\`\`sh"
			echo "dd if=bl2_bp_esd-${machine}.bin of=/dev/sdX bs=512 skip=1 seek=1 conv=notrunc"
			echo "dd if=fip-${machine}.bin        of=/dev/sdX bs=512 seek=768 conv=notrunc"
			echo "\`\`\`"
		fi
		echo
		echo "## boot/uEnv.txt"
		echo
		if has_feature RZ_REMOTEPROC; then
			echo "Set \`enable_overlay_remoteproc=1\` (remoteproc DT overlay)."
		elif has_feature RZ_SRAM_REGION_ACCESS; then
			echo "\`enable_overlay_remoteproc=1\` (remoteproc DT overlay) is optional. With it,"
			echo "Linux attaches to the cores that U-Boot started."
		else
			echo "Do **not** set \`enable_overlay_remoteproc\` (remoteproc DT overlay). Without"
			echo "\`RZ_SRAM_REGION_ACCESS\` the remoteproc driver cannot access the MCPU SRAM."
		fi
		if has_feature RZ_CA55_CPU_CLOCKUP; then
			echo
			echo "## Kernel"
			echo
			echo "**Required:** CA55 runs at 1.8GHz. The kernel needs"
			echo "\`$(basename "${CLOCKUP_KERNEL_PATCH}")\` (in this directory), or cpufreq uses the"
			echo "OPPs of 1.7GHz. \`IPL_MODE=ca55-1.8ghz ./build.sh rzv2h-rdk\` applies it."
		fi
		echo
		echo "## Files"
		echo
		echo "| File | Use |"
		echo "|---|---|"
		for t in ${BL2_BOOT_TARGET}; do
			echo "| \`bl2_bp_${t}-${machine}.srec\` / \`.bin\` | BL2, $([ "${t}" = spi ] && echo "xSPI flash boot" || echo "SD boot") |"
		done
		echo "| \`fip-${machine}.srec\` / \`.bin\` | BL31 + U-Boot |"
		[ -f "${FLASH_WRITER}" ] && echo "| \`$(basename "${FLASH_WRITER}")\` | Flash Writer |"
		has_feature RZ_CA55_CPU_CLOCKUP && \
			echo "| \`$(basename "${CLOCKUP_KERNEL_PATCH}")\` | kernel patch, CA55 OPPs for 1.8GHz |"
		return 0
	} > "${out}/ipl-info.md"
}

build_board() {
	local ver=$1 tfa_board machine tfa_opts
	case "${ver}" in
	ver1)   tfa_board=rdk_1 ;;
	ver101) tfa_board=rdk_101 ;;
	*) die "unknown board '${ver}' (use ver1 or ver101)" ;;
	esac
	machine=rzv2h-rdk-${ver}
	tfa_opts=$(tfa_options)

	local src=${WORK_DIR}/${machine}
	local tfa=${src}/trusted-firmware-a uboot=${src}/u-boot
	local out=${OUT_DIR}/${machine}
	mkdir -p "${src}"

	KEPT=""
	log "[${machine}] Options: ${FEATURES}"
	echo "  TF-A options: ${tfa_opts:-none}"

	log "[${machine}] U-Boot: $(src_step "${UBOOT_REV}" "${uboot}")"
	prepare_tree u-boot "${UBOOT_URL}" "${UBOOT_REV}" "${uboot}"

	log "[${machine}] TF-A: $(src_step "${TFA_REV}" "${tfa}")"
	prepare_tree trusted-firmware-a "${TFA_URL}" "${TFA_REV}" "${tfa}"

	# The sources are ready, so the previous output can be replaced now
	rm -rf "${out}" && mkdir -p "${out}"

	log "[${machine}] U-Boot: build ${machine}_defconfig"
	make -C "${uboot}" CROSS_COMPILE="${CROSS_COMPILE}" O=build "${machine}_defconfig"
	make -C "${uboot}" CROSS_COMPILE="${CROSS_COMPILE}" O=build -j"${JOBS}" u-boot.bin

	# TF-A does not rebuild when only the make options change
	rm -rf "${tfa}/build"

	log "[${machine}] TF-A: build BOARD=${tfa_board} (bl2, fip)"
	# shellcheck disable=SC2086
	make -C "${tfa}" CROSS_COMPILE="${CROSS_COMPILE}" HOSTCC=gcc E=0 -j"${JOBS}" \
		PLAT=v2h BOARD="${tfa_board}" ${tfa_opts} \
		BL33="${uboot}/build/u-boot.bin" bl2 fip

	log "[${machine}] bptool"
	make -C "${tfa}/tools/renesas/rz_boot_param" HOSTCC=gcc

	log "[${machine}] Pack IPL"
	local rel=${tfa}/build/v2h/release t
	for t in ${BL2_BOOT_TARGET}; do
		"${tfa}/tools/renesas/bptool" "${rel}/bl2.bin" "${out}/bp_${t}.bin" "${BL2_BASE_ADDR}" "${t}"
		cat "${out}/bp_${t}.bin" "${rel}/bl2.bin" > "${out}/bl2_bp_${t}-${machine}.bin"
		rm -f "${out}/bp_${t}.bin"
		objcopy -I binary -O srec --adjust-vma="${BL2_ADJUST_VMA}" --srec-forceS3 \
			"${out}/bl2_bp_${t}-${machine}.bin" "${out}/bl2_bp_${t}-${machine}.srec"
	done
	cp "${rel}/fip.bin" "${out}/fip-${machine}.bin"
	objcopy -I binary -O srec --adjust-vma="${FIP_ADJUST_VMA}" --srec-forceS3 \
		"${out}/fip-${machine}.bin" "${out}/fip-${machine}.srec"

	[ -f "${FLASH_WRITER}" ] && cp "${FLASH_WRITER}" "${out}/"
	has_feature RZ_CA55_CPU_CLOCKUP && cp "${CLOCKUP_KERNEL_PATCH}" "${out}/"
	echo "${FEATURES}" > "${out}/features.txt"
	write_info "${out}" "${machine}" "${tfa_board}" "${tfa_opts}"

	log "[${machine}] Done: ${out}"
	ls -l "${out}"
	echo; cat "${out}/ipl-info.md"
}

FORCE=0
KEPT=""
while getopts "f:Fh" opt; do
	case "${opt}" in
	f) FEATURES=$(echo "${OPTARG}" | xargs) ;;
	F) FORCE=1 ;;
	h) usage 0 ;;
	*) usage 1 ;;
	esac
done
shift $((OPTIND - 1))

[ $# -ge 1 ] || usage 1
[ -n "${FEATURES}" ] || die "no options: pass -f"
command -v "${CROSS_COMPILE}gcc" >/dev/null || die "${CROSS_COMPILE}gcc not found"
tfa_options >/dev/null   # validate the option names early
check_features

for b in "$@"; do
	build_board "${b}"
done
