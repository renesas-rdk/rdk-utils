# shellcheck shell=bash
# The 'modules' target builds the out-of-tree kernel modules. Each module has
# one file, boards/<board>/modules/<name>.sh. The modules build against
# KERNEL_DIR and install next to the in-tree modules.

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

# True when a git module has work of the user: commits, or files changed
# after the patches went in. Building a file the user added takes a change to
# a makefile, so this finds added files too.
mod_has_user_work() {
	local old
	[ "${MOD_SRC}" = git ] && [ -d "${MOD_SRC_DIR}/.git" ] || return 1
	old="$(cat "$(mod_stamp)" 2>/dev/null)"
	[ -z "${old}" ] || [ "$(git -C "${MOD_SRC_DIR}" rev-parse HEAD 2>/dev/null)" = "${old}" ] || return 0
	[ -f "$(mod_stamp).state" ] && [ "$(mod_tree_state)" != "$(cat "$(mod_stamp).state")" ]
}

# Check out or extract the pinned source and patch it. This resets the source
# and discards what the user changed in it.
mod_fetch() {
	local tarball

	case "${MOD_SRC}" in
		git)
			[ -n "${MOD_URL}" ] && [ -n "${MOD_REV}" ] || die "${MOD_NAME}: MOD_URL and MOD_REV are required"
			if [ ! -d "${MOD_SRC_DIR}/.git" ]; then
				echo "Cloning ${MOD_URL} -> ${MOD_SRC_DIR}"
				mkdir -p "${MOD_SRC_DIR}" || exit 1
				git init -q "${MOD_SRC_DIR}" && git -C "${MOD_SRC_DIR}" remote add origin "${MOD_URL}" || exit 1
			fi
			git_fetch_rev "${MOD_SRC_DIR}" "${MOD_REV}" || exit 1
			rm -f "$(mod_stamp)"
			echo "Checking out ${MOD_NAME} at ${MOD_REV}"
			git -C "${MOD_SRC_DIR}" checkout -q -f "${MOD_REV}" || exit 1
			git -C "${MOD_SRC_DIR}" clean -qxfd || exit 1
			;;
		tar)
			[ -n "${MOD_URL}" ] && [ -n "${MOD_SHA256}" ] || die "${MOD_NAME}: MOD_URL and MOD_SHA256 are required"
			case "${MOD_URL}" in
				file://*)
					[ -f "${MOD_URL#file://}" ] || die "${MOD_NAME}: ${MOD_URL#file://} not found$(
						[ ! -f "${BOARD_DIR}/vendor/README.md" ] || echo ". ${BOARD_DIR}/vendor/README.md says where to get it")"
					;;
			esac
			tarball="$(fetch_file "${MOD_URL}" "${MOD_SHA256}")" || exit 1
			echo "Extracting ${MOD_NAME}"
			rm -rf "${MOD_SRC_DIR}"
			mkdir -p "${MOD_SRC_DIR}" || exit 1
			tar xf "${tarball}" -C "${MOD_SRC_DIR}" || exit 1
			;;
		*) die "${MOD_NAME}: MOD_SRC must be git or tar" ;;
	esac
	apply_series "${MOD_PATCH_DIR}" "${MOD_SRC_DIR}/${MOD_PATCH_ROOT}" "${MOD_PATCH_STRIP}" || exit 1
	if declare -F mod_post_fetch >/dev/null; then
		mod_post_fetch || die "${MOD_NAME}: mod_post_fetch failed"
	fi
	[ "${MOD_SRC}" != git ] || mod_tree_state > "$(mod_stamp).state"
	mod_pin > "$(mod_stamp)"
}

