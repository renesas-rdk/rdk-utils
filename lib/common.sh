# shellcheck shell=bash
# Shared helpers for messages, paths, downloads, patches and git sources.
# build.sh sources this file. boards/<board>/targets/*.sh and
# boards/<board>/modules/*.sh can call every function in it.

log()  { echo "==> $*"; }
info() { echo "    $*"; }
warn() { echo "Warning: $*" >&2; }
die()  { echo "Error: $*" >&2; exit 1; }

# Say that <label> builds from sources the user changed. 'all' and the menu
# repeat these lines at the end of a run.
note_modified() {
	echo "Modified source: $1: $2"
	[ -z "${RDK_NOTES:-}" ] || echo "$1: $2" >> "${RDK_NOTES}"
}

# Say what the user must do or know after this build. 'all' and the menu
# repeat these lines at the end of a run.
note_important() {
	echo "Important: $*"
	[ -z "${RDK_IMPORTANT:-}" ] || echo "$*" >> "${RDK_IMPORTANT}"
}

# Compile through ccache when it is installed, so a build after 'clean' or
# after a change of the kernel variant takes most objects from the cache.
# ccache runs for a compiler that is called through a link to it. Put a
# directory of such links first in PATH, one link per compiler that is
# installed. USE_CCACHE=0 turns this off.
ccache_setup() {
	local bin dir="${WORKSPACE_ROOT}/.ccache-bin" c
	[ "${USE_CCACHE:-1}" != 0 ] || return 0
	bin="$(command -v ccache 2>/dev/null)" || return 0
	case ":${PATH}:" in *":${dir}:"*) return 0 ;; esac
	mkdir -p "${dir}" 2>/dev/null || return 0
	for c in "${CROSS_COMPILE:-}gcc" "${CROSS_COMPILE:-}g++" gcc g++ cc c++; do
		if command -v "${c}" >/dev/null 2>&1; then
			ln -sfn "${bin}" "${dir}/${c}"
		else
			rm -f "${dir}/${c}"
		fi
	done
	export PATH="${dir}:${PATH}"
}

banner() {
	echo '|============================================|'
	printf '| %-42s |\n' "$*"
	echo '|============================================|'
}

# Absolute form of a path that may not exist yet. Paths from the environment may
# be relative to the directory build.sh was started from.
abspath() { realpath -m -- "$1"; }

jobs_count() { echo "${JOBS:-$(nproc)}"; }

# Download <url> into DOWNLOAD_DIR as <name>, check it against the pinned
# sha256 and echo the path. A file:// URL is copied, which is how the
# proprietary tarballs in vendor/ get there.
fetch_file() {
	local url="$1" sha="$2" name="${3:-}" out got

	[ -n "${name}" ] || name="$(basename "${url%%[?;]*}")"
	out="${DOWNLOAD_DIR}/${name}"
	mkdir -p "${DOWNLOAD_DIR}" || return 1
	if [ ! -f "${out}" ] || [ "$(sha256sum "${out}" | cut -d' ' -f1)" != "${sha}" ]; then
		case "${url}" in
			file://*)
				if [ ! -f "${url#file://}" ]; then
					echo "Error: ${url#file://} not found" >&2
					return 1
				fi
				cp "${url#file://}" "${out}" || return 1
				;;
			*)
				echo "Downloading ${url}" >&2
				curl -fsSL -o "${out}" "${url}" || return 1
				;;
		esac
	fi

	got="$(sha256sum "${out}" | cut -d' ' -f1)"
	if [ "${got}" != "${sha}" ]; then
		echo "Error: checksum mismatch for ${out}" >&2
		echo "       expected ${sha}" >&2
		echo "       got      ${got}" >&2
		return 1
	fi
	echo "${out}"
}

