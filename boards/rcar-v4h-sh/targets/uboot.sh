# shellcheck shell=bash
# U-Boot flash.bin, which is SPL and U-Boot proper, at UBOOT_SRCREV with the
# patches, config fragments and default environment from patches/u-boot. This
# target only builds and writes nothing to the board.
#
# This target owns UBOOT_SRC_DIR. It uses only a new or empty directory, or a
# clone it marked as its own. A build checks out UBOOT_SRCREV and applies the
# patches, unless the tree was changed since the last time it did that. A
# changed tree is built as it is, with a note. Only 'uboot fetch' goes back to
# a clean checkout. A build with nothing changed since the last one is skipped.

UBOOT_PATCH_DIR="${BOARD_DIR}/patches/u-boot"
# Where CONFIG_ENV_SOURCE_FILE="sparrowhawk" finds the environment.
UBOOT_ENV_FILE=board/renesas/sparrowhawk/sparrowhawk.env
UBOOT_ARTIFACTS=(flash.bin u-boot.bin u-boot-elf.srec u-boot-initial-env)
UBOOT_MANAGED_KEY=rcar-utils.managed
UBOOT_BUILD_MARK=.rcar-utils-uboot-build
# In UBOOT_OUTPUT_DIR: what the artifacts there were built from.
UBOOT_BUILT_STAMP=.u-boot-built

uboot_make() {
	make -C "${UBOOT_SRC_DIR}" O="${UBOOT_BUILD_DIR}" ARCH=arm CROSS_COMPILE="${CROSS_COMPILE}" "$@"
}

is_inside() { case "$1/" in "$2/"*) return 0 ;; esac; return 1; }

# The three directories are emptied or reset, so refuse dangerous or
# overlapping ones.
uboot_check_dirs() {
	local d bad name
	for name in UBOOT_SRC_DIR UBOOT_BUILD_DIR UBOOT_OUTPUT_DIR; do
		d="${!name}"
		for bad in / "$(abspath "${HOME:-/}")" "${WORKSPACE_DIR}" "${BOARD_DIR}" "${RDK_ROOT}"; do
			[ "${d}" != "${bad}" ] || die "${name}=${d} is not allowed (/, \$HOME, WORKSPACE_DIR, the repository)"
		done
	done
	for name in "UBOOT_SRC_DIR UBOOT_BUILD_DIR" "UBOOT_SRC_DIR UBOOT_OUTPUT_DIR" "UBOOT_BUILD_DIR UBOOT_OUTPUT_DIR"; do
		set -- ${name}
		if is_inside "${!1}" "${!2}" || is_inside "${!2}" "${!1}"; then
			die "$1 and $2 must be separate directories (${!1}, ${!2})"
		fi
	done
}

# Report every missing build dependency at once.
uboot_check_tools() {
	local missing=() c
	for c in git make bison flex bc swig python3 python3-config srec_cat "${CROSS_COMPILE}gcc"; do
		command -v "${c}" >/dev/null 2>&1 || missing+=("${c}")
	done
	# The prefix maps need gcc >= 13.
	"${CROSS_COMPILE}gcc" -fcanon-prefix-map -E -x c /dev/null >/dev/null 2>&1 || missing+=("${CROSS_COMPILE}gcc>=13")
	python3 -c 'import elftools' 2>/dev/null || missing+=(python3-pyelftools)
	python3 -c 'import setuptools' 2>/dev/null || missing+=(python3-setuptools)
	[ -f /usr/include/gnutls/gnutls.h ] || missing+=(libgnutls28-dev)
	[ -f /usr/include/openssl/ssl.h ] || missing+=(libssl-dev)
	if [ "${#missing[@]}" -gt 0 ]; then
		echo "Error: missing U-Boot build dependencies: ${missing[*]}" >&2
		echo "       Install on Ubuntu 24.04: sudo apt install bison flex bc swig python3-dev \\" >&2
		echo "         python3-pyelftools python3-setuptools libgnutls28-dev libssl-dev srecord \\" >&2
		echo "         gcc-aarch64-linux-gnu" >&2
		exit 1
	fi
}

