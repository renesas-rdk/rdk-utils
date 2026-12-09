# shellcheck shell=bash
# The 'kernel' target fetches the source, writes the configuration, builds the
# Image, the device trees and the in-tree modules, and installs the modules.
# It works for any board that board.conf describes.

# A copy of the last generated .config. Comparing it with .config tells a
# generated .config, which is safe to regenerate, from one that menuconfig or
# an editor changed afterwards, which is kept.
KCONFIG_STAMP=".rdk-config.stamp"
# The defconfig, fragment and variant the stamped .config was generated from.
KCONFIG_INPUTS=".rdk-config.inputs"

kernel_setup() {
	# Empty, not unset. If it is unset, setlocalversion appends '+' to the release.
	# Out-of-tree module builds must match it.
	export LOCALVERSION=""
	# A fixed "Linux version ... (user@host)" instead of the name of the build machine.
	export KBUILD_BUILD_USER KBUILD_BUILD_HOST
	if [ -n "${KERNEL_DTC_FLAGS}" ]; then
		# scripts/Makefile.dtbs appends to it, so the in-tree flags stay.
		export DTC_FLAGS="${KERNEL_DTC_FLAGS}"
	fi
}

kmake() { make -C "${KERNEL_DIR}" "$@"; }

kernel_tree_valid() {
	[ -f "${KERNEL_DIR}/Makefile" ] && [ -d "${KERNEL_DIR}/arch/${ARCH}" ]
}

# Patches that hook_kernel_patches of the board asks for, by a board option
# for example. The tool applies them to the work tree and keeps a copy of
# each in .git/rdk-patches, so it can take them out again.
kernel_patch_state() { echo "${KERNEL_DIR}/.git/rdk-patches"; }

kernel_patch_files() { git -C "${KERNEL_DIR}" apply --numstat "$1" | cut -f3; }

# Take the tool's patches out, so that git_ensure_rev sees only what the user
# changed. The patched files are kept to give them their old time back.
kernel_patches_unapply() {
	local st p f
	st="$(kernel_patch_state)"
	[ -d "${st}" ] || return 0
	rm -rf "${st}/files"
	for p in $(ls -r "${st}"/*.patch 2>/dev/null); do
		if git -C "${KERNEL_DIR}" apply -R --check "${p}" 2>/dev/null; then
			for f in $(kernel_patch_files "${p}"); do
				mkdir -p "${st}/files/$(dirname "${f}")" && cp -p "${KERNEL_DIR}/${f}" "${st}/files/${f}"
			done
			git -C "${KERNEL_DIR}" apply -R "${p}" || die "cannot take ${p##*/} out of ${KERNEL_DIR}"
		elif ! git -C "${KERNEL_DIR}" apply --check "${p}" 2>/dev/null; then
			# Neither applied nor absent: the user changed the same lines.
			die "cannot take the kernel patch $(basename "${p}" | cut -d- -f2-) out of ${KERNEL_DIR}: your changes touch the same lines ($(kernel_patch_files "${p}" | tr '\n' ' '))"
		fi
		rm -f "${p}"
	done
}

kernel_patches_apply() {
	local st p f n=0 list
	st="$(kernel_patch_state)"
	declare -F hook_kernel_patches >/dev/null || return 0
	list="$(hook_kernel_patches)" || die "hook_kernel_patches failed"
	for p in ${list}; do
		[ -f "${p}" ] || die "kernel patch ${p} not found"
		git -C "${KERNEL_DIR}" apply --check "${p}" 2>/dev/null ||
			die "the kernel patch ${p##*/} does not apply to ${KERNEL_DIR}. Your changes may touch the same lines ($(kernel_patch_files "${p}" | tr '\n' ' '))"
		git -C "${KERNEL_DIR}" apply "${p}" || die "cannot apply ${p##*/}"
		mkdir -p "${st}" && cp "${p}" "${st}/$(printf '%02d' "${n}")-${p##*/}" || die "cannot write ${st}"
		n=$((n + 1))
		echo "Kernel patch applied: ${p##*/}"
		# A file that is the same as before keeps its time, so make does not rebuild.
		for f in $(kernel_patch_files "${p}"); do
			! cmp -s "${st}/files/${f}" "${KERNEL_DIR}/${f}" 2>/dev/null || touch -r "${st}/files/${f}" "${KERNEL_DIR}/${f}"
		done
	done
	rm -rf "${st}/files"
}

