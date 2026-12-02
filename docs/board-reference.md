# Board reference

Every key, hook and file of a board. To add a board, start with
[adding-a-board.md](adding-a-board.md) and look things up here.

```
boards/<board>/
  board.conf            data only (required)
  board.sh              optional hooks
  verify.sh             optional, hook_verify when it is long; sourced by board.sh
  README.md             board page
  modules/<name>.sh     one file per out-of-tree kernel module
  targets/<name>.sh     one file per board-specific target
  kernel-config/<variant>.config   optional per-board variant fragment
  patches/<name>/series + *.patch  every patch series: modules (default
                        location), and kernel, u-boot, trusted-firmware-a, ...
  boot/                 sources of what the board boots from: uEnv.txt,
                        boot script, initramfs init
  ipl/                  what writes the IPL to the board: flash writer, tools
  vendor/               packages that cannot be in git, with a README
```

Both boards in the tree follow this; a directory a board does not need is
left out.

Everything a board builds goes to `workspace/<board>/` (gitignored).

## Environment and paths

A variable **exported in the environment always wins** over `board.conf`. That
holds for every key below and for the paths:

| Variable | Default |
|---|---|
| `WORKSPACE_DIR` | `workspace/<board>` |
| `KERNEL_DIR` | `$WORKSPACE_DIR/linux` |
| `KERNEL_MODULES_OUTPUT_DIR` | `$WORKSPACE_DIR/kernel-modules` (staging tree, holds `usr/...`) |
| `EXT_MODULES_SRC_DIR` | `$WORKSPACE_DIR/ext-modules` (`<name>/` per module) |
| `DOWNLOAD_DIR` | `$WORKSPACE_DIR/downloads` (sha256-checked cache) |
| `DEPLOY_DIR` | `$WORKSPACE_DIR/deploy` |
| `KERNEL_VARIANT` | empty; also set by `--variant` |
| `GIT_SHALLOW` | `1`: fetch only the pinned commit; `0`: full history |
| `JOBS` | `nproc`; also set by `-j` |

Relative paths are made absolute. All of them, plus `ARCH`, `CROSS_COMPILE`,
`BOARD`, `BOARD_DIR` and `RDK_ROOT`, are exported to targets and modules.

## board.conf

Sourced as bash, plain assignments only (no logic). Records are `|`-separated.

| Key | Meaning |
|---|---|
| `DESCRIPTION` | one line, shown by `list`, `help` and the menu |
| `ARCH`, `CROSS_COMPILE` | default `arm64`, `aarch64-linux-gnu-` |
| `KERNEL_URL`, `KERNEL_BRANCH`, `KERNEL_REV` | kernel source. `KERNEL_REV` pins a full commit SHA; empty = build the checked-out tree (clone `KERNEL_BRANCH` if missing) |
| `DEFCONFIG` | `arch/$ARCH/configs/<name>` |
| `KERNEL_CONFIG_FRAGMENT` | optional, `arch/$ARCH/configs/<name>`, merged after `DEFCONFIG` |
| `KERNEL_LOCALVERSION` | optional; written as `CONFIG_LOCALVERSION` (+ `LOCALVERSION_AUTO=n`) after the fragment |
| `KERNEL_DTC_FLAGS` | optional, exported as `DTC_FLAGS` |
| `KBUILD_BUILD_USER`, `KBUILD_BUILD_HOST` | identity in `Linux version ... (user@host)` |
| `VARIANTS=("<name>\|<CONFIG_LOCALVERSION>\|<description>")` | kernel variants; fragment `kernel-config/<name>.config`, then `boards/<board>/kernel-config/<name>.config`, then the given `CONFIG_LOCALVERSION`, all merged last |
| `TARGETS=("<name>\|<subs>\|<description>")` | every target of the board, in display order. `<subs>`: space separated, first is the default. Empty fields of built-in targets take the built-in value |
| `ALL_TARGETS=(...)` | what `all` runs, in order. Default `kernel modules boot deploy` |
| `BOOT_TARGETS=(...)` | what `boot` runs, in order |
| `MODULES=(...)` | build order of `modules/*.sh` (default: alphabetical) |
| `OPTIONS=("<VAR>\|<description>\|<default>\|<choice>,<choice>")` | environment variables the menu offers; set the default too as `VAR=...` |
| `HOST_TOOLS=(...)` | extra commands checked by `doctor` |
| `HOST_HEADERS=("<header>\|<package>")` | extra C headers checked by `doctor` |
| `DEPLOY_IMAGE` | `1` (default): deploy `boot/Image` and `DEPLOY_DTBS` |
| `DEPLOY_DTBS=(...)` | globs under `arch/$ARCH/boot/dts/`, copied to `boot/dtb/<same path>` |
| `DEPLOY_STRIP` | `1` (default): `--strip-debug` the deployed modules |
| `INSTALL_EXCLUDE=(...)` | globs of deploy-tree paths (e.g. `boot/fip-*`) that `install` never copies to the board |

