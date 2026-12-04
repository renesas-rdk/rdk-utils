# shellcheck shell=bash
# doctor reports every missing host tool at once and returns non-zero if any
# is missing. On a terminal it then offers to install the missing packages.

# Packages the last cmd_doctor found missing.
DOCTOR_PKGS=()

# The Debian or Ubuntu package that provides a tool, for the install hint.
declare -gA DOCTOR_PKG=(
	[make]=make [gcc]=gcc [bc]=bc [bison]=bison [flex]=flex [perl]=perl [git]=git
	[curl]=curl [tar]=tar [bzip2]=bzip2 [xz]=xz-utils [gzip]=gzip [patch]=patch
	[cpio]=cpio [depmod]=kmod [modinfo]=kmod [strings]=binutils [python3]=python3
	[sha256sum]=coreutils [dialog]=dialog [mkimage]=u-boot-tools [dtc]=device-tree-compiler
	[fdtoverlay]=device-tree-compiler [unzip]=unzip [swig]=swig [srec_cat]=srecord
	[rsync]=rsync [dumpimage]=u-boot-tools [file]=file [python3-config]=python3-dev [aarch64-linux-gnu-gcc]=gcc-aarch64-linux-gnu
)

DOCTOR_TOOLS=(git make gcc bc bison flex perl curl tar bzip2 xz gzip patch cpio
	sha256sum depmod modinfo strings python3)

doctor_has() {
	command -v "$1" >/dev/null 2>&1 && return 0
	# depmod and similar tools are in /usr/sbin, which is not on the PATH of
	# every non-root user.
	[ -x "/usr/sbin/$1" ] || [ -x "/sbin/$1" ]
}

doctor_header() { echo "#include <$1>" | gcc -E -x c - >/dev/null 2>&1; }

# doctor [board] checks the shared tools, and CROSS_COMPILE and HOST_TOOLS of
# the board. Without a board it checks every board.
cmd_doctor() {
	local boards=() b t h missing=() pkgs=() tools=() headers=() pymods=() avail
	if [ -n "${1:-}" ]; then
		board_exists "$1" || die "unknown board '$1'"
		boards=("$1")
	else
		mapfile -t boards < <(board_names)
	fi

	tools=("${DOCTOR_TOOLS[@]}")
	for b in "${boards[@]}"; do
		mapfile -t -O "${#tools[@]}" tools < <(
			board_load "${b}" >/dev/null
			echo "${CROSS_COMPILE}gcc"
			printf '%s\n' "${HOST_TOOLS[@]}"
		)
	done
	mapfile -t tools < <(printf '%s\n' "${tools[@]}" | awk 'NF && !seen[$0]++')
	# "<header>|<package>" records of every board's HOST_HEADERS.
	for b in "${boards[@]}"; do
		mapfile -t -O "${#headers[@]}" headers < <(board_load "${b}" >/dev/null; printf '%s\n' "${HOST_HEADERS[@]}")
	done
	mapfile -t headers < <(printf '%s\n' "${headers[@]}" | awk 'NF && !seen[$0]++')
	# "<module>|<package>" records of every board's HOST_PYTHON.
	for b in "${boards[@]}"; do
		mapfile -t -O "${#pymods[@]}" pymods < <(board_load "${b}" >/dev/null; printf '%s\n' "${HOST_PYTHON[@]}")
	done
	mapfile -t pymods < <(printf '%s\n' "${pymods[@]}" | awk 'NF && !seen[$0]++')

	echo "Host tools${1:+ for $1}:"
	for t in "${tools[@]}"; do
		if doctor_has "${t}"; then
			printf '  ok       %s\n' "${t}"
		else
			printf '  MISSING  %s\n' "${t}"
			missing+=("${t}")
			pkgs+=("${DOCTOR_PKG[${t}]:-${t}}")
		fi
	done
	if doctor_header openssl/opensslv.h; then
		echo "  ok       OpenSSL headers"
	else
		echo "  MISSING  OpenSSL headers"
		missing+=(openssl-headers)
		pkgs+=(libssl-dev)
	fi
	if doctor_header gelf.h; then
		echo "  ok       libelf headers"
	else
		echo "  MISSING  libelf headers"
		missing+=(libelf-headers)
		pkgs+=(libelf-dev)
	fi
	for h in "${headers[@]}"; do
		if doctor_header "${h%%|*}"; then
			echo "  ok       ${h%%|*}"
		else
			echo "  MISSING  ${h%%|*}"
			missing+=("${h%%|*}")
			pkgs+=("${h#*|}")
		fi
	done
	for h in "${pymods[@]}"; do
		if python3 -c "import ${h%%|*}" 2>/dev/null; then
			echo "  ok       python3 module ${h%%|*}"
		else
			echo "  MISSING  python3 module ${h%%|*}"
			missing+=("python3:${h%%|*}")
			pkgs+=("${h#*|}")
		fi
	done
	if doctor_has dialog; then
		echo "  ok       dialog (menu)"
	else
		echo "  optional dialog missing: no interactive menu (sudo apt install dialog)"
	fi
	if doctor_has ccache; then
		echo "  ok       ccache (faster rebuilds)"
	else
		echo "  optional ccache missing: a build after 'clean' compiles everything again (sudo apt install ccache)"
	fi

	mkdir -p "${RDK_ROOT}/workspace" 2>/dev/null
	avail="$(df -Pk "${WORKSPACE_ROOT:-${RDK_ROOT}/workspace}" 2>/dev/null | awk 'NR==2 {print int($4/1048576)}')"
	if [ -n "${avail}" ]; then
		if [ "${avail}" -lt 30 ]; then
			echo "  LOW      ${avail} GiB free for the workspace (a board needs about 30 GiB)"
		else
			echo "  ok       ${avail} GiB free for the workspace"
		fi
	fi

	DOCTOR_PKGS=()
	if [ "${#missing[@]}" -gt 0 ]; then
		mapfile -t DOCTOR_PKGS < <(printf '%s\n' "${pkgs[@]}" | awk '!seen[$0]++')
		echo
		echo "Missing: ${missing[*]}"
		echo "Install on Ubuntu: sudo apt install ${DOCTOR_PKGS[*]}"
		return 1
	fi
	echo
	echo "All required host tools found."
}

