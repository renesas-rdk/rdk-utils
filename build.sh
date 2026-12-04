#!/usr/bin/env bash
#
# The single entry point. It builds the kernel, the out-of-tree modules and the
# boot chain of a board described in boards/<board>/. It runs from any directory.
#
#   ./build.sh <board> [target] [sub_command] [args...] [--variant <name>]
#   ./build.sh <board> verify | install <user@host> [--reboot] ...
#   ./build.sh list | doctor [board] [-y] | help [board]
#
set -uo pipefail

RDK_ROOT="$(cd "$(dirname "$(readlink -f "${BASH_SOURCE[0]}")")" && pwd)"

for _lib in common board kernel modules deploy verify install targets help doctor menu; do
	# shellcheck disable=SC1090
	source "${RDK_ROOT}/lib/${_lib}.sh"
done
unset _lib

menu_mode=auto
args=()
while [ $# -gt 0 ]; do
	case "$1" in
		--variant)   [ $# -ge 2 ] || die "--variant needs a name"; export KERNEL_VARIANT="$2"; shift ;;
		--variant=*) export KERNEL_VARIANT="${1#*=}" ;;
		-j)          [ $# -ge 2 ] || die "-j needs a number"; export JOBS="$2"; shift ;;
		-j*)         export JOBS="${1#-j}" ;;
		--menu)      menu_mode=yes ;;
		--no-menu)   menu_mode=no ;;
		-y|--yes)    export ASSUME_YES=1 ;;
		-h|--help)   args=(help "${args[@]}") ;;
		--)          shift; args+=("$@"); break ;;
		# After <board> <target>, the other options belong to the target, as for install.
		-*)          [ "${#args[@]}" -ge 2 ] || die "unknown option '$1' (see ./build.sh help)"; args+=("$1") ;;
		*)           args+=("$1") ;;
	esac
	shift
done
set -- "${args[@]}"
case "${JOBS:-1}" in
	""|0*|*[!0-9]*) die "the number of jobs must be a number above 0, not '${JOBS}'" ;;
esac

# The menu opens only on request, or without arguments on a terminal, so a
# build started from a script or CI never waits for input.
if [ "${menu_mode}" = yes ] || { [ "${menu_mode}" = auto ] && [ $# = 0 ] && [ -t 0 ] && [ -t 1 ]; }; then
	menu_run
fi

case "${1:-}" in
	"")
		usage
		exit 2
		;;
	list)
		[ $# = 1 ] || die "list takes no argument"
		cmd_list
		;;
	doctor)
		[ $# -le 2 ] || die "doctor takes one board at most"
		doctor_ensure "${2:-}"
		;;
	help)
		if [ -n "${2:-}" ]; then
			board_load "$2"
			board_help
		else
			usage
		fi
		;;
	*)
		board_exists "$1" || { echo "Error: unknown board or command '$1'" >&2; echo >&2; usage >&2; exit 2; }
		board_load "$1"
		target="${2:-all}"
		if [ "${target}" = help ]; then
			board_help
			exit 0
		fi
		shift 2 || shift
		# A wrong target is reported as such, not as a busy workspace.
		board_has_target "${target}" || run_target "${target}"
		# Two builds in one workspace corrupt each other's object files.
		case "${target}" in
			verify | install) ;;
			*)
				if command -v flock >/dev/null 2>&1; then
					mkdir -p "${WORKSPACE_DIR}" || exit 1
					exec 9> "${WORKSPACE_DIR}/.lock"
					flock -n 9 || die "another build.sh is already running for ${BOARD} (${WORKSPACE_DIR}); wait for it to finish"
				fi
				;;
		esac
		run_target "${target}" "$@"
		;;
esac