# Prints new for a missing or empty directory, managed for a clone of this
# target, and foreign for anything else.
uboot_src_state() {
	if [ ! -e "${UBOOT_SRC_DIR}" ] || { [ -d "${UBOOT_SRC_DIR}" ] && [ -z "$(ls -A "${UBOOT_SRC_DIR}")" ]; }; then
		echo new
	elif [ "$(git -C "${UBOOT_SRC_DIR}" config --local --get "${UBOOT_MANAGED_KEY}" 2>/dev/null)" = true ]; then
		echo managed
	else
		echo foreign
	fi
}

uboot_require_managed() {
	[ "$(uboot_src_state)" = managed ] ||
		die "${UBOOT_SRC_DIR} is not a U-Boot clone made by this target, which may reset it; move that directory away, or point UBOOT_SRC_DIR to a new or empty directory"
}

# The state of the work tree as one hash: HEAD and every file that git does
# not ignore, tracked or not. The patches add files that are not tracked. The
# build writes .scmversion, which U-Boot's .gitignore covers.
uboot_tree_state() {
	local idx="${UBOOT_SRC_DIR}/.git/rdk-index"
	cp "${UBOOT_SRC_DIR}/.git/index" "${idx}" 2>/dev/null
	{
		git -C "${UBOOT_SRC_DIR}" rev-parse HEAD
		GIT_INDEX_FILE="${idx}" git -C "${UBOOT_SRC_DIR}" add -A &&
			GIT_INDEX_FILE="${idx}" git -C "${UBOOT_SRC_DIR}" write-tree
	} 2>/dev/null | sha256sum | cut -d' ' -f1
	rm -f "${idx}"
}