Board-specific data used by `board.sh` or targets may also live here.

## Targets

Built-in (`lib/`): `kernel`, `modules`, `boot`, `deploy`, `all`, `clean`,
`verify`, `install`. `all` first runs `doctor` for the board; on a terminal it lists the
missing packages and asks before installing them, otherwise it stops if a
host tool is missing.
`./build.sh <board> <target> [sub] [args...]` runs, in this order of precedence:

1. `boards/<board>/targets/<target>.sh` if it exists (it may replace a built-in);
2. the built-in target.

The target must be listed in `TARGETS` (`all` and `clean` always exist).

A target file is sourced in a subshell after `lib/`, `board.conf` and
`board.sh`. It must define:

```bash
target_<name> <sub> [args...]   # <name> with '-' -> '_'; <sub> defaults to "all"
```

Exit or return non-zero on failure (`die "msg"` exits). It may `cd` and
`export` freely. Every target must accept `all` and `clean`: `boot` and `clean`
call them. It may also define:

```bash
deploy_<name> <deploy_dir> <release>   # copy this target's outputs into the deploy tree
```

`deploy` calls `deploy_<name>` for every target in `TARGETS` that defines it,
after the kernel and modules are staged. Copy into `<deploy_dir>/boot/...` (or
wherever the file lives on the rootfs). `<release>` is empty when the kernel was
not deployed. If an output is not built, print `Skip: ...` to stderr and return 0.

Library functions available to targets and modules: `die`, `warn`, `log`,
`banner`, `abspath`, `jobs_count`, `fetch_file <url> <sha256> [name]`,
`apply_series <patchdir> <dir> [strip]`, `git_ensure_rev <dir> <url> <branch>
<rev> <label>`, `git_fetch_rev`, `git_reset_tree`, `kernel_release`, `kmake`.

## board.sh hooks

Optional, sourced after `board.conf`. Functions it may define:

```bash
hook_kernel_installed <staging_dir> <release>  # after make modules_install (extra conf, firmware)
hook_deploy <deploy_dir> <release>             # after all deploy_<target> hooks
hook_verify <deploy_dir> <release> <want_rt>   # board checks of 'verify'
```