# Show the packages in DOCTOR_PKGS and install them once the user agrees.
# It asks only on a terminal. -y or --yes (ASSUME_YES=1) installs without asking.
doctor_install() {
	local cmd answer
	[ "${#DOCTOR_PKGS[@]}" -gt 0 ] || return 1
	command -v apt-get >/dev/null 2>&1 || return 1
	cmd=(apt-get install -y "${DOCTOR_PKGS[@]}")
	[ "$(id -u)" = 0 ] || cmd=(sudo "${cmd[@]}")

	if [ "${ASSUME_YES:-0}" != 1 ]; then
		[ -t 0 ] && [ -t 1 ] || return 1
		echo
		echo "Packages to install (${#DOCTOR_PKGS[@]}):"
		printf '  %s\n' "${DOCTOR_PKGS[@]}"
		echo "Command: ${cmd[*]}"
		read -r -p "Install them now? [y/N] " answer
		case "${answer}" in
			[yY] | [yY][eE][sS]) ;;
			*) echo "Nothing installed."; return 1 ;;
		esac
	fi
	echo "Running: ${cmd[*]}"
	"${cmd[@]}"
}

# doctor_ensure [--brief] [board] checks, offers to install what is missing,
# then checks again. --brief prints only the missing items.
doctor_ensure() {
	local brief=0 report rc
	[ "${1:-}" = --brief ] && { brief=1; shift; }
	report="$(mktemp)"
	cmd_doctor "${1:-}" > "${report}"
	rc=$?
	if [ "${brief}" = 1 ]; then
		grep -E '^  MISSING|^Missing|^Install' "${report}" >&2
	else
		cat "${report}"
	fi
	rm -f "${report}"
	[ "${rc}" = 0 ] && return 0

	doctor_install || return 1
	echo
	cmd_doctor "${1:-}" | grep -E '^  MISSING|^Missing|^All required'
	return "${PIPESTATUS[0]}"
}
