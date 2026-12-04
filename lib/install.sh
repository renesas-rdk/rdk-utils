# shellcheck shell=bash
# The 'install' target copies DEPLOY_DIR onto the rootfs of a running board
# over ssh.
#
#   ./build.sh <board> install <user@host> [--reboot] [--password <pw>]
#              [--port <n>] [--wait <seconds>] [--dry-run] [--check]
#   ./build.sh <board> install <user@host> --restore [<backup>] [--reboot] ...
#
# verify must pass first. Paths that match INSTALL_EXCLUDE are not copied.
# Before install changes the board, it saves every file it replaces, and the
# whole /usr/lib/modules/<release> if it exists, on this PC in
# WORKSPACE_DIR/backup/<time>/. It then replaces that module tree as a whole,
# so no module of an earlier build stays. --restore copies a backup back,
# the newest one by default. The password comes from SSHPASS or --password
# and is never stored. Without a password install uses ssh keys and
# passwordless sudo.

install_usage() {
	die "usage: ./build.sh ${BOARD} install <user@host> [--reboot] [--password <pw>] [--port <n>] [--wait <seconds>] [--dry-run] [--check] [--restore [<backup>]]"
}

install_backup_root() { echo "${WORKSPACE_DIR}/backup"; }

# Print the paths from stdin that match no INSTALL_EXCLUDE glob. The paths
# that match one go to <file>.
install_filter() {
	local f g
	: > "$1"
	while IFS= read -r f; do
		for g in "${INSTALL_EXCLUDE[@]}"; do
			# shellcheck disable=SC2053
			[[ "${f}" == ${g} ]] && { echo "${f}" >> "$1"; continue 2; }
		done
		echo "${f}"
	done
}

# ssh to the board, never prompting.
install_ssh() {
	local opts=(-o StrictHostKeyChecking=no -o UserKnownHostsFile=/dev/null -o LogLevel=ERROR
		-o ConnectTimeout=10 -o ServerAliveInterval=5 -o ServerAliveCountMax=3 -p "${INSTALL_PORT}")
	if [ -n "${SSHPASS:-}" ]; then
		sshpass -e ssh "${opts[@]}" "${INSTALL_HOST}" "$@"
	else
		ssh -o BatchMode=yes "${opts[@]}" "${INSTALL_HOST}" "$@"
	fi
}

# Run a shell command line as root on the board. The sudo password goes on stdin.
install_root() {
	if [ -n "${SSHPASS:-}" ]; then
		printf '%s\n' "${SSHPASS}" | install_ssh "sudo -S -p '' sh -c $(printf '%q' "$1")"
	else
		install_ssh "sudo -n sh -c $(printf '%q' "$1")" </dev/null
	fi
}

# Log in and become root before anything is packed or copied. Sets INSTALL_HOME.
install_access() {
	local out
	out="$(install_ssh 'echo "$HOME"; uname -r' </dev/null 2>&1)" ||
		die "cannot log in to ${INSTALL_HOST} (port ${INSTALL_PORT}): $(printf '%s\n' "${out:-no answer}" | tr -d '\r' | tail -n 1)"
	INSTALL_HOME="$(printf '%s\n' "${out}" | sed -n 1p)"
	echo "Board runs $(printf '%s\n' "${out}" | sed -n 2p)"
	install_root true >/dev/null 2>&1 ||
		die "logged in to ${INSTALL_HOST}, but sudo failed: wrong password, or no passwordless sudo for a key login"
}

