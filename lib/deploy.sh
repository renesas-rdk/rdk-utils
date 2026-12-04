# shellcheck shell=bash
# The 'deploy' target collects what is built in DEPLOY_DIR, in the layout of
# the board's rootfs:
#   boot/Image, boot/dtb/<DEPLOY_DTBS>   with DEPLOY_IMAGE=1
#   usr/lib/modules/<release>/, the rest of the staged usr/ tree
#   files added by deploy_<target> and hook_deploy, deploy-info.txt
# It takes the kernel and the modules only if they are built for the requested
# variant. It skips anything that is not built, with a warning.

DEPLOY_MARKER="deploy-info.txt"

deploy_skip() { echo "Skip: $*" >&2; }

# Run the deploy_<target> hook of <target>, if the target has one.
deploy_run_hook() {
	local t="$1" dest="$2" rel="$3" file="${BOARD_DIR}/targets/$1.sh" fn
	[ -f "${file}" ] || return 0
	fn="deploy_${t//-/_}"
	(
		# shellcheck disable=SC1090
		source "${file}" || exit 1
		declare -F "${fn}" >/dev/null || exit 0
		"${fn}" "${dest}" "${rel}"
	)
}

target_deploy() {
	local dest="${DEPLOY_DIR}" kbuild="${KERNEL_DIR}" image rel="" banner_line="" kernel_ok=0 modules_ok=0
	local want_rt=0 config_rt image_rt magic ko bad t g n f modsrc="" frags=() left=""

	[ -z "${1:-}" ] || [ "$1" = all ] || die "deploy: unknown sub-command '$1'"
	image="${kbuild}/arch/${ARCH}/boot/Image"
	mapfile -t frags < <(variant_fragments)
	[ "${#frags[@]}" -gt 0 ] && grep -qs '^CONFIG_PREEMPT_RT=y' "${frags[@]}" && want_rt=1
	log "Deploying ${BOARD}${KERNEL_VARIANT:+ (variant ${KERNEL_VARIANT})} to ${dest}"

	if [ ! -f "${kbuild}/.config" ] || [ ! -f "${image}" ]; then
		deploy_skip "kernel: not built in ${kbuild}"
	else
		kernel_setup
		rel="$(kernel_release)"
		# Match on '#<n>' because the first "Linux version" string is a prefix
		# without the build number.
		banner_line="$(kernel_image_banner)"
		config_rt=0; grep -q '^CONFIG_PREEMPT_RT=y' "${kbuild}/.config" && config_rt=1
		image_rt=0; case "${banner_line}" in *PREEMPT_RT*) image_rt=1 ;; esac
		if [ -z "${rel}" ]; then
			deploy_skip "kernel: cannot read the kernel release from ${kbuild}"
		elif [ -f "${kbuild}/${KCONFIG_INPUTS}" ] && [ "$(kernel_configured_variant)" != "${KERNEL_VARIANT:-}" ]; then
			deploy_skip "kernel: ${kbuild} is built for variant '$(kernel_configured_variant | sed 's/^$/none/')', not '${KERNEL_VARIANT:-none}'"
			rel=""
		elif [ "${config_rt}" != "${want_rt}" ]; then
			deploy_skip "kernel: CONFIG_PREEMPT_RT in ${kbuild}/.config does not match the variant"
			rel=""
		elif [ "${image_rt}" != "${config_rt}" ] || [ "${banner_line#"Linux version ${rel} "}" = "${banner_line}" ]; then
			deploy_skip "kernel: ${image} (\"${banner_line}\") does not match .config (${rel}); rebuild it"
			rel=""
		else
			kernel_ok=1
			echo "Kernel:  ${rel}"
		fi
	fi

	if [ "${kernel_ok}" = 1 ]; then
		modsrc="${KERNEL_MODULES_OUTPUT_DIR}/usr/lib/modules/${rel}"
		if [ ! -d "${modsrc}/kernel" ]; then
			deploy_skip "modules: none for ${rel} in ${modsrc}"
		else
			bad=0
			while IFS= read -r -d '' ko; do
				magic="$(modinfo -F vermagic "${ko}" 2>/dev/null)"
				case "${magic}" in "${rel} "*) ;; *) bad=1; echo "  ${ko#"${modsrc}"/}: vermagic \"${magic}\"" >&2 ;; esac
				case "${magic}" in *preempt_rt*) [ "${want_rt}" = 1 ] || bad=1 ;; *) [ "${want_rt}" = 0 ] || bad=1 ;; esac
			done < <(find "${modsrc}" -name '*.ko' -print0)
			if [ "${bad}" = 1 ]; then
				deploy_skip "modules: some were not built for ${rel}; rebuild them"
			elif [ -s "$(mod_kernel_stamp "${rel}")" ] && [ "$(cat "$(mod_kernel_stamp "${rel}")")" != "$(kernel_module_abi)" ]; then
				# The release string is the same for every build, so vermagic does not show this.
				deploy_skip "modules: the kernel configuration, its exported symbols or its headers changed since the out-of-tree modules were built. Run: ./build.sh ${BOARD} modules${KERNEL_VARIANT:+ --variant ${KERNEL_VARIANT}}"
			else
				modules_ok=1
			fi
		fi
	else
		deploy_skip "modules: they go with the kernel"
	fi

	# Without a kernel for this variant there is nothing to deploy. Stop before
	# the tree of an earlier deploy is removed.
	[ "${kernel_ok}" = 1 ] ||
		die "nothing to deploy, because no kernel is built for the $([ "${want_rt}" = 1 ] && echo PREEMPT_RT || echo standard) kernel type. ${dest} is left as it was. Build the kernel with: ./build.sh ${BOARD} kernel${KERNEL_VARIANT:+ --variant ${KERNEL_VARIANT}}"

	# Recreate the tree on every run, so it holds only what is built now.
	if [ -e "${dest}" ]; then
		[ -f "${dest}/${DEPLOY_MARKER}" ] ||
			die "${dest} exists and was not made by deploy; remove it yourself"
		rm -rf "${dest}"
	fi
	install -d "${dest}/boot" || exit 1
	# The marker goes in first, so an interrupted deploy leaves a tree that the
	# next deploy and 'clean' still take as theirs.
	echo "deploy did not finish" > "${dest}/${DEPLOY_MARKER}" || exit 1

	if [ "${kernel_ok}" = 1 ] && [ "${DEPLOY_IMAGE:-1}" = 1 ]; then
		install -m 644 "${image}" "${dest}/boot/Image" || exit 1
		for g in "${DEPLOY_DTBS[@]}"; do
			n=0
			for f in "${kbuild}/arch/${ARCH}/boot/dts/"${g}; do
				[ -e "${f}" ] || continue
				install -Dm 644 "${f}" "${dest}/boot/dtb/${f#"${kbuild}/arch/${ARCH}/boot/dts/"}" || exit 1
				n=$((n + 1))
			done
			[ "${n}" -gt 0 ] || deploy_skip "device trees: nothing matches ${g}"
		done
	fi

	if [ "${modules_ok}" = 1 ]; then
		install -d "${dest}/usr/lib/modules" || exit 1
		cp -a "${modsrc}" "${dest}/usr/lib/modules/" || exit 1
		rm -f "${dest}/usr/lib/modules/${rel}/build" "${dest}/usr/lib/modules/${rel}/source"
		# Firmware, modprobe.d and headers, but not the modules of other releases.
		( cd "${KERNEL_MODULES_OUTPUT_DIR}" &&
		  find usr -path usr/lib/modules -prune -o -type f -print0 |
			cpio -0 -pdm --quiet "${dest}" ) || exit 1
		# The board's own files for the root file system, such as the module
		# settings. They are in the repository, so the user can read what
		# install puts on the board.
		if [ -d "${BOARD_DIR}/rootfs" ]; then
			echo "Files from ${BOARD_DIR#"${RDK_ROOT}/"}/rootfs:"
			# The mode on the board does not depend on the umask of the clone.
			# A file is 644, or 755 when it is executable. The install target
			# packs every file with root as its owner.
			( cd "${BOARD_DIR}/rootfs" && find . -type f -printf '%P\n' | sort ) | while IFS= read -r f; do
				m=644; [ ! -x "${BOARD_DIR}/rootfs/${f}" ] || m=755
				install -Dm "${m}" "${BOARD_DIR}/rootfs/${f}" "${dest}/${f}" || exit 1
				echo "  ${f}"
			done || exit 1
		fi
		# Like the distro kernel package, put no debug info on the board.
		if [ "${DEPLOY_STRIP:-1}" = 1 ]; then
			find "${dest}/usr/lib/modules/${rel}" -name '*.ko' \
				-exec "${CROSS_COMPILE}strip" --strip-debug {} + || exit 1
		fi
	fi

	for t in $(target_names); do
		deploy_run_hook "${t}" "${dest}" "${rel}" || die "deploy_${t} failed"
	done
	# The modules that the build left out for want of a vendor tarball. verify
	# and install read the list from the tree, not from what is on this PC now.
	if [ "${modules_ok}" = 1 ]; then
		for t in $(module_names); do
			[ ! -f "${dest}/usr/lib/modules/${rel}/$(module_ko_path "${t}")" ] || continue
			module_missing_source "${t}" >/dev/null || continue
			left+="${left:+ }${t}"
			deploy_skip "module ${t}: not in this build, because its vendor tarball is missing"
		done
	fi
	if declare -F hook_deploy >/dev/null; then
		hook_deploy "${dest}" "${rel}" || die "hook_deploy failed"
	fi
	# Not writable by group or others on the board, whatever the umask of the
	# build host is.
	chmod -R go-w "${dest}" || exit 1

	cat > "${dest}/${DEPLOY_MARKER}" <<EOF
board:          ${BOARD}
variant:        ${KERNEL_VARIANT:-none}
release:        ${rel:-not deployed}
kernel source:  ${KERNEL_DIR} ($(git -C "${KERNEL_DIR}" describe --always --dirty 2>/dev/null || echo unknown))
Image:          ${banner_line:-not deployed}
modules:        $([ "${modules_ok}" = 1 ] && echo "${modsrc}" || echo "not deployed")
left out:       ${left:-none}
EOF

	echo
	echo "Deployed to ${dest}:"
	( cd "${dest}" && find boot -type f | sort | sed 's/^/  /' )
	if [ "${modules_ok}" = 1 ]; then
		echo "  usr/lib/modules/${rel}: $(find "${dest}/usr/lib/modules/${rel}" -name '*.ko' | wc -l) modules"
	fi
	echo
	echo "To the board: ./build.sh ${BOARD} install <user@host> --reboot${KERNEL_VARIANT:+ --variant ${KERNEL_VARIANT}}"
}
