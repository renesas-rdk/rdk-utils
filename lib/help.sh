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
  --variant <name>   kernel variant to build, e.g. preempt-rt (or KERNEL_VARIANT=<name>).
                     verify and install take the variant of the deploy tree
  -j <n>             parallel make jobs (or JOBS=<n>, default: nproc)
  --menu             open the menu even with arguments
  --no-menu          never open the menu
  -h, --help         help

Every target: kernel, modules, deploy, all, clean, verify, install. Run
'./build.sh help <board>' for the targets, sub-commands and variants of a board.
Sources and output are in workspace/<board>/. WORKSPACE_ROOT=<dir> puts all
workspaces somewhere else, on a faster disk for example.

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
	printf '  %-10s   %s\n' "" "[--password <pw>|SSHPASS] [--wait <s>] [--check] [--restore [<time>]]"
	echo
	echo "  all runs:  ${ALL_TARGETS[*]}"
	m="$(targets_outside_all | paste -sd' ')"
	[ -z "${m}" ] || echo "  all leaves out: ${m}"
	m="$(module_names | tr '\n' ' ')"
	[ -z "${m}" ] || echo "  modules:   ${m}(one module: './build.sh ${BOARD} modules all <name>')"
	echo
	echo "Kernel variants (--variant):"
	printf '  %-12s %s\n' none "standard kernel, the default for a build. verify and install take the variant of the deploy tree"
	for v in "${VARIANTS[@]}"; do
		printf '  %-12s %s\n' "$(rec_field "${v}" 1)" "$(rec_field "${v}" 3)"
	done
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
        branch ${KERNEL_BRANCH:-none}, commit ${KERNEL_REV}
Paths:  workspace  ${WORKSPACE_DIR}
        kernel     ${KERNEL_DIR}
        deploy     ${DEPLOY_DIR}
EOF
}
