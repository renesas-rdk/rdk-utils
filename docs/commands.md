# Command reference

This page lists every command, target and option of `build.sh`. It is the
same for all boards. Some boards add targets and options; see
[your board page](boards/README.md).

For step-by-step tasks, start with the [README](../README.md).

## Synopsis

```bash
./build.sh                                  # menu, on a terminal
./build.sh list
./build.sh doctor [<board>] [-y]
./build.sh help [<board>]
./build.sh <board> [<target>] [<sub-command>] [args...] [options]
```

`build.sh` runs from any directory. `<board>` alone means `<board> all`.

`list` prints the boards. `help <board>`, or `<board> help`, prints the
targets, sub-commands, variants, options, kernel source and paths of that
board. This page does not repeat that output; it explains what the output
cannot.

## Global options

Global options go anywhere on the command line.

| Option | Effect |
|---|---|
| `--variant <name>` | Selects the kernel variant, see [Kernel variants](#kernel-variants). `KERNEL_VARIANT=<name>` in the environment does the same |
| `-j <n>` | Sets the number of parallel make jobs. `JOBS=<n>` does the same. The default is `nproc` |
| `-y`, `--yes` | `doctor` installs missing packages without asking |
| `--menu` | Opens the menu even with arguments |
| `--no-menu` | Never opens the menu |
| `-h`, `--help` | Prints the help |

Without a terminal, as in scripts and CI, `build.sh` never opens the menu and
never prompts.

## doctor

```bash
./build.sh doctor <board>
```

`doctor` checks the tools and headers that the build needs on this PC. Without `<board>`, it checks for every board. It prints one line per
item, marked `ok`, `MISSING`, `optional` or `LOW`.

- `MISSING` marks a required item. `doctor` then prints the `apt` command
  that installs all missing packages.
- On a terminal, `doctor` asks before it runs that command. `-y` runs it
  without asking. Without a terminal, `doctor` installs nothing.
- `optional` marks `dialog` (the menu) and `ccache` (faster rebuilds).
- `LOW` means less than 10 GiB are free for the workspace.

`doctor` returns non-zero while a required item is missing. The required
items differ per board; see your board page.

## Targets

Every board has these targets.

| Target | Sub-commands (default first) | What it does |
|---|---|---|
| `all` | none | Runs `doctor`, then the board's build targets in order, ending with `deploy`. It stops at the first target that fails |
| `kernel` | `all menuconfig defconfig clean reset-src` | Builds the Image, the device trees and the in-tree modules |
| `modules` | `all clean reset-src` | Builds the out-of-tree modules of the board |
| `deploy` | `all clean` | Collects what is built in `workspace/<board>/deploy/` |
| `clean` | none | Runs `clean` on every build target, those that `all` leaves out too. It keeps the sources and the kernel `.config`. To clean one target, run `<target> clean` |
| `verify` | none | Checks the deploy tree without a board |
| `install` | none | Copies the deploy tree to a running board over ssh |

Which targets `all` runs differs per board. `./build.sh help <board>` prints
the lines `all runs:` and `all leaves out:`. `all` leaves out the boot loader
files that go to the flash, because a new kernel boots without them.

Only one `build.sh` builds in a workspace at a time. `verify` and `install`
do not take that lock.

A second run rebuilds only what changed and does not fetch again. Your board
page names the targets that build again on every run.

### kernel

`all` fetches the source, writes `.config`, builds the Image, the device
trees and the in-tree modules, and stages the modules in
`workspace/<board>/kernel-modules/`. A second run builds only what changed.

- `clean` removes the build output and keeps `.config`.
- `reset-src` discards changed and new source files in the kernel tree. It
  keeps `.config`, the build output, and the headers and symbol lists that
  the out-of-tree modules put into `include/`.

#### Kernel configuration

The tool writes `.config` from the board's defconfig, the board's fragment
and the fragments of the variant.

- A `.config` that the tool wrote is written again on every build.
- A `.config` that you changed afterwards, with `menuconfig` or an editor, is
  kept. The build prints `Keeping the customized .config` and only runs
  `olddefconfig` on it.
- `kernel defconfig` is the only command that discards your `.config`.
- A changed `.config` belongs to the variant it was made for. A build with
  another variant stops with an error.

You can also change the options by hand in the defconfig file. This keeps
the change in a file that you can commit and share.

1. Find the file. `DEFCONFIG` in `boards/<board>/board.conf` names it, and it
   is in `workspace/<board>/linux/arch/arm64/configs/`. The board's fragment,
   `KERNEL_CONFIG_FRAGMENT`, is in the same directory when the board has one.
2. Add, change or remove lines such as `CONFIG_FOO=y`, `CONFIG_FOO=m` or
   `# CONFIG_FOO is not set`.
3. Run `./build.sh <board> kernel`. The tool writes `.config` again from the
   file. The build prints `Modified source: ...`, because you changed the
   kernel tree.

Two rules apply.

- After `menuconfig` or an edit of `.config`, the tool keeps that `.config`
  and does not read the defconfig file. Run `./build.sh <board> kernel
  defconfig` first.
- `kernel reset-src` discards your change to the defconfig file. Commit it
  in the kernel tree, or keep a copy.

### modules

`all` fetches, patches and builds the modules, stages them next to the
in-tree modules and runs `depmod`. Every sub-command takes module names:
`modules all <name>` handles one module.

`reset-src` checks out or extracts the pinned source again and patches it.
Your changes to that source are lost.

Build the kernel first. The modules link against the kernel build of the same
variant. The module names differ per board; see your board page.

To add a module of your own, see [own-module.md](own-module.md).

After you rebuild only the kernel, the modules that are built still fit, and
`deploy` takes them. `deploy` asks for `modules` again only when the kernel
configuration, the exported symbols or the headers changed.

### deploy

`deploy` removes `workspace/<board>/deploy/` and creates it again from the
current build. The tree has the layout of the board's root file system:

```
boot/                        kernel and boot files; the names differ per board
usr/lib/modules/<release>/   in-tree and out-of-tree modules
deploy-info.txt              board, variant, release, kernel source, Image banner,
                             and the modules that the build left out
```

A board can have a directory `boards/<board>/rootfs/`. `deploy` copies its
files into the tree as they are, so `install` puts them on the board.

- `deploy` takes the kernel and the modules only if they are built for the
  requested variant.
- `deploy` prints a line `Skip: ...` for each part that is not built or does
  not match, and leaves that part out.
- `deploy` stops with `nothing to deploy` when no kernel is built for the
  requested variant. It then leaves the tree of an earlier deploy as it was.
- `deploy clean` removes the tree.

The deploy tree holds one build. A deploy of another variant replaces it.

### verify

```bash
./build.sh <board> verify [--variant <name>]
```

`verify` checks the deploy tree on this PC. It needs no board. It prints one
line per check, marked `ok` or `FAIL`, and a result line. `skip` marks a
part that the build left out on purpose, such as a module without its
vendor tarball.

Every board gets these checks:

- The tree is for this board and for the requested variant.
- `boot/Image`, if the board deploys one, is an arm64 kernel of the release,
  matches the variant, and is the same file as the current kernel build.
  The device trees in `boot/dtb/` are the ones of that build too.
- There is one module tree, `modules.dep` lists every module, and every
  module is built for the release and the variant.

Each board adds its own checks; see your board page. `verify` returns
non-zero when a check prints `FAIL`.

`verify` needs no `--variant`. It checks for the variant that the deploy tree
was made for and names it in the line `ok    variant ...`. With `--variant`,
it fails when the deploy tree is of another variant.

### install

```bash
./build.sh <board> install <user>@<host> [options]
```

`install` copies the deploy tree to the root file system of a running board
over ssh. The user needs `sudo` on the board.

> **Warning:** `install` overwrites the kernel, the device trees and the
> module tree on the board. `--reboot` restarts the board. If the new kernel
> does not boot, you need the recovery steps of
> [your board page](boards/README.md).

What `install` does, in order:

1. Logs in and runs `sudo`. It stops here if either fails.
2. Runs `verify`. It copies nothing when `verify` fails.
3. Packs the deploy tree, without `deploy-info.txt`.
4. Saves on this PC, in `workspace/<board>/backup/<time>/`, every file on the
   board that it will replace, and the whole `/usr/lib/modules/<release>`.
   It changes nothing on the board when the backup fails.
5. Removes `/usr/lib/modules/<release>` on the board, extracts the files,
   runs `depmod` and compares the checksum of every file. A module that the
   build left out for want of its vendor tarball stays on the board when it
   fits the new kernel; see your board page.
6. Puts the kernel package of the board on hold, if the board has one; see
   [Boards with a packaged kernel](#boards-with-a-packaged-kernel).
7. With `--reboot`: reboots the board, waits for it, and checks what it runs.

| Option | Effect |
|---|---|
| `--password <pw>` | The ssh and sudo password. `SSHPASS=<pw>` in the environment does the same and keeps the password out of the process list. With a password, `install` needs `sshpass` on this PC. Without a password, `install` uses your ssh key and passwordless sudo |
| `--reboot` | Reboots the board after the install or the restore and checks it |
| `--wait <seconds>` | How long `--reboot` waits for the board. The default is 360 |
| `--check` | Only tries the login and sudo, and prints the release the board runs |
| `--restore [<time>]` | Copies a backup back instead of installing. Without `<time>` it takes the newest backup |

`install` needs no `--variant`; it installs the deploy tree, whatever its
variant. The line `==> Installing <release> ...` names the kernel. With
`--variant`, it copies nothing when the deploy tree is of another variant.

After `--reboot`, `install` prints one line per check:

```
board back after ~20s
Linux ubuntu 6.18.20-rzv2h-rdk #11 SMP PREEMPT ... aarch64 GNU/Linux
  ok    running 6.18.20-rzv2h-rdk
  ok    it is the installed build (#11 SMP PREEMPT ...)
```

- `running <release>` compares `uname -r` with the deploy tree.
- `it is the installed build` compares the build number and date. A `FAIL`
  here means the board loads its kernel from another place than the root
  file system that `install` wrote to.
- `<module> loaded` appears for each module that a file in
  `usr/lib/modules-load.d/` of the deploy tree names.
- `<module>, kept from the board, loads on this kernel` appears for each
  module that `install` kept because the build left it out.

`install` does not check the board's ssh host key.

#### Backups and restore

Each install makes one backup directory on this PC:

```
workspace/<board>/backup/<time>/
  files.tar.gz    the replaced files and the old module tree, paths relative to /
  old-files.txt   what files.tar.gz holds
  new-files.txt   files the install added
  modules.txt     the module releases the install replaced
  held.txt        the packages the install put on hold
  restore.sh      what --restore runs on the board
  info.txt        board, host, time, and the kernel the board ran
  sha256.txt
```

`--restore` removes the files the install added and the module tree it wrote,
extracts `files.tar.gz`, and takes the packages in `held.txt` off hold.
Backups stay until you remove them with `rm -rf`.

#### Boards with a packaged kernel

On some board images the kernel is a Debian package. `install` replaces the
files of that package, and `dpkg` does not know. A later `apt upgrade` would
put the packaged kernel over yours without a message.

`install` therefore finds the package that owns the files it replaces in
`/boot` and runs `apt-mark hold` on it. It prints a line `Important: ...`
that names the package. A board without such a package is left as it is.

While the package is on hold:

- `apt upgrade` leaves your kernel alone and lists the package under
  `The following packages have been kept back`.
- The board gets no kernel update from apt. Every other package upgrades as
  before.
- To get a newer kernel with your changes, update this repository, rebase
  your changes, build and `install` again.

Two ways take the hold off and bring the packaged kernel back:

- `--restore` of the backup that the first `install` made.
- On the board, without a backup:

  ```bash
  sudo apt-mark unhold <package>
  sudo apt install --reinstall <package>
  ```

Some boards keep files that `install` never writes; see your board page.

## Board targets

Boards add targets for their boot chain, such as `ipl`. A board target has
its own sub-commands. `./build.sh help <board>` lists them, and your board
page explains them.

No target writes a boot loader to a board. The board pages say how to do
that by hand.

## Kernel variants

```bash
./build.sh <board> --variant preempt-rt
```

| Variant | Kernel | Release |
|---|---|---|
| `none` (default) | standard | `<version><local version>` |
| `preempt-rt` | PREEMPT_RT | the standard release plus `-rt` |

- The two releases differ, so the two module trees can sit side by side on
  the board.
- Switching the variant writes the kernel configuration again and rebuilds.
- `modules` and `deploy` take the same `--variant` as the kernel build and
  refuse a build of the other variant.
- `verify` and `install` take the variant from the deploy tree. Give them
  `--variant` only to make sure which kernel you check or install;
  `--variant none` names the standard kernel.

## Environment variables

`build.sh` reads these variables from the environment, and no others.

```bash
WORKSPACE_ROOT=/data/ws ./build.sh <board>      # sources and output on another disk
```

| Variable | Default | Meaning |
|---|---|---|
| `WORKSPACE_ROOT` | `workspace` in the repository | Parent of every board's workspace |
| `JOBS` | `nproc` | Parallel make jobs |
| `KERNEL_VARIANT` | empty | The kernel variant |
| `USE_CCACHE` | `1` | The build compiles through `ccache` when it is installed. `0` turns that off |
| `SSHPASS` | empty | The password for `install` |

A board can add options, which the menu offers under Settings; see your
board page and the line `Options (environment variables)` of
`./build.sh help <board>`.

Everything else is fixed. The paths below `workspace/<board>/` are always
the same:

| Path | What is there |
|---|---|
| `linux/` | Kernel source and build |
| `ext-modules/` | Sources of the out-of-tree modules |
| `kernel-modules/` | Staged modules |
| `downloads/` | Downloaded files |
| `deploy/` | The deploy tree |
| `logs/`, `backup/` | Logs of the menu, backups of `install` |

The source URLs and the pinned commits are in `boards/<board>/board.conf`.
To build another commit, change the pin there. The build fetches only the
pinned commit. For the full history, run `git fetch --unshallow` in the
source tree.

With `ccache` installed, a build after `clean` or after a change of the
variant takes most objects from the cache. The first build fills the cache.

## Building your own source changes

You can edit the sources in `workspace/<board>/` and build again. The build
uses your changes and prints a line `Modified source: ...`. `all` lists those
lines again at the end.

| Source | Changed files | Your own commits | Back to the pinned source |
|---|---|---|---|
| kernel | built | built, if they are on top of the pinned commit | `kernel reset-src` |
| out-of-tree module from git | built | built, if they are on top of the pinned commit | `modules reset-src <name>` |
| out-of-tree module from a tarball | built, without a `Modified source:` line | not applicable | `modules reset-src <name>` |

The build stops, and changes nothing, when your work is not based on the
pinned commit. That happens when you check out another commit, or when an
update of this repository moves the pin.

The sources of the boot chain differ per board; see your board page.

## The menu

`./build.sh` without arguments on a terminal opens the menu; the
[README](../README.md#the-menu) describes it. Every menu entry shows the
`./build.sh` command it runs before it runs it. The menu keeps the log of
each run in `workspace/<board>/logs/` and its remembered answers in
`workspace/.last`. With `WORKSPACE_ROOT` set, that file is
`$WORKSPACE_ROOT/.last`.

## Exit status

`build.sh` returns 0 on success and 1 on an error, which includes a wrong
target, sub-command or option. It returns 2 for an unknown board and when
it has no arguments and no terminal. Every error message starts with
`Error:`. See
[troubleshooting](troubleshooting.md).
