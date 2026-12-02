# shellcheck shell=bash
# The 'modules' target builds the out-of-tree kernel modules. Each module has
# one file, boards/<board>/modules/<name>.sh. The modules build against
# KERNEL_DIR and install next to the in-tree modules.
# docs/board-reference.md lists the keys and hooks of a module file.

# Fail unless the kernel tree is built far enough to link modules against it.
mod_require_kernel() {
	local had
	if [ ! -f "${KERNEL_DIR}/Module.symvers" ]; then
		echo "Error: ${KERNEL_DIR}/Module.symvers not found." >&2
		echo "       Out-of-tree modules link against the kernel build, so build it" >&2
		echo "       first: ./build.sh ${BOARD} kernel" >&2
		exit 1
	fi
	if [ -f "${KERNEL_DIR}/${KCONFIG_INPUTS}" ]; then
		had="$(kernel_configured_variant)"
		if [ "${had}" != "${KERNEL_VARIANT:-}" ]; then
			echo "Error: ${KERNEL_DIR} is configured for variant '${had:-none}'," >&2
			echo "       not '${KERNEL_VARIANT:-none}'. Build that kernel first:" >&2
			echo "       ./build.sh ${BOARD} kernel${KERNEL_VARIANT:+ --variant ${KERNEL_VARIANT}}" >&2
			exit 1
		fi
	fi
}

