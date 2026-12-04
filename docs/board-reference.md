# Board reference

This page lists every key, hook and file of a board. To add a board, start
with [adding-a-board.md](adding-a-board.md) and look things up here.

```
boards/<board>/
  board.conf            data only (required)
  board.sh              hooks (optional)
  verify.sh             hook_verify when it is long, sourced by board.sh (optional)
  README.md             board page
  modules/<name>.sh     one file per out-of-tree kernel module
  targets/<name>.sh     one file per board-specific target
  kernel-config/<variant>.config   per-board variant fragment (optional)
  patches/<name>/       series and *.patch. Module patches are looked up
                        here, and kernel, u-boot and trusted-firmware-a
                        patches live here too
  boot/                 sources of what the board boots from: uEnv.txt,
                        boot script, initramfs init
  ipl/                  what writes the IPL to the board: flash writer, tools
  vendor/               packages that cannot be in git, with a README
```

Both boards in the tree follow this layout. A board leaves out a directory it
does not need.

Everything a board builds goes to `workspace/<board>/`, which git ignores.

## Environment and paths

A variable exported in the environment always wins over `board.conf`. That
holds for every key below that holds one value, and for these paths. The keys
written with `( )` are lists, and they change only in `board.conf`.

| Variable | Default |
|---|---|
| `WORKSPACE_DIR` | `workspace/<board>` |
| `KERNEL_DIR` | `$WORKSPACE_DIR/linux` |
| `KERNEL_MODULES_OUTPUT_DIR` | `$WORKSPACE_DIR/kernel-modules`, the staging tree that holds `usr/...` |
| `EXT_MODULES_SRC_DIR` | `$WORKSPACE_DIR/ext-modules`, with one `<name>/` per module |
| `DOWNLOAD_DIR` | `$WORKSPACE_DIR/downloads`, a cache checked by sha256 |
| `DEPLOY_DIR` | `$WORKSPACE_DIR/deploy` |
| `KERNEL_VARIANT` | empty. `--variant` sets it too |
| `GIT_SHALLOW` | `1`. `1` fetches only the pinned commit, `0` the full history |
| `USE_CCACHE` | `1`. `1` compiles through `ccache` when it is installed, `0` never does |
| `JOBS` | `nproc`. `-j` sets it too |

The tool makes relative paths absolute. It exports all of them to targets and
modules, together with `ARCH`, `CROSS_COMPILE`, `BOARD`, `BOARD_DIR` and
`RDK_ROOT`.

## board.conf

The tool sources `board.conf` as bash. Write plain assignments only, without
logic. A record separates its fields with `|`.

| Key | Meaning |
|---|---|
| `DESCRIPTION` | one line that `list`, `help` and the menu show |
| `ARCH`, `CROSS_COMPILE` | default `arm64` and `aarch64-linux-gnu-` |
| `KERNEL_URL`, `KERNEL_BRANCH`, `KERNEL_REV` | the kernel source. `KERNEL_REV` pins a full commit SHA. With an empty `KERNEL_REV` the tool builds the checked-out tree, and clones `KERNEL_BRANCH` if the tree is missing |
| `DEFCONFIG` | `arch/$ARCH/configs/<name>` |
| `KERNEL_CONFIG_FRAGMENT` | `arch/$ARCH/configs/<name>`, merged after `DEFCONFIG` (optional) |
| `KERNEL_LOCALVERSION` | written as `CONFIG_LOCALVERSION` after the fragment, together with `LOCALVERSION_AUTO=n` (optional) |
| `KERNEL_DTC_FLAGS` | exported as `DTC_FLAGS` (optional) |
| `KBUILD_BUILD_USER`, `KBUILD_BUILD_HOST` | the `user@host` in `Linux version ... (user@host)` |
| `VARIANTS=("<name>\|<CONFIG_LOCALVERSION>\|<description>")` | the kernel variants. A variant merges `kernel-config/<name>.config`, then `boards/<board>/kernel-config/<name>.config`, then the given `CONFIG_LOCALVERSION`, all after the board configuration |
| `TARGETS=("<name>\|<subs>\|<description>")` | every target of the board, in display order. `<subs>` is a space-separated list whose first entry is the default. An empty field of a built-in target takes the built-in value |
| `ALL_TARGETS=(...)` | what `all` and `clean` run, in order. The default is `kernel modules boot deploy` |
| `BOOT_TARGETS=(...)` | what `boot` runs, in order |
| `MODULES=(...)` | build order of `modules/*.sh`. The default is alphabetical |
| `OPTIONS=("<VAR>\|<description>\|<default>\|<choice>,<choice>\|<text>,<text>")` | environment variables that the menu offers. Also set the default as `VAR=...`. The last field is optional and gives the menu one text per choice |
| `HOST_TOOLS=(...)` | extra commands that `doctor` checks |
| `HOST_HEADERS=("<header>\|<package>")` | extra C headers that `doctor` checks |
| `HOST_PYTHON=("<module>\|<package>")` | extra python3 modules that `doctor` checks |
| `DEPLOY_IMAGE` | `1`, the default, deploys `boot/Image` and `DEPLOY_DTBS` |
| `DEPLOY_DTBS=(...)` | globs under `arch/$ARCH/boot/dts/`, copied to `boot/dtb/<same path>` |
| `DEPLOY_STRIP` | `1`, the default, strips the debug info from the deployed modules |
| `INSTALL_EXCLUDE=(...)` | globs of deploy-tree paths, such as `boot/uEnv.txt`, that `install` never copies to the board |