# Apply the patches of <patch dir> to <dir> in the order of its series file,
# not in alphabetical order.
apply_series() {
	local pdir="$1" dir="$2" strip="${3:-1}" p

	[ -f "${pdir}/series" ] || return 0
	while read -r p; do
		[ -z "${p}" ] && continue
		case "${p}" in \#*) continue ;; esac
		if ! patch -p"${strip}" -d "${dir}" --no-backup-if-mismatch -i "${pdir}/${p}" >/dev/null; then
			echo "Error: failed to apply ${pdir}/${p}" >&2
			return 1
		fi
		echo "  applied ${p}"
	done < "${pdir}/series"
}

#-----------------------------------------------------------------------------
# Git sources
#-----------------------------------------------------------------------------
# Only the pinned commit is fetched. A clone that the user made deeper, with
# "git fetch --unshallow", stays as deep as it is.

# Make commit <rev>, a full SHA, available in <dir>.
git_fetch_rev() {
	local dir="$1" rev="$2"

	git -C "${dir}" cat-file -e "${rev}^{commit}" 2>/dev/null && return 0
	echo "Fetching ${rev} from $(git -C "${dir}" remote get-url origin)"
	git -C "${dir}" fetch -q --depth 1 origin "${rev}"
}

# True when tracked files have changes. Untracked build output does not count.
git_is_dirty() {
	[ -n "$(git -C "$1" status --porcelain --untracked-files=no 2>/dev/null)" ]
}

# True when HEAD of <dir> has commits on top of <rev>.
git_is_ahead() {
	[ "$(git -C "$1" rev-parse -q --verify HEAD 2>/dev/null)" != "$2" ] &&
		git -C "$1" merge-base --is-ancestor "$2" HEAD 2>/dev/null
}

# The local work in <dir> on top of <rev>, as "2 local commits, 3 changed files".
git_local_summary() {
	local dir="$1" rev="$2" n=0 m s=""
	! git_is_ahead "${dir}" "${rev}" || n="$(git -C "${dir}" rev-list --count "${rev}..HEAD" 2>/dev/null)"
	m="$(git -C "${dir}" status --porcelain --untracked-files=no 2>/dev/null | wc -l)"
	[ "${n:-0}" = 0 ] || s="${n} local commit(s)"
	[ "${m}" = 0 ] || s+="${s:+, }${m} changed file(s)"
	echo "${s}"
}

# Say which commit of <dir> is built, as
# 'Source: <label>: a237453e735d "<subject>" (branch test)'.
# The menu shows this line while the build runs.
git_show_head() {
	local dir="$1" label="$2" sha branch subject
	sha="$(git -C "${dir}" rev-parse -q --verify --short=12 HEAD 2>/dev/null)" || return 0
	branch="$(git -C "${dir}" symbolic-ref -q --short HEAD 2>/dev/null)"
	subject="$(git -C "${dir}" log -1 --format=%s 2>/dev/null | cut -c1-60)"
	[ -n "${branch}" ] && branch="branch ${branch}" || branch="no branch"
	echo "Source: ${label}: ${sha} \"${subject}\" (${branch})"
}

# True when commit <rev> of <dir> came from the server: a fetch of that one
# commit, or a commit that a remote branch or a tag contains. A commit the user
# made is neither.
git_is_fetched_commit() {
	grep -qx "$2" "$1/.git/shallow" 2>/dev/null ||
		[ -n "$(git -C "$1" for-each-ref --count=1 --contains "$2" refs/remotes refs/tags 2>/dev/null)" ]
}

