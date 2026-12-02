# shellcheck shell=bash
# LEGACY SHIM: runs local-build-scripts/build_initramfs.sh unchanged. Replace with a native
# port of that script (and delete it) when the boot chain is ported.

target_initramfs() {
	case "${1:-all}" in
		all|image|busybox|clean) rcar_legacy build_initramfs.sh "${1:-all}" ;;
		*) die "initramfs: unknown sub-command '$1' (one of: all image busybox clean)" ;;
	esac
}