`board.conf` may also hold data that only the board's `board.sh` or targets use.

## Targets

`lib/` has the built-in targets `kernel`, `modules`, `boot`, `deploy`, `all`,
`clean`, `verify` and `install`. `all` first runs `doctor` for the board. On a
terminal `doctor` lists the missing packages and asks before it installs them.
Without a terminal it stops if a host tool is missing.

`./build.sh <board> <target> [sub] [args...]` runs the first of these that
exists:

1. `boards/<board>/targets/<target>.sh`, which may replace a built-in target
2. the built-in target

`TARGETS` must list the target. `all` and `clean` always exist.

The tool sources a target file in a subshell, after `lib/`, `board.conf` and
`board.sh`. The file must define:

```bash
target_<name> <sub> [args...]   # <name> with '-' -> '_'; <sub> defaults to "all"
```

The function exits or returns non-zero on failure, and `die "msg"` exits. It
may `cd` and `export` freely. Every target must accept `all` and `clean`,
because `boot` and `clean` call them. The file may also define:

```bash
deploy_<name> <deploy_dir> <release>   # copy this target's outputs into the deploy tree
```

`deploy` stages the kernel and the modules, then calls `deploy_<name>` for
every target in `TARGETS` that defines it. Copy the outputs into
`<deploy_dir>/boot/...` or wherever the file lives on the rootfs. `<release>`
is empty when `deploy` did not deploy the kernel. If an output is not built,
print `Skip: ...` to stderr and return 0.

`deploy` leaves the modules out when the out-of-tree modules were built
against an earlier build of the kernel. A full `modules` run records the
kernel build it used, and `deploy` compares that with the Image.

Targets and modules can call these library functions: `note_modified <label>
<detail>` (reports that the target builds sources the user changed), `die`, `warn`, `log`,
`banner`, `abspath`, `jobs_count`, `fetch_file <url> <sha256> [name]`,
`apply_series <patchdir> <dir> [strip]`, `git_ensure_rev <dir> <url> <branch>
<rev> <label>`, `git_fetch_rev`, `git_reset_tree`, `kernel_release`, `kmake`.

## board.sh hooks

`board.sh` is optional. The tool sources it after `board.conf`. It may define
these functions:

```bash
hook_kernel_patches                            # prints the patch files the kernel tree needs now
hook_kernel_installed <staging_dir> <release>  # after make modules_install (extra conf, firmware)
hook_deploy <deploy_dir> <release>             # after all deploy_<target> hooks
hook_verify <deploy_dir> <release> <want_rt>   # board checks of 'verify'
```

The `kernel` target applies the patches that `hook_kernel_patches` prints to
the work tree, and takes out the ones it applied before and that the hook no
longer prints. A board uses this for a patch that depends on a board option.
The tool does not report these patches as changes of the user.

Any target or hook can call `note_important "<text>"` for something the user
must do after the build. The line shows as `Important: <text>`, `all` repeats
it at the end, and the menu shows it in the result box.

`hook_verify` reports with `verify_ok`, `verify_fail`, `verify_note` and
`verify_section`. `verify_kernel_image <Image> <label> <release> <want_rt>`
checks an Image for the arm64 header, the release and PREEMPT_RT, and compares
it with the Image in the kernel tree. `<release>` is empty when the deploy
tree has no kernel. `<want_rt>` is `1` for a PREEMPT_RT variant.
`VERIFY_FOR_INSTALL` is `1` when `install` runs the checks. A hook can then
leave out checks of files that `install` does not copy.

## verify and install

`./build.sh <board> verify [--variant <name>]` checks `DEPLOY_DIR` without a
board. It checks that the tree was built for this board and variant, checks
`boot/Image` if the board deploys one, and checks that there is one module
tree whose `.ko` files all carry the release's vermagic and appear in
`modules.dep`. Then it runs `hook_verify`. It exits non-zero on any failure.

