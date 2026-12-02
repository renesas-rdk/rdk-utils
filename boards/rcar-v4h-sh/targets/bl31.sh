# shellcheck shell=bash
# LEGACY SHIM: runs local-build-scripts/build_bl31.sh unchanged. Replace with a native
# port of that script (and delete it) when the boot chain is ported.

target_bl31() {
	case "${1:-all}" in
		all|fetch|clean) rcar_legacy build_bl31.sh "${1:-all}" ;;
		*) die "bl31: unknown sub-command '$1' (one of: all fetch clean)" ;;
	esac
}
