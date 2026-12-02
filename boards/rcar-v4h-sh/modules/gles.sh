# shellcheck shell=bash
# pvrsrvkm: PowerVR GPU kernel module, plus the GPU firmware of the same release.
#
# Released as a tarball, not a git repository, so the source is pinned by its
# sha256sum. Both tarballs come from one rcar-gfx revision, because the module
# and the firmware must match.
GLES_REVISION="${GLES_REVISION:-a1c4f4a0ca8516c9475c80e9657f617d100c94b2}"
MOD_SRC=tar
MOD_URL="https://github.com/rcar-community/rcar-gfx/raw/${GLES_REVISION}/gfxdrv/GSX_KM_V4H_SparrowHawk.tar.bz2"
MOD_SHA256=92a2be149a900f06b94aecc12e4ec768eec2a231c31c0f5719245d4cc75fedf2
MOD_BUILD_DIR=rogue_km/build/linux/r8a779g_linux
MOD_KO=rogue_km/pvrsrvkm.ko
GLES_FW_URL="https://github.com/rcar-community/rcar-gfx/raw/${GLES_REVISION}/opengl/r8a779g3_linux_gsx_binaries_gles.tar.bz2"
GLES_FW_SHA256=d1ca1d4c7504c89940c053bb64396eecc78179bcb0da7f64fc6d8f949c457980

# PowerVR build configuration. The DDK makefile defaults to
# WINDOW_SYSTEM=nullws_drm, so these are set explicitly.
export PVR_BUILD_DIR="r8a779g_linux"
export RGX_BVNC="30.3.408.101"
export WINDOW_SYSTEM="lws-generic"
export DISPLAY_CONTROLLER=""
export PDUMP="0"

# Extract the GPU firmware from <tarball> into <tmp>, echoing its directory.
gles_extract_firmware() {
	local tarball="$1" tmp="$2" fwdir
	for fwdir in rogue/usr/lib/firmware rogue/lib/firmware; do
		# A missing member is expected for the layout that is not used.
		if tar xf "${tarball}" -C "${tmp}" "${fwdir}/rgx.fw.${RGX_BVNC}" 2>/dev/null; then
			tar xf "${tarball}" -C "${tmp}" "${fwdir}/rgx.sh.${RGX_BVNC}" 2>/dev/null
			echo "${tmp}/${fwdir}"
			return 0
		fi
	done
	return 1
}

mod_install_extra() {
	local dest="$1" fwtar fwtmp fwsrc name rc=0

	# Auto load pvrsrvkm so that the GPU driver is available for GLES
	# applications without having to modprobe it manually.
	install -d "${dest}/usr/lib/modules-load.d" || return 1
	echo "pvrsrvkm" > "${dest}/usr/lib/modules-load.d/pvrsrvkm.conf"
	echo "  usr/lib/modules-load.d/pvrsrvkm.conf"

	# pvrsrvkm refuses to initialise unless the GPU firmware comes from the
	# same DDK release. It checks the firmware header and stops with
	# "KM and FW version mismatch".
	fwtar="$(fetch_file "${GLES_FW_URL}" "${GLES_FW_SHA256}")" || return 1
	fwtmp="$(mktemp -d)" || return 1
	if fwsrc="$(gles_extract_firmware "${fwtar}" "${fwtmp}")"; then
		for name in "rgx.fw.${RGX_BVNC}" "rgx.sh.${RGX_BVNC}"; do
			[ -f "${fwsrc}/${name}" ] || continue
			install -Dm 644 "${fwsrc}/${name}" "${dest}/usr/lib/firmware/${name}" || rc=1
			echo "  usr/lib/firmware/${name}"
		done
	else
		echo "Error: no rgx.fw.${RGX_BVNC} in ${fwtar}" >&2
		rc=1
	fi
	rm -rf "${fwtmp}"
	[ -f "${dest}/usr/lib/firmware/rgx.fw.${RGX_BVNC}" ] || rc=1
	return "${rc}"
}