module_names() {
	local f
	if [ "${#MODULES[@]}" -gt 0 ]; then
		printf '%s\n' "${MODULES[@]}"
		return
	fi
	for f in "${BOARD_DIR}"/modules/*.sh; do
		[ -e "${f}" ] && basename "${f}" .sh
	done
}

# Reset the per-module keys before a module file is sourced.
mod_defaults() {
	MOD_SRC="" MOD_URL="" MOD_REV="" MOD_SHA256=""
	MOD_BUILD_DIR="." MOD_KO="" MOD_INSTALL_DIR="extra"
	MOD_PATCH_DIR="${BOARD_DIR}/patches/${MOD_NAME}" MOD_PATCH_ROOT="." MOD_PATCH_STRIP=1
	MOD_DEPENDS=() MOD_MAKE_ARGS=() MOD_JOBS="$(jobs_count)"
	MOD_MAKE_INSTALL=0 MOD_EXPORT_SYMVERS=0
	MOD_SRC_DIR="${EXT_MODULES_SRC_DIR}/${MOD_NAME}"
}

# The stamp is written after patching, so the next run repeats a failed patch.
mod_stamp() {
	case "${MOD_SRC}" in
		git) echo "${MOD_SRC_DIR}/.git/rdk-patched" ;;
		tar) echo "${MOD_SRC_DIR}/.srcrev" ;;
	esac
}

mod_pin() { [ "${MOD_SRC}" = git ] && echo "${MOD_REV}" || echo "${MOD_SHA256}"; }

# The tracked files of a git module as one hash, to notice later edits.
mod_tree_state() { git -C "${MOD_SRC_DIR}" diff HEAD 2>/dev/null | sha256sum | cut -d' ' -f1; }

# A git module also counts as fetched with the user's commits on top of the pin.
mod_is_fetched() {
	local pin
	pin="$(mod_pin)"
	[ -n "${pin}" ] && [ "$(cat "$(mod_stamp)" 2>/dev/null)" = "${pin}" ] || return 1
	[ "${MOD_SRC}" != git ] || [ "$(git -C "${MOD_SRC_DIR}" rev-parse HEAD 2>/dev/null)" = "${pin}" ] ||
		git_is_ahead "${MOD_SRC_DIR}" "${pin}"
}

# Check out or extract the pinned source and patch it. Module sources belong
# to this tool, and every fetch resets them.
mod_fetch() {
	local tarball

	case "${MOD_SRC}" in
		git)
			[ -n "${MOD_URL}" ] && [ -n "${MOD_REV}" ] || die "${MOD_NAME}: MOD_URL and MOD_REV are required"
			if [ ! -d "${MOD_SRC_DIR}/.git" ]; then
				echo "Cloning ${MOD_URL} -> ${MOD_SRC_DIR}"
				mkdir -p "${MOD_SRC_DIR}" || exit 1
				if [ "${GIT_SHALLOW:-1}" = 1 ]; then
					git init -q "${MOD_SRC_DIR}" && git -C "${MOD_SRC_DIR}" remote add origin "${MOD_URL}" || exit 1
				else
					rmdir "${MOD_SRC_DIR}" && git clone -q --no-checkout "${MOD_URL}" "${MOD_SRC_DIR}" || exit 1
				fi
			fi
			git_fetch_rev "${MOD_SRC_DIR}" "${MOD_REV}" || exit 1
			rm -f "$(mod_stamp)"
			echo "Checking out ${MOD_NAME} at ${MOD_REV}"
			git -C "${MOD_SRC_DIR}" checkout -q -f "${MOD_REV}" || exit 1
			git -C "${MOD_SRC_DIR}" clean -qxfd || exit 1
			;;
		tar)
			[ -n "${MOD_URL}" ] && [ -n "${MOD_SHA256}" ] || die "${MOD_NAME}: MOD_URL and MOD_SHA256 are required"
			tarball="$(fetch_file "${MOD_URL}" "${MOD_SHA256}")" || exit 1
			echo "Extracting ${MOD_NAME}"
			rm -rf "${MOD_SRC_DIR}"
			mkdir -p "${MOD_SRC_DIR}" || exit 1
			tar xf "${tarball}" -C "${MOD_SRC_DIR}" || exit 1
			;;
		*) die "${MOD_NAME}: MOD_SRC must be git or tar" ;;
	esac
	apply_series "${MOD_PATCH_DIR}" "${MOD_SRC_DIR}/${MOD_PATCH_ROOT}" "${MOD_PATCH_STRIP}" || exit 1
	[ "${MOD_SRC}" != git ] || mod_tree_state > "$(mod_stamp).state"
	mod_pin > "$(mod_stamp)"
}

# Fetch only when the source is missing or not at the pin. A tree that is
# already patched stays as it is.
mod_ensure_src() {
	local n=0 what=""
	if mod_is_fetched; then
		echo "${MOD_NAME}: already at $(mod_pin)"
		# Only a git module shows what the user changed after the patches.
		if [ "${MOD_SRC}" = git ]; then
			! git_is_ahead "${MOD_SRC_DIR}" "${MOD_REV}" ||
				n="$(git -C "${MOD_SRC_DIR}" rev-list --count "${MOD_REV}..HEAD")"
			[ "${n}" = 0 ] || what="${n} local commit(s)"
			if [ -f "$(mod_stamp).state" ] && [ "$(mod_tree_state)" != "$(cat "$(mod_stamp).state")" ]; then
				what+="${what:+, }changed files"
			fi
			[ -z "${what}" ] || note_modified "module ${MOD_NAME}" "${what} in ${MOD_SRC_DIR}"
		fi
	else
		mod_fetch
	fi
	if declare -F mod_post_fetch >/dev/null; then
		mod_post_fetch || die "${MOD_NAME}: mod_post_fetch failed"
	fi
}

mod_make() {
	# Several vendor makefiles pick up the host CFLAGS and fail on them.
	# Use cd instead of make -C, because vendor makefiles use M=$(PWD).
	( unset CFLAGS CPPFLAGS CXXFLAGS
	  cd "${MOD_SRC_DIR}/${MOD_BUILD_DIR}" && make "$@" )
}

mod_build() {
	local dep dir="${MOD_SRC_DIR}/${MOD_BUILD_DIR}"

	mod_require_kernel
	for dep in "${MOD_DEPENDS[@]}"; do
		[ -f "${KERNEL_DIR}/include/${dep}.symvers" ] ||
			die "${MOD_NAME} links against ${dep}, which is not built: ./build.sh ${BOARD} modules build ${dep}"
	done
	mod_ensure_src
	echo "--- building ${MOD_NAME}"
	if declare -F mod_compile >/dev/null; then
		mod_compile || die "${MOD_NAME}: build failed"
	else
		mod_make -j"${MOD_JOBS}" "${MOD_MAKE_ARGS[@]}" || die "${MOD_NAME}: build failed"
	fi
	# Install the public headers into INCSHARED for the modules built after this one.
	if [ "${MOD_MAKE_INSTALL}" = 1 ] && grep -qE '^install:' "${dir}/Makefile" 2>/dev/null; then
		mod_make install || die "${MOD_NAME}: make install failed"
	fi
	# Modules that link against this one find its symbols here.
	if [ "${MOD_EXPORT_SYMVERS}" = 1 ] && [ -f "${dir}/Module.symvers" ]; then
		install -m 644 "${dir}/Module.symvers" "${KERNEL_DIR}/include/${MOD_NAME}.symvers" || exit 1
	fi
}

mod_install() {
	local rel="$1" dest="${KERNEL_MODULES_OUTPUT_DIR}" ko n=0

	for ko in "${MOD_SRC_DIR}"/${MOD_KO:-${MOD_BUILD_DIR}/*.ko}; do
		[ -e "${ko}" ] || continue
		install -Dm 644 "${ko}" "${dest}/usr/lib/modules/${rel}/${MOD_INSTALL_DIR}/$(basename "${ko}")" || exit 1
		echo "  ${MOD_INSTALL_DIR}/$(basename "${ko}")"
		n=$((n + 1))
	done
	[ "${n}" -gt 0 ] || die "${MOD_NAME}: no .ko found (${MOD_KO:-${MOD_BUILD_DIR}/*.ko})"
	if declare -F mod_install_extra >/dev/null; then
		mod_install_extra "${dest}" "${rel}" || die "${MOD_NAME}: mod_install_extra failed"
	fi
}

mod_clean() {
	[ -d "${MOD_SRC_DIR}/${MOD_BUILD_DIR}" ] || return 0
	echo "Cleaning ${MOD_NAME}"
	mod_make clean || true
}

# Run <sub> for one module in a subshell, so its keys and exports do not leak.
module_run() {
	local name="$1" sub="$2" rel="$3" file="${BOARD_DIR}/modules/$1.sh"

	[ -f "${file}" ] || die "board ${BOARD} has no module '${name}' (${file})"
	(
		MOD_NAME="${name}"
		mod_defaults
		# The same names as the Yocto module class. cmem reads KERNEL_SRC and qos
		# reads KERNELSRC.
		export KERNELSRC="${KERNEL_DIR}" KERNELDIR="${KERNEL_DIR}" KERNEL_SRC="${KERNEL_DIR}"
		export LDFLAGS="" CP="cp" LOCALVERSION=""
		# shellcheck disable=SC1090
		source "${file}" || exit 1
		case "${sub}" in
			fetch)   mod_fetch; if declare -F mod_post_fetch >/dev/null; then mod_post_fetch; fi ;;
			build)   mod_build ;;
			install) mod_build; mod_install "${rel}" ;;
			clean)   mod_clean ;;
		esac
	)
}

depmod_bin() {
	command -v depmod 2>/dev/null || { [ -x /usr/sbin/depmod ] && echo /usr/sbin/depmod; }
}

# modules <sub> [module...]
target_modules() {
	local sub="${1:-all}" names=() name rel="" failed=0 dm
	local -A result=()
	shift || true

	case "${sub}" in
		all|install) sub=install ;;
		reset-src) sub=fetch ;;
		build|fetch|clean) ;;
		*) die "modules: unknown sub-command '${sub}' (one of: $(target_subs modules))" ;;
	esac
	if [ $# -gt 0 ]; then
		names=("$@")
	else
		mapfile -t names < <(module_names)
	fi
	[ "${#names[@]}" -gt 0 ] || { echo "Board ${BOARD} has no out-of-tree modules"; return 0; }

	if [ "${sub}" = install ]; then
		mod_require_kernel
		kernel_setup
		rel="$(kernel_release)"
		[ -n "${rel}" ] || die "could not read the kernel release from ${KERNEL_DIR}"
		dm="$(depmod_bin)" || die "depmod not found; install kmod"
		echo "Kernel release: ${rel}"
	fi

	for name in "${names[@]}"; do
		echo
		banner "${name}: ${sub}"
		if module_run "${name}" "${sub}" "${rel}"; then
			result[${name}]=OK
		else
			result[${name}]=FAILED
			failed=1
		fi
	done

	if [ "${sub}" = install ]; then
		# modules_install ran depmod before these modules existed.
		"${dm}" -b "${KERNEL_MODULES_OUTPUT_DIR}/usr" "${rel}" || failed=1
		echo "  refreshed usr/lib/modules/${rel}/modules.dep"
	fi

	echo
	banner "Summary (modules ${sub})"
	for name in "${names[@]}"; do printf '  %-12s %s\n' "${name}" "${result[${name}]}"; done
	return "${failed}"
}