kernel_ensure_src() {
	! kernel_tree_valid || kernel_patches_unapply
	git_ensure_rev "${KERNEL_DIR}" "${KERNEL_URL}" "${KERNEL_REV}" "Linux kernel" || exit 1
	kernel_tree_valid || die "${KERNEL_DIR} does not look like a kernel tree (no Makefile or arch/${ARCH})"
	kernel_patches_apply
}

# The release the configured tree builds, as "uname -r" prints it.
kernel_release() {
	LOCALVERSION="" make -s -C "${KERNEL_DIR}" kernelrelease 2>/dev/null | tail -1
}

# The release a freshly written .config will build. kernelrelease cannot tell,
# because it reads auto.conf, which only the next build refreshes.
kernel_config_release() {
	echo "$(kmake -s kernelversion)$(sed -n 's/^CONFIG_LOCALVERSION="\(.*\)"$/\1/p' "${KERNEL_DIR}/.config")"
}

kernel_config_inputs() {
	echo "defconfig=${DEFCONFIG} fragment=${KERNEL_CONFIG_FRAGMENT}" \
		"localversion=${KERNEL_LOCALVERSION} variant=${KERNEL_VARIANT:-}"
}

# The variant the current .config was generated for. Empty for none or unknown.
kernel_configured_variant() {
	sed -n 's/.* variant=\(.*\)$/\1/p' "${KERNEL_DIR}/${KCONFIG_INPUTS}" 2>/dev/null
}

# Write .config from the board defconfig, its fragment and the variant
# fragments, overwriting what is there, and record what was generated.
kernel_config_generate() {
	local cfgdir="${KERNEL_DIR}/arch/${ARCH}/configs" merged f rc

	kernel_setup
	[ -n "${DEFCONFIG}" ] || die "DEFCONFIG is not set in ${BOARD_DIR}/board.conf"
	echo "Using DEFCONFIG=${DEFCONFIG}"
	[ -z "${KERNEL_CONFIG_FRAGMENT}" ] || echo "Using fragment ${KERNEL_CONFIG_FRAGMENT}"
	[ -z "${KERNEL_VARIANT}" ] || echo "Using KERNEL_VARIANT=${KERNEL_VARIANT}: $(variant_fragments | tr '\n' ' ')"

	if [ -z "${KERNEL_CONFIG_FRAGMENT}${KERNEL_LOCALVERSION}${KERNEL_VARIANT}" ]; then
		kmake "${DEFCONFIG}" || die "kernel configuration failed"
	else
		for f in "${cfgdir}/${DEFCONFIG}" ${KERNEL_CONFIG_FRAGMENT:+"${cfgdir}/${KERNEL_CONFIG_FRAGMENT}"}; do
			[ -f "${f}" ] || die "missing kernel config input: ${f}"
		done
		merged="$(mktemp -t rdk-merged-config.XXXXXX)" || exit 1
		{
			cat "${cfgdir}/${DEFCONFIG}"
			[ -z "${KERNEL_CONFIG_FRAGMENT}" ] || cat "${cfgdir}/${KERNEL_CONFIG_FRAGMENT}"
			# The last assignment wins, so the local version goes after the board config,
			if [ -n "${KERNEL_LOCALVERSION}" ]; then
				echo "CONFIG_LOCALVERSION_AUTO=n"
				echo "CONFIG_LOCALVERSION=\"${KERNEL_LOCALVERSION}\""
			fi
			# and the variant goes last. It has its own local version, so its
			# /usr/lib/modules/<release> does not collide with the stock one.
			variant_fragments | while read -r f; do cat "${f}"; done
			[ -z "${VARIANT_LOCALVERSION}" ] || echo "CONFIG_LOCALVERSION=\"${VARIANT_LOCALVERSION}\""
		} > "${merged}"
		banner "Configure kernel (alldefconfig)"
		kmake KCONFIG_ALLCONFIG="${merged}" alldefconfig
		rc=$?
		rm -f "${merged}"
		[ "${rc}" = 0 ] || die "kernel configuration failed"
	fi
	cp "${KERNEL_DIR}/.config" "${KERNEL_DIR}/${KCONFIG_STAMP}" || exit 1
	kernel_config_inputs > "${KERNEL_DIR}/${KCONFIG_INPUTS}"
	echo "Kernel release: $(kernel_config_release)"
}

