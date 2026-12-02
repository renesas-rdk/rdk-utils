# shellcheck shell=bash
# LEGACY SHIM: runs local-build-scripts/build_ipl.sh unchanged. Replace with a native
# port of that script (and delete it) when the boot chain is ported.

target_ipl() {
	case "${1:-all}" in
		all|clean) rcar_legacy build_ipl.sh "${1:-all}" ;;
		*) die "ipl: unknown sub-command '$1' (one of: all clean)" ;;
	esac
}
