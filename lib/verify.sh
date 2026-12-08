# shellcheck shell=bash
# The 'verify' target checks, without a board, that DEPLOY_DIR holds a
# consistent build. Without --variant it checks for the variant the deploy
# tree was made for. With --variant the tree must be of that variant. A board adds its own checks in
# hook_verify <deploy_dir> <release> <want_rt> in board.sh. They report with
# verify_ok, verify_fail, verify_skip, verify_note, verify_section and verify_kernel_image.

VERIFY_PASS=0
VERIFY_FAIL=0

verify_ok()      { echo "  ok    $*"; VERIFY_PASS=$((VERIFY_PASS + 1)); }
verify_fail()    { echo "  FAIL  $*"; VERIFY_FAIL=$((VERIFY_FAIL + 1)); }
verify_skip()    { echo "  skip  $*"; }
verify_note()    { echo "        $*"; }
verify_section() { echo; echo "$*"; }

# True when the deploy tree was built without module <name>, because its
# vendor tarball was missing.
deploy_left_out() {
	case " $(deploy_info "left out") " in *" $1 "*) return 0 ;; esac
	return 1
}

# The device trees in <dest>/boot/dtb are the ones of the kernel tree, so a
# tree deployed before the last kernel build fails.
verify_dtbs() {
	local dest="$1" src="${KERNEL_DIR}/arch/${ARCH}/boot/dts" f stale="" n=0
	[ -d "${dest}/boot/dtb" ] && [ -d "${src}" ] || return 0
	while IFS= read -r f; do
		n=$((n + 1))
		cmp -s "${dest}/boot/dtb/${f}" "${src}/${f}" || stale+=" $(basename "${f}")"
	done < <(cd "${dest}/boot/dtb" && find . -type f -printf '%P\n' | sort)
	[ "${n}" -gt 0 ] || return 0
	if [ -z "${stale}" ]; then
		verify_ok "the ${n} device trees are the ones of the current kernel build"
	else
		verify_fail "device trees differ from the kernel build:${stale}. Run: ./build.sh ${BOARD} deploy${KERNEL_VARIANT:+ --variant ${KERNEL_VARIANT}}"
	fi
}

# A field of deploy-info.txt, whose lines are "key: value".
deploy_info() {
	sed -n "s/^$1: *//p" "${DEPLOY_DIR}/${DEPLOY_MARKER}" 2>/dev/null
}

# Does the requested variant build a PREEMPT_RT kernel?
variant_is_rt() {
	local frags=()
	mapfile -t frags < <(variant_fragments)
	[ "${#frags[@]}" -gt 0 ] && grep -qs '^CONFIG_PREEMPT_RT=y' "${frags[@]}"
}

# verify_kernel_image <Image> <label> <release> <want_rt> checks the arm64
# header, the release and PREEMPT_RT. It also checks that the Image is the one
# in the kernel tree, so a stale copy fails.
verify_kernel_image() {
	local img="$1" label="$2" rel="$3" want_rt="$4" banner_line image_rt tree="${KERNEL_DIR}/arch/${ARCH}/boot/Image"

	# The arm64 Image header has "ARM\x64" at offset 56.
	if [ "$(dd if="${img}" bs=1 skip=56 count=4 2>/dev/null)" = ARMd ]; then
		verify_ok "${label} is an arm64 kernel ($(stat -c%s "${img}") bytes)"
	else
		verify_fail "${label} has no arm64 header"
	fi
	banner_line="$(strings "${img}" | grep -m1 '^Linux version .* #[0-9]')"
	case "${banner_line}" in
		"Linux version ${rel} "*) verify_ok "${label} is ${rel}" ;;
		*) verify_fail "${label} is not ${rel}: ${banner_line}" ;;
	esac
	image_rt=0
	[[ "${banner_line}" == *PREEMPT_RT* ]] && image_rt=1
	if [ "${image_rt}" = "${want_rt}" ]; then
		verify_ok "${label} PREEMPT_RT=${image_rt}, as the variant asks"
	else
		verify_fail "${label} PREEMPT_RT=${image_rt}, the variant asks for ${want_rt}"
	fi
	if [ -f "${tree}" ]; then
		if cmp -s "${tree}" "${img}"; then
			verify_ok "${label} is the current kernel build"
		else
			verify_fail "${label} differs from ${tree}. Run: ./build.sh ${BOARD}${KERNEL_VARIANT:+ --variant ${KERNEL_VARIANT}}"
		fi
	fi
}