# Make <dir> a checkout of <url> at the commit <rev>. Clone it if it is
# missing. The user's work is never thrown away. Changed files and commits on
# top of <rev> are built as they are, with a note. Work that is not based on
# <rev> stops the build.
git_ensure_rev() {
	local dir="$1" url="$2" rev="$3" label="$4" have origin last

	[ -n "${url}" ] && [ -n "${rev}" ] || { echo "Error: ${label} has no URL or no pinned commit in board.conf" >&2; return 1; }
	if [ ! -d "${dir}/.git" ]; then
		if [ -e "${dir}" ] && [ -n "$(ls -A "${dir}" 2>/dev/null)" ]; then
			echo "Error: ${dir} exists but is not a git clone. Remove it." >&2
			return 1
		fi
		mkdir -p "$(dirname "${dir}")" || return 1
		echo "Cloning ${label}: ${url} at ${rev}"
		git init -q "${dir}" && git -C "${dir}" remote add origin "${url}" || return 1
	fi

	# The URL changed since the clone, for example when a fork moved. Repoint origin.
	origin="$(git -C "${dir}" remote get-url origin 2>/dev/null)"
	if [ "${origin}" != "${url}" ]; then
		echo "${label}: origin was ${origin:-unset}, repointing to ${url}"
		# set-url keeps the branches already fetched from the old URL.
		git -C "${dir}" remote set-url origin "${url}" 2>/dev/null ||
			git -C "${dir}" remote add origin "${url}" || return 1
	fi

	have="$(git -C "${dir}" rev-parse -q --verify HEAD 2>/dev/null)"
	# The commit this tool checked out last. HEAD somewhere else is the user's.
	last="$(git -C "${dir}" config --local --get rdk.pin 2>/dev/null)"
	if [ "${have}" = "${rev}" ]; then
		git -C "${dir}" config --local rdk.pin "${rev}"
		git_show_head "${dir}" "${label}"
		! git_is_dirty "${dir}" ||
			note_modified "${label}" "$(git_local_summary "${dir}" "${rev}") in ${dir}"
		return 0
	fi
	if [ -n "${have}" ] && git_is_ahead "${dir}" "${rev}"; then
		git_show_head "${dir}" "${label}"
		note_modified "${label}" "$(git_local_summary "${dir}" "${rev}") in ${dir}"
		return 0
	fi
	# HEAD is not where this tool left it. A tree from before the tool recorded
	# that is the user's when HEAD is a commit that no server sent.
	if [ -n "${have}" ] && ! git_is_dirty "${dir}" &&
		{ { [ -n "${last}" ] && [ "${have}" != "${last}" ]; } ||
		  { [ -z "${last}" ] && ! git_is_fetched_commit "${dir}" "${have}"; }; }; then
		echo "Error: ${label} in ${dir} is at ${have}," >&2
		echo "       which is your own commit and is not based on the pinned ${rev}." >&2
		echo "       Nothing was changed. Rebase your commits onto the pinned commit." >&2
		return 1
	fi
	if [ -n "${have}" ] && git_is_dirty "${dir}"; then
		echo "Error: ${label} in ${dir} has local changes and is at" >&2
		echo "       ${have}, not at the pinned ${rev}." >&2
		echo "       Nothing was changed. Stash your changes, build, and apply them again." >&2
		return 1
	fi
	git_fetch_rev "${dir}" "${rev}" || return 1
	echo "${label}: checking out ${rev}"
	git -C "${dir}" checkout -q --detach "${rev}" &&
		git -C "${dir}" config --local rdk.pin "${rev}" &&
		git_show_head "${dir}" "${label}"
}

# Discard the changes to the source in <dir>: changed files go back to the
# current commit and new files are removed. Files that git ignores stay, which
# keeps the kernel .config and the build.
# Each further argument is a pattern of new files to keep.
git_reset_tree() {
	local dir="$1" label="$2" keep=() p
	shift 2
	for p in "$@"; do keep+=(-e "${p}"); done

	[ -d "${dir}/.git" ] || { echo "Error: ${dir} is not a git clone" >&2; return 1; }
	echo "${label}: discarding the source changes, back to $(git -C "${dir}" rev-parse --short HEAD)"
	git -C "${dir}" reset -q &&
		git -C "${dir}" checkout -q . &&
		git -C "${dir}" clean -q -fd "${keep[@]}"
}