# True when .config is not what this tool generated. Without a stamp it counts
# as customized, because nobody can undo discarding it.
kernel_config_customized() {
	[ -f "${KERNEL_DIR}/.config" ] || return 1
	[ -f "${KERNEL_DIR}/${KCONFIG_STAMP}" ] || return 0
	! cmp -s "${KERNEL_DIR}/.config" "${KERNEL_DIR}/${KCONFIG_STAMP}"
}

# Every build sub-command runs this. It regenerates a generated .config, which
# picks up edits to the defconfig, the fragment and the variant. It keeps a
# customized one and only runs olddefconfig on it.
kernel_config_ensure() {
	local had
	kernel_setup
	if ! kernel_config_customized; then
		kernel_config_generate
		return
	fi

	banner "Keeping the customized .config"
	if [ -f "${KERNEL_DIR}/${KCONFIG_INPUTS}" ]; then
		had="$(kernel_configured_variant)"
		if [ "${had}" != "${KERNEL_VARIANT:-}" ]; then
			echo "Error: the customized ${KERNEL_DIR}/.config was generated for variant" >&2
			echo "       '${had:-none}', but this build asks for '${KERNEL_VARIANT:-none}'." >&2
			echo "       Run './build.sh ${BOARD} kernel defconfig${KERNEL_VARIANT:+ --variant ${KERNEL_VARIANT}}'" >&2
			echo "       to discard it, or build with the variant it was made for." >&2
			exit 1
		fi
		echo "${KERNEL_DIR}/.config has changed since it was generated, so it is"
	else
		echo "${KERNEL_DIR}/.config was not generated by this tool, so it is"
	fi
	echo "kept and only updated with olddefconfig. Run"
	echo "'./build.sh ${BOARD} kernel defconfig' to start again from ${DEFCONFIG}."
	kmake olddefconfig || die "olddefconfig failed"
	echo "Kernel release: $(kernel_config_release)"
}

kernel_image() {
	banner "Build Image"
	kmake -j"$(jobs_count)" Image || die "kernel Image build failed"
}

kernel_dtbs() {
	banner "Build device trees"
	kmake -j"$(jobs_count)" dtbs || die "device tree build failed"
}

kernel_modules_build() {
	banner "Build modules"
	kmake -j"$(jobs_count)" modules || die "kernel modules build failed"
}

# Install the in-tree modules into KERNEL_MODULES_OUTPUT_DIR/usr/lib/modules.
kernel_modules_install() {
	local dest="${KERNEL_MODULES_OUTPUT_DIR}" rel

	banner "Install modules"
	mkdir -p "${dest}/usr" || exit 1
	# The rootfs is usrmerged. usr/ goes into INSTALL_MOD_PATH, not MODLIB,
	# because depmod -b gets INSTALL_MOD_PATH and a MODLIB override would leave
	# no modules.dep.
	kmake INSTALL_MOD_PATH="${dest}/usr" modules_install || die "modules_install failed"
	rm -f "${dest}"/usr/lib/modules/*/build "${dest}"/usr/lib/modules/*/source
	if [ -d "${dest}/lib/modules" ]; then
		warn "${dest}/lib/modules is left over from an older layout; the modules" \
			"are now in usr/lib/modules. Remove it to avoid deploying a stale copy."
	fi
	rel="$(kernel_release)"
	if declare -F hook_kernel_installed >/dev/null; then
		hook_kernel_installed "${dest}" "${rel}" || die "hook_kernel_installed failed"
	fi
	echo "Installed kernel modules for ${rel} to ${dest}/usr/lib/modules/${rel}"
}

# The "Linux version ... #<n> ..." line of the built Image, which names one
# build of the kernel. The first "Linux version" string in the Image is a
# prefix without the build number, so match on '#<n>'.
kernel_image_banner() {
	strings "${KERNEL_DIR}/arch/${ARCH}/boot/Image" 2>/dev/null | grep -m1 '^Linux version .* #[0-9]'
}

