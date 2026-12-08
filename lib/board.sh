# shellcheck shell=bash
# Finds and loads boards. A board is boards/<board>/board.conf plus the path
# layout every board shares.

# Built-in targets, with their sub-commands and a default description. A board
# lists them in TARGETS like any other target. An empty field in its record
# takes the value from here.
declare -gA BUILTIN_TARGET_SUBS=(
	[kernel]="all menuconfig defconfig clean reset-src"
	[modules]="all clean reset-src"
	[deploy]="all clean"
	[all]=""
	[clean]=""
	[verify]=""
	[install]=""
)
declare -gA BUILTIN_TARGET_DESC=(
	[kernel]="Linux kernel: Image, device trees, in-tree modules"
	[modules]="Out-of-tree kernel modules"
	[deploy]="Collect everything built into workspace/<board>/deploy (rootfs layout)"
	[all]="Everything, in order, ending with deploy"
	[clean]="Run 'clean' on every target"
	[verify]="Check the deploy tree without a board (run before install)"
	[install]="Copy the deploy tree to a board over ssh: install <user@host> [--reboot], or --restore to undo"
)

board_names() {
	local f
	for f in "${RDK_ROOT}"/boards/*/board.conf; do
		[ -e "${f}" ] || continue
		basename "$(dirname "${f}")"
	done
}

board_exists() { [ -n "$1" ] && [ -f "${RDK_ROOT}/boards/$1/board.conf" ]; }

# Field <n> of a "a|b|c" record, counting from 1.
rec_field() {
	local IFS='|' f
	# shellcheck disable=SC2206
	f=($1)
	echo "${f[$(($2 - 1))]:-}"
}

# The words of an option value, sorted, on one line.
opt_words() { tr -s ' ' '\n' <<<"$1" | sed '/^$/d' | sort | paste -sd' '; }

# Load board <name>. Read board.conf, take the board options from the
# environment, set the path layout, then source boards/<name>/board.sh.
# Everything else in board.conf is fixed. The paths are fixed below
# WORKSPACE_ROOT, which is the one path the environment may set.
board_load() {
	local name="$1" v o c w
	local -A env_saved=()

	board_exists "${name}" || die "unknown board '${name}'. Boards: $(board_names | tr '\n' ' ')"
	BOARD="${name}"
	BOARD_DIR="${RDK_ROOT}/boards/${name}"

	for v in $(compgen -e); do env_saved["${v}"]="${!v}"; done

	# Defaults for the keys a board.conf may leave out.
	DESCRIPTION="${name}"
	ARCH=arm64
	CROSS_COMPILE=aarch64-linux-gnu-
	KERNEL_URL="" KERNEL_BRANCH="" KERNEL_REV=""
	DEFCONFIG="" KERNEL_CONFIG_FRAGMENT="" KERNEL_LOCALVERSION=""
	KERNEL_DTC_FLAGS="" KBUILD_BUILD_USER=ubuntu KBUILD_BUILD_HOST="${name}"
	TARGETS=() ALL_TARGETS=(kernel modules deploy)
	MODULES=() VARIANTS=() OPTIONS=() HOST_TOOLS=()
	DEPLOY_DTBS=() DEPLOY_STRIP=1

	# shellcheck disable=SC1090,SC1091
	source "${BOARD_DIR}/board.conf" || die "cannot read ${BOARD_DIR}/board.conf"
	# An option of OPTIONS comes from the environment, where the menu puts it.
	for o in "${OPTIONS[@]}"; do
		v="$(rec_field "${o}" 1)"
		[ -z "${env_saved[${v}]+x}" ] || printf -v "${v}" '%s' "${env_saved[${v}]}"
		# A choice of several words is the same in any order.
		c="$(rec_field "${o}" 4)"
		[ -z "${c}" ] || tr ',' '\n' <<<"${c}" | while IFS= read -r w; do opt_words "${w}"; done | grep -xF "$(opt_words "${!v}")" >/dev/null ||
			die "${v}='${!v}' is not a choice of board ${name}. Choices: ${c//,/, }"
	done

	[ "${#TARGETS[@]}" -gt 0 ] || TARGETS=("${ALL_TARGETS[@]}")

	WORKSPACE_ROOT="$(abspath "${WORKSPACE_ROOT:-${RDK_ROOT}/workspace}")"
	WORKSPACE_DIR="${WORKSPACE_ROOT}/${BOARD}"
	KERNEL_DIR="${WORKSPACE_DIR}/linux"
	KERNEL_MODULES_OUTPUT_DIR="${WORKSPACE_DIR}/kernel-modules"
	EXT_MODULES_SRC_DIR="${WORKSPACE_DIR}/ext-modules"
	DOWNLOAD_DIR="${WORKSPACE_DIR}/downloads"
	DEPLOY_DIR="${WORKSPACE_DIR}/deploy"
	export ARCH CROSS_COMPILE BOARD BOARD_DIR RDK_ROOT WORKSPACE_ROOT WORKSPACE_DIR \
		KERNEL_DIR KERNEL_MODULES_OUTPUT_DIR EXT_MODULES_SRC_DIR DOWNLOAD_DIR \
		DEPLOY_DIR

	variant_resolve || exit 1
	ccache_setup

	if [ -f "${BOARD_DIR}/board.sh" ]; then
		# shellcheck disable=SC1090,SC1091
		source "${BOARD_DIR}/board.sh" || die "cannot read ${BOARD_DIR}/board.sh"
	fi
}

# Description of board <name> without loading it into this shell.
board_description() {
	( DESCRIPTION="$1"
	  # shellcheck disable=SC1090,SC1091
	  source "${RDK_ROOT}/boards/$1/board.conf" >/dev/null 2>&1
	  echo "${DESCRIPTION}" )
}

# Is <target> one this board has?
board_has_target() {
	local t
	for t in "${TARGETS[@]}" all clean verify install; do
		[ "$(rec_field "${t}" 1)" = "$1" ] && return 0
	done
	return 1
}

target_names() {
	local t
	for t in "${TARGETS[@]}"; do rec_field "${t}" 1; done
	echo all
	echo clean
	echo verify
}

# The targets of the board that 'all' leaves out, such as the IPL.
targets_outside_all() {
	local t n
	for t in "${TARGETS[@]}"; do
		n="$(rec_field "${t}" 1)"
		case " ${ALL_TARGETS[*]} " in *" ${n} "*) ;; *) echo "${n}" ;; esac
	done
}

# Sub-commands of <target>. The first one is the default.
target_subs() {
	local t s
	for t in "${TARGETS[@]}"; do
		[ "$(rec_field "${t}" 1)" = "$1" ] || continue
		s="$(rec_field "${t}" 2)"
		[ -n "${s}" ] || s="${BUILTIN_TARGET_SUBS[$1]:-all}"
		echo "${s}"
		return
	done
	echo "${BUILTIN_TARGET_SUBS[$1]:-}"
}

target_desc() {
	local t d
	for t in "${TARGETS[@]}"; do
		[ "$(rec_field "${t}" 1)" = "$1" ] || continue
		d="$(rec_field "${t}" 3)"
		echo "${d:-${BUILTIN_TARGET_DESC[$1]:-}}"
		return
	done
	echo "${BUILTIN_TARGET_DESC[$1]:-}"
}

#-----------------------------------------------------------------------------
# Kernel variants
#-----------------------------------------------------------------------------
# A VARIANTS record is "<name>|<CONFIG_LOCALVERSION>|<description>". Its
# fragments are kernel-config/<name>.config, then
# boards/<board>/kernel-config/<name>.config.

variant_names() {
	local v
	for v in "${VARIANTS[@]}"; do rec_field "${v}" 1; done
}

variant_record() {
	local v
	for v in "${VARIANTS[@]}"; do
		[ "$(rec_field "${v}" 1)" = "$1" ] && { echo "${v}"; return 0; }
	done
	return 1
}

# Fragments of the current KERNEL_VARIANT, in merge order.
variant_fragments() {
	local f
	[ -n "${KERNEL_VARIANT:-}" ] || return 0
	for f in "${RDK_ROOT}/kernel-config/${KERNEL_VARIANT}.config" \
		 "${BOARD_DIR}/kernel-config/${KERNEL_VARIANT}.config"; do
		[ -f "${f}" ] && echo "${f}"
	done
}

# Check KERNEL_VARIANT, which comes from --variant or the environment, and set
# VARIANT_LOCALVERSION. "none" asks for the standard kernel by name.
# VARIANT_GIVEN tells verify and install whether the user named a variant:
# without one they take the variant of the deploy tree.
variant_resolve() {
	local rec
	VARIANT_LOCALVERSION=""
	VARIANT_GIVEN=0
	[ -z "${KERNEL_VARIANT:-}" ] || VARIANT_GIVEN=1
	[ "${KERNEL_VARIANT:-}" != none ] || KERNEL_VARIANT=""
	export KERNEL_VARIANT="${KERNEL_VARIANT:-}"
	[ -n "${KERNEL_VARIANT}" ] || return 0
	if ! rec="$(variant_record "${KERNEL_VARIANT}")"; then
		echo "Error: board ${BOARD} has no kernel variant '${KERNEL_VARIANT}'." >&2
		echo "       Variants: none $(variant_names | tr '\n' ' ')" >&2
		return 1
	fi
	if [ -z "$(variant_fragments)" ]; then
		echo "Error: no fragment for variant '${KERNEL_VARIANT}' (kernel-config/${KERNEL_VARIANT}.config)" >&2
		return 1
	fi
	VARIANT_LOCALVERSION="$(rec_field "${rec}" 2)"
}