# Fetch only when the source is missing or not at the pin. A tree that is
# already patched stays as it is. A build never resets a tree with the user's
# work in it. Only 'modules reset-src' does.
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
	elif mod_has_user_work; then
		echo "Error: module ${MOD_NAME} in ${MOD_SRC_DIR} has your changes, and it is not" >&2
		echo "       based on the pinned ${MOD_REV}." >&2
		echo "       Nothing was changed. Either rebase your work onto the pinned commit, or" >&2
		echo "       discard it with './build.sh ${BOARD} modules reset-src ${MOD_NAME}'." >&2
		exit 1
	else
		mod_fetch
	fi
	[ "${MOD_SRC}" != git ] || git_show_head "${MOD_SRC_DIR}" "module ${MOD_NAME}"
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
			die "${MOD_NAME} links against ${dep}, which is not built: ./build.sh ${BOARD} modules all ${dep}"
	done
	mod_ensure_src
	echo "--- building ${MOD_NAME}"
	# 'make install' of a vendor makefile copies the public headers into the
	# kernel tree and INCSHARED. The module compiles against these copies, so
	# they go in first. Copied after the build, a changed header reached the
	# module only in the next run.
	if [ "${MOD_MAKE_INSTALL}" = 1 ] && grep -qE '^install:' "${dir}/Makefile" 2>/dev/null; then
		mod_make install || die "${MOD_NAME}: make install failed"
	fi
	if declare -F mod_compile >/dev/null; then
		mod_compile || die "${MOD_NAME}: build failed"
	else
		mod_make -j"${MOD_JOBS}" "${MOD_MAKE_ARGS[@]}" || die "${MOD_NAME}: build failed"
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
		# The vendor makefiles copy their headers into the kernel tree with
		# $(CP) on every run. With -p a header keeps its time, so make compiles
		# again only when the header changed.
		export LDFLAGS="" CP="cp -p" LOCALVERSION=""
		# shellcheck disable=SC1090
		source "${file}" || exit 1
		case "${sub}" in
			fetch)   mod_fetch ;;
			build)   mod_build ;;
			install) mod_build; mod_install "${rel}" ;;
			clean)   mod_clean ;;
		esac
	)
}

# A module that builds from a tarball in vendor/ is left out when the user
# does not have that tarball. Print the missing file and return 0 in that
# case. A source that is already extracted needs no tarball.
module_missing_source() {
	local name="$1" file="${BOARD_DIR}/modules/$1.sh"

	[ -f "${file}" ] || return 1
	(
		MOD_NAME="${name}"
		mod_defaults
		# shellcheck disable=SC1090
		source "${file}" >/dev/null 2>&1 || exit 1
		[ "${MOD_SRC}" = tar ] || exit 1
		case "${MOD_URL}" in file://*) ;; *) exit 1 ;; esac
		[ ! -f "${MOD_URL#file://}" ] || exit 1
		[ ! -f "${DOWNLOAD_DIR}/$(basename "${MOD_URL}")" ] || exit 1
		! mod_is_fetched || exit 1
		echo "${MOD_URL#file://}"
	)
}

# Where the .ko of module <name> is, below usr/lib/modules/<release>.
module_ko_path() {
	(
		MOD_NAME="$1"
		mod_defaults
		# shellcheck disable=SC1090
		source "${BOARD_DIR}/modules/$1.sh" >/dev/null 2>&1 || exit 1
		echo "${MOD_INSTALL_DIR}/$(basename "${MOD_KO:-$1.ko}")"
	)
}

# Holds kernel_module_abi of the kernel build that all modules were last built
# against.
mod_kernel_stamp() { echo "${KERNEL_MODULES_OUTPUT_DIR}/.ext-modules-$1"; }

depmod_bin() {
	command -v depmod 2>/dev/null || { [ -x /usr/sbin/depmod ] && echo /usr/sbin/depmod; }
}

# modules <sub> [module...]
target_modules() {
	local sub="${1:-all}" names=() name rel="" failed=0 dm every=0 miss skipped=""
	local -A result=()
	shift || true

	case "${sub}" in
		all) sub=install ;;
		reset-src) sub=fetch ;;
		clean) ;;
		*) die "modules: unknown sub-command '${sub}' (one of: $(target_subs modules))" ;;
	esac
	if [ $# -gt 0 ]; then
		names=("$@")
	else
		mapfile -t names < <(module_names)
		every=1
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
		if [ "${sub}" = install ] && miss="$(module_missing_source "${name}")"; then
			echo "Skip: ${name}: ${miss#"${RDK_ROOT}/"} not found"
			result[${name}]="SKIPPED, no vendor tarball"
			skipped+="${skipped:+, }${name}"
		elif module_run "${name}" "${sub}" "${rel}"; then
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
		# Which kernel build every module is built against now. deploy compares it.
		[ "${every}" = 0 ] || [ "${failed}" = 1 ] ||
			kernel_module_abi > "$(mod_kernel_stamp "${rel}")"
	fi

	echo
	banner "Summary (modules ${sub})"
	for name in "${names[@]}"; do printf '  %-12s %s\n' "${name}" "${result[${name}]}"; done
	[ -z "${skipped}" ] ||
		note_important "This build leaves out ${skipped}, because the vendor tarball is missing. install keeps the one that a board already has, if it fits this kernel. A board without it loses what that module drives. ${BOARD_DIR#"${RDK_ROOT}/"}/vendor/README.md says where to get the tarball."
	[ "${sub}" != install ] || echo "Output directory: ${KERNEL_MODULES_OUTPUT_DIR}"
	return "${failed}"
}