`hook_verify` reports with `verify_ok`, `verify_fail`, `verify_note`,
`verify_section` and `verify_kernel_image <Image> <label> <release> <want_rt>`
(arm64 header, release, PREEMPT_RT, same as the kernel tree's Image).
`<release>` is empty when the deploy tree has no kernel; `<want_rt>` is `1` for
a PREEMPT_RT variant.

## verify and install

`./build.sh <board> verify [--variant <name>]` checks `DEPLOY_DIR` without a
board: built for this board and variant, `boot/Image` (if deployed), one module
tree whose `.ko` all carry the release's vermagic and are in `modules.dep`,
then `hook_verify`. Non-zero on any failure.

`./build.sh <board> install <user@host> [--reboot] [--password <pw>] [--port <n>]
[--wait <s>] [--dry-run] [--check]` copies `DEPLOY_DIR` (except `deploy-info.txt` and
`INSTALL_EXCLUDE`) onto the board's `/` over ssh, after `verify` passed. On
the board, the files it replaces and an existing `/usr/lib/modules/<release>`
are saved first in `~/rdk-utils-backup/<board>-<time>/` with a `restore.sh`
(`sudo sh restore.sh`, then reboot). Then `depmod` and a sha256 check of every
file. `--reboot` reboots, waits up to `--wait` seconds (360) for ssh, checks
`uname -r` and that every module of `usr/lib/modules-load.d/` is loaded.
Password from `SSHPASS` or `--password` (sudo gets the same); without one, ssh
keys and passwordless sudo. Nothing is ever prompted for.

## Modules

`boards/<board>/modules/<name>.sh` is sourced in a subshell per module.
`MOD_NAME` and `MOD_SRC_DIR` (`$EXT_MODULES_SRC_DIR/<name>`) are set before.
`KERNELSRC`, `KERNELDIR`, `KERNEL_SRC` (= `KERNEL_DIR`), `LDFLAGS=""`, `CP=cp`
and `LOCALVERSION=""` are exported; the file may export more.

| Key | Default | Meaning |
|---|---|---|
| `MOD_SRC` | | `git` or `tar` |
| `MOD_URL` | | git URL, or tarball URL (`file://` allowed) |
| `MOD_REV` | | git: full commit SHA |
| `MOD_SHA256` | | tar: checksum of the tarball |
| `MOD_BUILD_DIR` | `.` | where `make` runs, relative to `MOD_SRC_DIR` |
| `MOD_KO` | `$MOD_BUILD_DIR/*.ko` | glob of the `.ko` files, relative to `MOD_SRC_DIR` |
| `MOD_INSTALL_DIR` | `extra` | under `usr/lib/modules/<release>/` |
| `MOD_PATCH_DIR` | `boards/<board>/patches/<name>` | holds `series` |
| `MOD_PATCH_ROOT`, `MOD_PATCH_STRIP` | `.`, `1` | where and with which `-p` patches apply |
| `MOD_DEPENDS=(...)` | | modules whose `<name>.symvers` must exist first |
| `MOD_MAKE_ARGS=(...)` | | extra `make` arguments |
| `MOD_JOBS` | `jobs_count` | `make -j` |
| `MOD_MAKE_INSTALL` | `0` | `1`: also `make install` if the Makefile has it |
| `MOD_EXPORT_SYMVERS` | `0` | `1`: copy `Module.symvers` to `$KERNEL_DIR/include/<name>.symvers` |

Optional functions:

```bash
mod_post_fetch                     # after every fetch/up-to-date check (generated files)
mod_compile                        # replaces the default make
mod_install_extra <staging> <rel>  # after the .ko files are installed (conf, firmware, headers)
```

`modules` sub-commands: `all` (fetch if needed, build, install, depmod),
`build`, `fetch` (re-fetch and re-patch), `clean`; module names may follow to
limit the run: `./build.sh <board> modules all <name>`.

## Kernel

`kernel` sub-commands: `all` (config, Image, dtbs, modules, install), `defconfig`
(regenerate, discarding a customized `.config`), `menuconfig`, `image`, `dtbs`,
`modules`, `install`, `clean`, `distclean`, `reset-src`.

A `.config` generated by the tool is regenerated on every build; one changed
since (menuconfig, editor) is kept and only `olddefconfig`ed. A kernel tree with
local changes is never moved to `KERNEL_REV`: the build stops instead.
Modules install to `$KERNEL_MODULES_OUTPUT_DIR/usr/lib/modules/<release>`.

## Menu

`lib/menu.sh` reads only `DESCRIPTION`, `TARGETS`, `VARIANTS` and `OPTIONS`,
and runs the resulting `[VAR=value] ./build.sh <board> <target> [sub]
[--variant <name>]`. A board needs nothing else to appear in it.