verify_module_tree() {
	local dest="$1" rel="$2" want_rt="$3" root="$1/usr/lib/modules" d ko n listed bad=0 magic
	local trees=()

	verify_section "Modules"
	mapfile -t trees < <(find "${root}" -mindepth 1 -maxdepth 1 -type d -printf '%f\n' 2>/dev/null)
	if [ ! -d "${root}/${rel}" ]; then
		verify_fail "no usr/lib/modules/${rel}"
		return
	fi
	for d in "${trees[@]}"; do
		[ "${d}" = "${rel}" ] || verify_fail "stale module tree usr/lib/modules/${d}"
	done
	n="$(find "${root}/${rel}" -name '*.ko' | wc -l)"
	if [ -s "${root}/${rel}/modules.dep" ]; then
		listed="$(wc -l < "${root}/${rel}/modules.dep")"
		if [ "${listed}" = "${n}" ]; then
			verify_ok "${n} modules, all in modules.dep"
		else
			verify_fail "${n} modules but ${listed} in modules.dep: depmod is stale"
		fi
	else
		verify_fail "modules.dep missing or empty: depmod did not run"
	fi
	while IFS= read -r -d '' ko; do
		magic="$(modinfo -F vermagic "${ko}" 2>/dev/null)"
		case "${magic}" in "${rel} "*) ;; *) bad=$((bad + 1)); [ "${bad}" -gt 10 ] || verify_note "${ko#"${root}/${rel}/"}: vermagic '${magic}'"; continue ;; esac
		case "${magic}" in
			*preempt_rt*) [ "${want_rt}" = 1 ] || { bad=$((bad + 1)); [ "${bad}" -gt 10 ] || verify_note "${ko#"${root}/${rel}/"}: PREEMPT_RT module"; } ;;
			*) [ "${want_rt}" = 0 ] || { bad=$((bad + 1)); [ "${bad}" -gt 10 ] || verify_note "${ko#"${root}/${rel}/"}: not a PREEMPT_RT module"; } ;;
		esac
	done < <(find "${root}/${rel}" -name '*.ko' -print0)
	if [ "${bad}" = 0 ]; then
		verify_ok "every module's vermagic is ${rel}"
	else
		verify_fail "${bad} module(s) not built for this kernel$([ "${bad}" -le 10 ] || echo ' (first 10 listed)')"
	fi
}

target_verify() {
	local dest="${DEPLOY_DIR}" rel want_rt=0 v from=""

	[ -z "${1:-}" ] || [ "$1" = all ] || die "verify takes no sub-command"
	VERIFY_PASS=0 VERIFY_FAIL=0

	verify_section "Deploy tree ${dest}"
	[ -f "${dest}/${DEPLOY_MARKER}" ] || die "no deploy tree in ${dest}. Build one with: ./build.sh ${BOARD}${KERNEL_VARIANT:+ --variant ${KERNEL_VARIANT}}"
	rel="$(deploy_info release)"
	v="$(deploy_info variant)"
	# verify and install act on what is built. Nobody named a variant, so
	# take the one of the deploy tree.
	if [ "${VARIANT_GIVEN:-0}" = 0 ]; then
		from=", the variant of the deploy tree"
		if [ -n "${v}" ] && [ "${v}" != none ]; then
			KERNEL_VARIANT="${v}"
			variant_resolve || exit 1
			VARIANT_GIVEN=0
		fi
	fi
	variant_is_rt && want_rt=1
	[ "$(deploy_info board)" = "${BOARD}" ] && verify_ok "board ${BOARD}" ||
		verify_fail "deploy tree is for board '$(deploy_info board)'"
	if [ "${v}" = "${KERNEL_VARIANT:-none}" ]; then
		verify_ok "variant ${v}${from}"
	else
		verify_fail "deploy tree is variant '${v}', not '${KERNEL_VARIANT:-none}' (--variant)"
	fi
	if [ -z "${rel}" ] || [ "${rel}" = "not deployed" ]; then
		verify_fail "no kernel in the deploy tree"
		rel=""
	else
		verify_ok "release ${rel}"
		if [ -f "${dest}/boot/Image" ]; then
			verify_section "Kernel"
			verify_kernel_image "${dest}/boot/Image" boot/Image "${rel}" "${want_rt}"
			verify_dtbs "${dest}"
		fi
		verify_module_tree "${dest}" "${rel}" "${want_rt}"
	fi

	if declare -F hook_verify >/dev/null; then
		hook_verify "${dest}" "${rel}" "${want_rt}"
	fi

	verify_section "Result"
	echo "  ${VERIFY_PASS} passed, ${VERIFY_FAIL} failed"
	[ "${VERIFY_FAIL}" = 0 ]
}
