# shellcheck shell=bash
# list and help, generated from boards/*/board.conf.

cmd_list() {
	local b
	for b in $(board_names); do
		printf '  %-22s %s\n' "${b}" "$(board_description "${b}")"
	done
}

usage() {
	cat <<EOF
Usage:
  ./build.sh <board> [target] [sub_command] [args...] [options]
  ./build.sh list                 boards
  ./build.sh doctor [board] [-y]  check the host tools; on a terminal, list the
                                  missing packages and ask before installing them
                                  (-y: install without asking)
  ./build.sh help [board]         this help, or the targets of one board
  ./build.sh                      interactive menu (on a terminal)

  <board> alone builds everything: './build.sh <board> all'.

Options:
  --variant <name>   kernel variant, e.g. preempt-rt (or KERNEL_VARIANT=<name>)
  -j <n>             parallel make jobs (or JOBS=<n>, default: nproc)
  --menu             open the menu even with arguments
  --no-menu          never open the menu
  -h, --help         help

Every target: kernel, modules, boot, deploy, all, clean, verify, install. Run
'./build.sh help <board>' for the targets, sub-commands and variants of a board.
Any variable of board.conf or of the path layout (WORKSPACE_DIR, KERNEL_DIR,
KERNEL_REV, ...) can be overridden from the environment.

Boards:
$(cmd_list)
EOF
}

# Help for the loaded board.
board_help() {
	local t v o m
	cat <<EOF
${BOARD}: ${DESCRIPTION}

Usage: ./build.sh ${BOARD} [target] [sub_command] [args...] [--variant <name>]

Targets (first sub-command is the default):
EOF
	for t in $(target_names); do
		printf '  %-10s %s\n' "${t}" "$(target_desc "${t}")"
		[ -z "$(target_subs "${t}")" ] || printf '  %-10s   sub: %s\n' "" "$(target_subs "${t}")"
	done
	printf '  %-10s %s\n' install "$(target_desc install)"
	printf '  %-10s   %s\n' "" "[--password <pw>|SSHPASS] [--port <n>] [--wait <s>] [--dry-run] [--check]"
	echo
	echo "  all runs:  ${ALL_TARGETS[*]}"
	[ "${#BOOT_TARGETS[@]}" = 0 ] || echo "  boot runs: ${BOOT_TARGETS[*]}"
	m="$(module_names | tr '\n' ' ')"
	[ -z "${m}" ] || echo "  modules:   ${m}(one module: './build.sh ${BOARD} modules all <name>')"
	echo
	echo "Kernel variants (--variant):"
	for v in "${VARIANTS[@]}"; do
		printf '  %-12s %s\n' "$(rec_field "${v}" 1)" "$(rec_field "${v}" 3)"
	done
	[ "${#VARIANTS[@]}" -gt 0 ] || echo "  (none)"
	if [ "${#OPTIONS[@]}" -gt 0 ]; then
		echo
		echo "Options (environment variables):"
		for o in "${OPTIONS[@]}"; do
			printf '  %-18s %s (default: %s; choices: %s)\n' "$(rec_field "${o}" 1)" \
				"$(rec_field "${o}" 2)" "$(rec_field "${o}" 3)" "$(rec_field "${o}" 4)"
		done
	fi
	cat <<EOF

Kernel: ${KERNEL_URL}
        branch ${KERNEL_BRANCH:-none}, commit ${KERNEL_REV:-branch tip}
Paths:  WORKSPACE_DIR=${WORKSPACE_DIR}
        KERNEL_DIR=${KERNEL_DIR}
        KERNEL_MODULES_OUTPUT_DIR=${KERNEL_MODULES_OUTPUT_DIR}
        DEPLOY_DIR=${DEPLOY_DIR}
EOF
}