# Everything outside the source tree that decides what a build produces.
uboot_inputs() {
	{
		echo "${UBOOT_SRCREV} ${UBOOT_DEFCONFIG} ${UBOOT_FRAGMENTS[*]} ${UBOOT_DEBUG_PREFIX} ${CROSS_COMPILE}"
		"${CROSS_COMPILE}gcc" --version | head -1
		cat "${UBOOT_PATCH_DIR}"/*
	} 2>/dev/null | sha256sum | cut -d' ' -f1
}

# Holds two lines, written after patching: the tree state and the inputs.
uboot_state_file() { echo "${UBOOT_SRC_DIR}/.git/rdk-state"; }

# Prints patched for the tree as this target left it with the current patches,
# modified for a tree the user changed since, and stale for anything else.
uboot_tree_kind() {
	local sf
	sf="$(uboot_state_file)"
	if [ "$(uboot_src_state)" != managed ] || [ ! -f "${sf}" ]; then
		echo stale
	elif [ "$(uboot_tree_state)" != "$(sed -n 1p "${sf}")" ]; then
		echo modified
	elif [ "$(uboot_inputs)" != "$(sed -n 2p "${sf}")" ]; then
		echo stale
	else
		echo patched
	fi
}

uboot_reset_tree() {
	uboot_require_managed
	rm -f "$(uboot_state_file)"
	git -C "${UBOOT_SRC_DIR}" checkout -q -f "${UBOOT_SRCREV}" || die "checkout ${UBOOT_SRCREV} failed"
	git -C "${UBOOT_SRC_DIR}" clean -qxfd || die "git clean failed"
}

# Make a clean checkout of UBOOT_SRCREV, shallow when the server allows it.
uboot_fetch() {
	case "$(uboot_src_state)" in
		new)
			echo "Creating ${UBOOT_SRC_DIR}"
			mkdir -p "${UBOOT_SRC_DIR}" && git -C "${UBOOT_SRC_DIR}" init -q &&
				git -C "${UBOOT_SRC_DIR}" config --local "${UBOOT_MANAGED_KEY}" true || die "cannot create ${UBOOT_SRC_DIR}"
			;;
		managed) echo "u-boot: using ${UBOOT_SRC_DIR}, resetting it to ${UBOOT_SRCREV}" ;;
		*) uboot_require_managed ;;
	esac
	if ! git -C "${UBOOT_SRC_DIR}" cat-file -e "${UBOOT_SRCREV}^{commit}" 2>/dev/null; then
		echo "Fetching ${UBOOT_SRCREV} from ${UBOOT_URL}"
		git -C "${UBOOT_SRC_DIR}" fetch -q --depth 1 "${UBOOT_URL}" "${UBOOT_SRCREV}" ||
			git -C "${UBOOT_SRC_DIR}" fetch -q --tags "${UBOOT_URL}" || die "fetch from ${UBOOT_URL} failed"
	fi
	uboot_reset_tree
}

# Check out UBOOT_SRCREV, apply the patches and the environment, and record
# the result, so later edits show as changes.
uboot_prepare() {
	local p

	uboot_fetch
	# Apply the patches as working-tree changes, in series order.
	while read -r p || [ -n "${p}" ]; do
		case "${p}" in ""|\#*) continue ;; esac
		git -C "${UBOOT_SRC_DIR}" apply "${UBOOT_PATCH_DIR}/${p}" || die "failed to apply ${p}"
		echo "  applied ${p}"
	done < "${UBOOT_PATCH_DIR}/series"
	install -m 644 "${UBOOT_PATCH_DIR}/sparrowhawk.env" "${UBOOT_SRC_DIR}/${UBOOT_ENV_FILE}" || exit 1
	echo "  env: ${UBOOT_PATCH_DIR}/sparrowhawk.env"
	{ uboot_tree_state; uboot_inputs; } > "$(uboot_state_file)"
}

uboot_build() {
	local frags=() f cc dir key

	uboot_check_tools
	case "$(uboot_tree_kind)" in
		modified) note_modified "u-boot" "changed since it was patched, built as it is, in ${UBOOT_SRC_DIR} ('uboot fetch' discards the changes)" ;;
		patched)  echo "u-boot: ${UBOOT_SRC_DIR} is at ${UBOOT_SRCREV} with the current patches" ;;
		*)        uboot_prepare ;;
	esac

	key="$(uboot_tree_state) $(uboot_inputs)"
	if [ "$(cat "${UBOOT_OUTPUT_DIR}/${UBOOT_BUILT_STAMP}" 2>/dev/null)" = "${key}" ]; then
		for f in "${UBOOT_ARTIFACTS[@]}"; do [ -f "${UBOOT_OUTPUT_DIR}/${f}" ] || key=""; done
		if [ -n "${key}" ]; then
			echo "u-boot: nothing changed since the last build, keeping ${UBOOT_OUTPUT_DIR} ('uboot clean' forces a build)"
			ls -l "${UBOOT_OUTPUT_DIR}/flash.bin"
			return 0
		fi
		key="$(uboot_tree_state) $(uboot_inputs)"
	fi

	# Start from a fresh build directory. Only a directory this target marked
	# as its own is removed.
	if [ -d "${UBOOT_BUILD_DIR}" ] && [ -n "$(ls -A "${UBOOT_BUILD_DIR}")" ]; then
		[ -f "${UBOOT_BUILD_DIR}/${UBOOT_BUILD_MARK}" ] ||
			die "${UBOOT_BUILD_DIR} is not empty and was not created by this target"
		rm -rf "${UBOOT_BUILD_DIR:?}"
	fi
	mkdir -p "${UBOOT_BUILD_DIR}" && touch "${UBOOT_BUILD_DIR}/${UBOOT_BUILD_MARK}" || exit 1

	for f in "${UBOOT_FRAGMENTS[@]}"; do frags+=("${UBOOT_PATCH_DIR}/${f}"); done
	(
		# U-Boot sets up its own flags.
		unset CFLAGS CPPFLAGS CXXFLAGS LDFLAGS GIT_DIR GIT_WORK_TREE
		uboot_make "${UBOOT_DEFCONFIG}" || die "${UBOOT_DEFCONFIG} failed"
		( cd "${UBOOT_BUILD_DIR}" && "${UBOOT_SRC_DIR}/scripts/kconfig/merge_config.sh" -m .config "${frags[@]}" ) ||
			die "merge_config.sh failed"
		uboot_make olddefconfig || die "olddefconfig failed"

		# An empty .scmversion keeps the version plain "2026.10".
		: > "${UBOOT_SRC_DIR}/.scmversion" && : > "${UBOOT_BUILD_DIR}/.scmversion" || exit 1
		# Prefix maps hide the build paths.
		cc="${CROSS_COMPILE}gcc -fcanon-prefix-map"
		for dir in "${UBOOT_SRC_DIR}" "${UBOOT_BUILD_DIR}"; do
			cc+=" -fmacro-prefix-map=${dir}=${UBOOT_DEBUG_PREFIX} -fdebug-prefix-map=${dir}=${UBOOT_DEBUG_PREFIX}"
		done
		banner "Build U-Boot"
		uboot_make CC="${cc}" -j"$(jobs_count)" all || die "U-Boot build failed"
		uboot_make CC="${cc}" u-boot-initial-env || die "u-boot-initial-env failed"
	) || exit 1

	banner "Install U-Boot artifacts"
	install -d "${UBOOT_OUTPUT_DIR}" || exit 1
	uboot_remove_artifacts
	for f in "${UBOOT_ARTIFACTS[@]}"; do
		[ -f "${UBOOT_BUILD_DIR}/${f}" ] || die "${UBOOT_BUILD_DIR}/${f} was not produced"
		install -m 644 "${UBOOT_BUILD_DIR}/${f}" "${UBOOT_OUTPUT_DIR}/${f}" || exit 1
		echo "  ${f}"
	done
	install -m 644 "${UBOOT_BUILD_DIR}/.config" "${UBOOT_OUTPUT_DIR}/u-boot.config" || exit 1
	echo "  u-boot.config"
	echo "${key}" > "${UBOOT_OUTPUT_DIR}/${UBOOT_BUILT_STAMP}"
	ls -l "${UBOOT_OUTPUT_DIR}/flash.bin"
}

uboot_remove_artifacts() {
	local f
	for f in "${UBOOT_ARTIFACTS[@]}" u-boot.config "${UBOOT_BUILT_STAMP}"; do
		rm -f "${UBOOT_OUTPUT_DIR:?}/${f}" || exit 1
	done
}

uboot_clean() {
	# The build is out of tree, so the source needs no cleaning. Only 'uboot
	# fetch' resets it.
	if [ -f "${UBOOT_BUILD_DIR}/${UBOOT_BUILD_MARK}" ]; then
		echo "Removing ${UBOOT_BUILD_DIR}"
		rm -rf "${UBOOT_BUILD_DIR:?}"
	elif [ -e "${UBOOT_BUILD_DIR}" ]; then
		echo "Leaving ${UBOOT_BUILD_DIR} untouched (not created by this target)"
	fi
	if [ -d "${UBOOT_OUTPUT_DIR}" ]; then
		echo "Removing the U-Boot artifacts from ${UBOOT_OUTPUT_DIR}"
		uboot_remove_artifacts
		rmdir --ignore-fail-on-non-empty "${UBOOT_OUTPUT_DIR}"
	fi
	return 0
}

target_uboot() {
	uboot_check_dirs
	echo "Source directory: ${UBOOT_SRC_DIR}"
	echo "Build directory:  ${UBOOT_BUILD_DIR}"
	echo "Output directory: ${UBOOT_OUTPUT_DIR}"
	case "${1:-all}" in
		all)   uboot_build ;;
		fetch) uboot_prepare ;;
		clean) uboot_clean ;;
		*)     die "uboot: unknown sub-command '$1' (one of: all fetch clean)" ;;
	esac
}