# The script that runs as root on the board. 'backup' packs what the install
# will replace in <work dir>/backup, and 'apply' extracts, runs depmod and
# checks. Its arguments are <backup|apply> <work dir>. The work dir holds
# payload.tar, files.txt with paths relative to /, modules.txt with the
# releases, and sha256.txt with absolute paths.
install_remote_script() {
	cat <<'EOF'
set -eu
M="$1" W="$2" B="$2/backup"
cd /
if [ "$M" = backup ]; then
mkdir -p "$B"
: > "$B/old-files.txt"
: > "$B/new-files.txt"
# Module trees are saved or removed as a whole, below.
while IFS= read -r f; do
	case "$f" in usr/lib/modules/*) continue ;; esac
	if [ -e "/$f" ] || [ -L "/$f" ]; then echo "$f" >> "$B/old-files.txt"; else echo "$f" >> "$B/new-files.txt"; fi
done < "$W/files.txt"
while IFS= read -r r; do
	[ ! -d "/usr/lib/modules/$r" ] || echo "usr/lib/modules/$r" >> "$B/old-files.txt"
done < "$W/modules.txt"
cp "$W/modules.txt" "$B/modules.txt"
[ ! -s "$B/old-files.txt" ] || tar -czf "$B/files.tar.gz" -C / -T "$B/old-files.txt"
cat > "$B/restore.sh" <<'RESTORE'
# Runs as root on the board, from a copy of this directory. Use
# './build.sh <board> install <user@host> --restore' to run it.
set -eu
B="$(cd "$(dirname "$0")" && pwd)"
cd /
while IFS= read -r f; do rm -f "/$f"; done < "$B/new-files.txt"
while IFS= read -r r; do rm -rf "/usr/lib/modules/$r"; done < "$B/modules.txt"
[ ! -f "$B/files.tar.gz" ] || tar -xzpf "$B/files.tar.gz" -C / --keep-directory-symlink
sync
echo "restored $(wc -l < "$B/old-files.txt") saved paths, removed $(wc -l < "$B/new-files.txt") new files"
RESTORE
( cd "$B" && sha256sum -- * > "$W/backup.sha256" && mv "$W/backup.sha256" sha256.txt )
echo "backup: $(wc -l < "$B/old-files.txt") paths saved, $(wc -l < "$B/new-files.txt") new"
exit 0
fi
# A module that the new build no longer has would still load.
while IFS= read -r r; do [ -z "$r" ] || rm -rf "/usr/lib/modules/$r"; done < "$W/modules.txt"
tar -xf "$W/payload.tar" -C / --no-overwrite-dir --keep-directory-symlink
while IFS= read -r r; do depmod "$r"; done < "$W/modules.txt"
sync
sha256sum -c --quiet "$W/sha256.txt"
echo "installed and checked $(wc -l < "$W/files.txt") files"
EOF
}

# Reboot the board and wait until it is back. <hint> ends the error message.
install_reboot() {
	local bootid
	log "Rebooting ${INSTALL_HOST}"
	bootid="$(install_boot_id)"
	install_root 'nohup sh -c "sleep 2; reboot" >/dev/null 2>&1 &' >/dev/null
	install_wait_ssh "${bootid}" || die "${INSTALL_HOST} did not come back within ${INSTALL_WAIT}s. $1"
}

# Copy the backup <name>, or the newest one, back onto the board.
install_restore() {
	local name="$1" reboot="$2" root dir work
	root="$(install_backup_root)"
	[ -n "${name}" ] || name="$(ls -1 "${root}" 2>/dev/null | sort | tail -n 1)"
	[ -n "${name}" ] || die "no backup in ${root}"
	dir="${root}/$(basename "${name}")"
	[ -f "${dir}/restore.sh" ] || die "no backup ${dir}. There are: $(ls -1 "${root}" 2>/dev/null | tr '\n' ' ')"
	( cd "${dir}" && sha256sum -c --quiet sha256.txt ) || die "the backup ${dir} is damaged"
	log "Restoring ${dir} on ${INSTALL_HOST}"
	sed 's/^/  /' "${dir}/info.txt"
	work="${INSTALL_HOME}/.rdk-restore-$(date +%Y%m%d-%H%M%S)"
	tar -cf - -C "${dir}" . |
		install_ssh "mkdir -p '${work}' && tar -xf - -C '${work}'" || die "upload to ${INSTALL_HOST} failed"
	install_root "sh '${work}/restore.sh'" || die "restore on ${INSTALL_HOST} failed. Work files left in ${work}"
	install_ssh "rm -rf '${work}'" </dev/null
	if [ "${reboot}" = 0 ]; then
		echo "Restored; ${INSTALL_HOST} runs the old kernel after a reboot."
		return 0
	fi
	install_reboot "The backup is still in ${dir}"
	echo "Board runs $(install_ssh 'uname -r' </dev/null)"
}

install_boot_id() { install_ssh 'cat /proc/sys/kernel/random/boot_id' </dev/null 2>/dev/null; }

# Wait until the board answers with another boot id than <id>, so the sshd of
# the old boot is not taken for the new one.
install_wait_ssh() {
	local old="$1" i=0 now
	while [ "${i}" -lt "${INSTALL_WAIT}" ]; do
		now="$(install_boot_id)"
		[ -z "${now}" ] || [ "${now}" = "${old}" ] || { echo "board back after ~${i}s"; return 0; }
		sleep 5; i=$((i + 5))
	done
	[ -z "${now}" ] || echo "Error: ${INSTALL_HOST} answers, but it did not reboot" >&2
	return 1
}

# After a reboot, check the running kernel and its modules.
install_check_board() {
	local rel="$1" now build want f m loaded rc=0
	now="$(install_ssh 'uname -r' </dev/null)"
	build="$(install_ssh 'uname -v' </dev/null)"
	install_ssh 'uname -a' </dev/null
	if [ "${now}" = "${rel}" ]; then
		echo "  ok    running ${rel}"
	else
		echo "  FAIL  running ${now}, expected ${rel}"
		return 1
	fi
	# Every build has the same release. The build number and date tell them apart.
	want="$(deploy_info Image)"
	case "${want}" in
		"Linux version "*)
			if [ -n "${build}" ] && [ "${want%"${build}"}" != "${want}" ]; then
				echo "  ok    it is the installed build (${build})"
			else
				echo "  FAIL  the board runs another build of ${rel}: ${build}"
				echo "        installed: ${want##*) }"
				echo "        Does the board load its kernel from another partition or device?"
				return 1
			fi
			;;
	esac
	loaded="$(install_ssh "cat /proc/modules" </dev/null | cut -d' ' -f1)"
	# Every module that modules-load.d names must be loaded.
	for f in "${DEPLOY_DIR}"/usr/lib/modules-load.d/*.conf; do
		[ -e "${f}" ] || continue
		while read -r m; do
			case "${m}" in ""|\#*) continue ;; esac
			if grep -qx "${m//-/_}" <<<"${loaded}"; then
				echo "  ok    ${m} loaded"
			else
				echo "  FAIL  ${m} not loaded ($(basename "${f}"))"
				rc=1
			fi
		done < "${f}"
	done
	return "${rc}"
}

target_install() {
	local host="${1:-}" reboot=0 dry=0 check=0 restore=0 name="" rel stamp work backup tmp running n
	INSTALL_PORT=22 INSTALL_WAIT=360

	case "${host}" in ""|all|-*) install_usage ;; esac
	shift
	while [ $# -gt 0 ]; do
		case "$1" in
			--reboot)     reboot=1 ;;
			--dry-run)    dry=1 ;;
			--check)      check=1 ;;
			--restore)    restore=1
			              case "${2:-}" in ""|--*) ;; *) name="$2"; shift ;; esac ;;
			--password)   [ $# -ge 2 ] || install_usage; export SSHPASS="$2"; shift ;;
			--password=*) export SSHPASS="${1#*=}" ;;
			--port)       [ $# -ge 2 ] || install_usage; INSTALL_PORT="$2"; shift ;;
			--wait)       [ $# -ge 2 ] || install_usage; INSTALL_WAIT="$2"; shift ;;
			*)            install_usage ;;
		esac
		shift
	done
	INSTALL_HOST="${host}"
	[ -z "${SSHPASS:-}" ] || command -v sshpass >/dev/null 2>&1 || die "sshpass not installed: sudo apt install sshpass"
	if [ "${dry}" = 0 ] || [ "${check}" = 1 ]; then
		install_access
		[ "${check}" = 0 ] || { echo "Login and sudo on ${host} work."; return 0; }
	fi
	[ "${restore}" = 0 ] || { install_restore "${name}" "${reboot}"; return; }

	VERIFY_FOR_INSTALL=1 target_verify || die "verify failed: nothing was copied to ${host}"
	rel="$(deploy_info release)"
	echo
	log "Installing ${DEPLOY_DIR} on ${host}"

	tmp="$(mktemp -d)" || exit 1
	INSTALL_TMP="${tmp}"
	trap 'rm -rf "${INSTALL_TMP}"' EXIT
	( cd "${DEPLOY_DIR}" &&
	  find . -mindepth 1 \( -type f -o -type l \) ! -path "./${DEPLOY_MARKER}" -printf '%P\n' | sort |
		install_filter "${tmp}/excluded.txt" > "${tmp}/files.txt" &&
	  { find usr/lib/modules -mindepth 1 -maxdepth 1 -type d -printf '%f\n' 2>/dev/null; true; } > "${tmp}/modules.txt" &&
	  xargs -d '\n' -a "${tmp}/files.txt" sha256sum -- > "${tmp}/sha256.txt" &&
	  tar -cf "${tmp}/payload.tar" --owner=0 --group=0 --numeric-owner -T "${tmp}/files.txt" ) || die "cannot pack ${DEPLOY_DIR}"
	# sha256sum on the board runs from /.
	sed -i 's|  |  /|' "${tmp}/sha256.txt"
	install_remote_script > "${tmp}/apply.sh"
	echo "$(wc -l < "${tmp}/files.txt") files, $(du -h "${tmp}/payload.tar" | cut -f1); modules: $(tr '\n' ' ' < "${tmp}/modules.txt")"
	[ ! -s "${tmp}/excluded.txt" ] || echo "Not copied (INSTALL_EXCLUDE): $(tr '\n' ' ' < "${tmp}/excluded.txt")"
	if [ "${dry}" = 1 ]; then
		sed 's/^/  /' "${tmp}/files.txt" | grep -v '^  usr/lib/modules/'
		echo "  usr/lib/modules/...: $(grep -c '^usr/lib/modules/' "${tmp}/files.txt") files"
		echo "Dry run: nothing was copied."
		return 0
	fi

	stamp="$(date +%Y%m%d-%H%M%S)"
	work="${INSTALL_HOME}/.rdk-install-${stamp}"
	backup="$(install_backup_root)/${stamp}"
	tar -cf - -C "${tmp}" payload.tar files.txt modules.txt sha256.txt apply.sh |
		install_ssh "mkdir -p '${work}' && tar -xf - -C '${work}'" || die "upload to ${host} failed"

	# The backup comes to this PC before anything on the board changes.
	running="$(install_ssh 'uname -r; uname -v' </dev/null | tr '\n' ' ')"
	mkdir -p "${backup}" || die "cannot create ${backup}"
	if ! { install_root "sh '${work}/apply.sh' backup '${work}'" &&
	       install_root "tar -cf - -C '${work}/backup' ." | tar -xf - -C "${backup}" &&
	       ( cd "${backup}" && sha256sum -c --quiet sha256.txt ); }; then
		rm -rf "${backup}"
		install_root "rm -rf '${work}'"
		die "cannot back up ${host}: nothing on the board was changed"
	fi
	printf 'board: %s\nhost: %s\ntime: %s\nit ran: %s\n' "${BOARD}" "${host}" "${stamp}" "${running% }" > "${backup}/info.txt"
	( cd "${backup}" && sha256sum -- info.txt >> sha256.txt )
	n="$(ls -1 "$(install_backup_root)" | wc -l)"
	echo "Backup: ${backup} ($(du -sh "${backup}" | cut -f1); ${n} backups use $(du -sh "$(install_backup_root)" | cut -f1), remove the old ones with rm -rf)"

	install_root "sh '${work}/apply.sh' apply '${work}'" ||
		die "install on ${host} failed; nothing was rebooted. Work files left in ${work}. Go back with: ./build.sh ${BOARD} install ${host} --restore"
	install_root "rm -rf '${work}'"
	echo "Go back: ./build.sh ${BOARD} install ${host} --restore --reboot"

	if [ "${reboot}" = 0 ]; then
		echo "Installed; ${host} runs the new kernel after a reboot."
		return 0
	fi
	install_reboot "The files it replaced are in ${backup}"
	install_check_board "${rel}"
}