`./build.sh <board> install <user@host> [--reboot] [--password <pw>] [--port <n>]
[--wait <s>] [--dry-run] [--check] [--restore [<time>]]` runs `verify`, then copies `DEPLOY_DIR`
onto the board's `/` over ssh. It leaves out `deploy-info.txt` and the paths
in `INSTALL_EXCLUDE`.

It first saves the files it replaces, and an existing
`/usr/lib/modules/<release>`, on the PC in `WORKSPACE_DIR/backup/<time>/`.
It changes nothing on the board when that fails. To go back, run
`install <user@host> --restore --reboot`. That copies the newest backup back,
or the one you name. `clean` keeps the backups. On the board, install
removes the old `/usr/lib/modules/<release>` before the copy, so no module of
an earlier build stays. After the copy it runs `depmod` and checks the sha256
of every file.

`--reboot` reboots the board and waits for ssh, up to `--wait` seconds (360 by
default). It then checks that the board booted again, that `uname -r` and the
build number and date of `uname -v` are those of the installed kernel, and
that the board loaded every module named in `usr/lib/modules-load.d/`.

The password comes from `SSHPASS` or `--password`, and sudo gets the same one.
Without a password `install` uses ssh keys and passwordless sudo. It never
prompts.

## Modules

The tool sources `boards/<board>/modules/<name>.sh` in one subshell per
module. Before that it sets `MOD_NAME` and `MOD_SRC_DIR`, which is
`$EXT_MODULES_SRC_DIR/<name>`. It exports `KERNELSRC`, `KERNELDIR` and
`KERNEL_SRC`, all equal to `KERNEL_DIR`, and `LDFLAGS=""`, `CP=cp` and
`LOCALVERSION=""`. The file may export more.

| Key | Default | Meaning |
|---|---|---|
| `MOD_SRC` | | `git` or `tar` |
| `MOD_URL` | | git URL, or tarball URL (`file://` allowed) |
| `MOD_REV` | | for git, the full commit SHA |
| `MOD_SHA256` | | for tar, the checksum of the tarball |
| `MOD_BUILD_DIR` | `.` | where `make` runs, relative to `MOD_SRC_DIR` |
| `MOD_KO` | `$MOD_BUILD_DIR/*.ko` | glob of the `.ko` files, relative to `MOD_SRC_DIR` |
| `MOD_INSTALL_DIR` | `extra` | under `usr/lib/modules/<release>/` |
| `MOD_PATCH_DIR` | `boards/<board>/patches/<name>` | holds `series` |
| `MOD_PATCH_ROOT`, `MOD_PATCH_STRIP` | `.`, `1` | the directory the patches apply in, and their `-p` level |
| `MOD_DEPENDS=(...)` | | modules whose `<name>.symvers` must exist first |
| `MOD_MAKE_ARGS=(...)` | | extra `make` arguments |
| `MOD_JOBS` | `jobs_count` | `make -j` |
| `MOD_MAKE_INSTALL` | `0` | `1` also runs `make install` if the Makefile has that target |
| `MOD_EXPORT_SYMVERS` | `0` | `1` copies `Module.symvers` to `$KERNEL_DIR/include/<name>.symvers` |

The file may define these functions:

```bash
mod_post_fetch                     # after a fetch and its patches (generated files)
mod_compile                        # replaces the default make
mod_install_extra <staging> <rel>  # after the .ko files are installed (conf, firmware, headers)
```

`modules` has these sub-commands:

| Sub-command | What it does |
|---|---|
| `all` | fetches if needed, builds, installs and runs depmod |
| `build` | builds only |
| `fetch` | fetches and patches again, which discards changes made in the module source |
| `clean` | cleans the module builds |

Module names after the sub-command limit the run, as in
`./build.sh <board> modules all <name>`.

## Kernel

`kernel` has the sub-commands `all`, `defconfig`, `menuconfig`, `image`,
`dtbs`, `modules`, `install`, `clean`, `distclean` and `reset-src`. `all`
writes the config, builds the Image, the device trees and the modules, and
installs the modules. `defconfig` regenerates the `.config` and discards a
customized one.

The tool regenerates a `.config` that it generated itself on every build. It
keeps a `.config` you changed afterwards with menuconfig or an editor, and
only runs `olddefconfig` on it. The build uses a kernel tree with changed
files, or with your commits on top of `KERNEL_REV`, as it is and prints a
`Modified source:` line. It stops when your commits are not based on
`KERNEL_REV`. The modules install to
`$KERNEL_MODULES_OUTPUT_DIR/usr/lib/modules/<release>`.

## Menu

`lib/menu.sh` reads only `DESCRIPTION`, `TARGETS`, `VARIANTS` and `OPTIONS`.
From them it builds and runs `[VAR=value] ./build.sh <board> <target> [sub]
[--variant <name>]`. A board needs nothing else to appear in the menu.
