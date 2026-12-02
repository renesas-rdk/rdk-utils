# shellcheck shell=bash
# LEGACY SHIM: runs local-build-scripts/build_fitimage.sh unchanged. Replace
# with a native port of that script (and delete it) when the boot chain is
# ported.

target_fitimage() {
	case "${1:-all}" in
		# The kernel and modules targets run before boot in 'all', so assemble
		# the fitImage from that build ("image") instead of building it again.
		all|image) rcar_legacy build_fitimage.sh image ;;
		clean) rcar_legacy build_fitimage.sh clean ;;
		*) die "fitimage: unknown sub-command '$1' (one of: all clean)" ;;
	esac
}

# The board boots /boot/fitImage; the device trees go next to it, as
# scripts/rcar-deploy.sh installs them.
deploy_fitimage() {
	local dest="$1" dir="${FIT_OUTPUT_DIR:-${WORKSPACE_DIR}/fitimage}" f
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