# What an out-of-tree module sees of the kernel build, as one hash: the
# configuration, the exported symbols and the headers. A kernel rebuilt with
# the same hash, after a change to a driver or a device tree, still fits the
# modules that are built. The release is the same for every build and there
# are no symbol versions, so nothing else tells.
kernel_module_abi() {
	{
		cat "${KERNEL_DIR}/.config" "${KERNEL_DIR}/Module.symvers"
		git -C "${KERNEL_DIR}" diff "${KERNEL_REV}" -- include "arch/${ARCH}/include" scripts
	} 2>/dev/null | sha256sum | cut -d' ' -f1
}

kernel_build_all() {
	kernel_config_ensure
	kernel_image
	kernel_dtbs
	kernel_modules_build
}

# kernel <sub>
target_kernel() {
	local sub="${1:-all}"

	case "${sub}" in
		clean)
			# Without a tree there is nothing to clean. Do not clone one for it.
			if ! kernel_tree_valid; then
				echo "No kernel source at ${KERNEL_DIR}, nothing to clean"
				return 0
			fi
			kmake clean || exit 1
			return 0
			;;
		reset-src)
			# The out-of-tree modules put their headers and symbol lists into
			# include/. They are build output, and the modules need them.
			git_reset_tree "${KERNEL_DIR}" "Linux kernel" '/include/*.h' '/include/*.symvers' || exit 1
			# The patches of the tool went with the reset. The next build applies them again.
			rm -rf "$(kernel_patch_state)"
			return 0
			;;
		all|defconfig|menuconfig) ;;
		*) die "kernel: unknown sub-command '${sub}' (one of: $(target_subs kernel))" ;;
	esac

	# The menu runs menuconfig in two steps. RDK_MENUCONFIG=prepare does
	# everything but the editor, and the menu shows it behind its progress screen.
	# RDK_MENUCONFIG=edit then only opens the editor, and prints nothing.
	if [ "${sub}" = menuconfig ] && [ "${RDK_MENUCONFIG:-}" = edit ]; then
		kernel_tree_valid || die "no kernel source at ${KERNEL_DIR}"
		kernel_setup
		kmake -s menuconfig || exit 1
		return 0
	fi
	kernel_ensure_src
	echo "Kernel source: ${KERNEL_DIR} ($(git -C "${KERNEL_DIR}" rev-parse --short HEAD 2>/dev/null))"
	case "${sub}" in
		defconfig)
			# The one path that overwrites a customized .config.
			kernel_config_customized && echo "Note: replacing the customized ${KERNEL_DIR}/.config."
			kernel_config_generate
			;;
		menuconfig)
			kernel_setup
			# Without a .config, menuconfig would start from the arch defaults.
			# A .config of another variant is not the one the next build uses.
			if [ ! -f "${KERNEL_DIR}/.config" ]; then
				kernel_config_generate
			elif [ -f "${KERNEL_DIR}/${KCONFIG_INPUTS}" ] && [ "$(kernel_configured_variant)" != "${KERNEL_VARIANT:-}" ]; then
				if kernel_config_customized; then
					echo "Error: the customized ${KERNEL_DIR}/.config was made for variant" >&2
					echo "       '$(kernel_configured_variant | sed 's/^$/none/')', not '${KERNEL_VARIANT:-none}'. Edit it with the variant it was made for," >&2
					echo "       or discard it first: ./build.sh ${BOARD} kernel defconfig${KERNEL_VARIANT:+ --variant ${KERNEL_VARIANT}}" >&2
					exit 1
				fi
				kernel_config_generate
			fi
			case "${RDK_MENUCONFIG:-}" in
				prepare)
					echo "Building the configuration editor"
					kmake build_menuconfig || die "cannot build the configuration editor"
					# The editor reads every Kconfig file before it draws. Read them
					# here, so it finds them in the page cache.
					echo "Reading the kernel options"
					( cd "${KERNEL_DIR}" && git ls-files -z '*Kconfig*' | xargs -0 -r -P 8 -n 64 cat > /dev/null ) 2>/dev/null
					return 0
					;;
				*)    kmake menuconfig || exit 1 ;;
			esac
			if kernel_config_customized; then echo "Kernel configuration changed; the following builds keep it."; fi
			;;
		all)
			kernel_build_all
			kernel_modules_install
			echo "Built kernel release: $(cat "${KERNEL_DIR}/include/config/kernel.release")"
			echo "Output directory: ${KERNEL_DIR}/arch/${ARCH}/boot"
			echo "Output directory: ${KERNEL_MODULES_OUTPUT_DIR}"
			;;
	esac
}
