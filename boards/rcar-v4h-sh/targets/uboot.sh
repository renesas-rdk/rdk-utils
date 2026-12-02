# shellcheck shell=bash
# LEGACY SHIM: runs local-build-scripts/build_uboot.sh unchanged. Replace with a native
# port of that script (and delete it) when the boot chain is ported.

target_uboot() {
	case "${1:-all}" in
		all|fetch|clean) rcar_legacy build_uboot.sh "${1:-all}" ;;
		*) die "uboot: unknown sub-command '$1' (one of: all fetch clean)" ;;
	esac
}
