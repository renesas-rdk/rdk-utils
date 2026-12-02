# rdk-utils

Build the Linux kernel, out-of-tree modules and boot chain for Renesas
development boards from source, with one script: `build.sh`. Everything is
fetched at pinned revisions and built into `workspace/<board>/`; the result is
a tree in the board's rootfs layout, ready to copy onto the board.

| Board | `<board>` | Kernel release | Board page |
|---|---|---|---|
| RZ/V2H RDK (ver1, ver101) | `rzv2h-rdk` | `6.18.20-rzv2h-rdk` | [boards/rzv2h-rdk](boards/rzv2h-rdk/README.md) |
| R-Car V4H Sparrow Hawk | `rcar-v4h-sh` | `6.18.54-rcarv4h-sh` | [boards/rcar-v4h-sh](boards/rcar-v4h-sh/README.md) |

## Quick start

Ubuntu 24.04 host (or container), about 30GB free per board.

```bash
./build.sh doctor <board>       # lists missing tools, then asks before installing them
./build.sh <board>              # everything: kernel, modules, boot chain, deploy
./build.sh <board> verify       # check the deploy tree
./build.sh <board> install <user>@<board-ip> --reboot     # copy it to the board
```

`rzv2h-rdk` also needs two proprietary tarballs in `boards/rzv2h-rdk/vendor/`
for the GPU and codec modules, see its [vendor/README.md](boards/rzv2h-rdk/vendor/README.md).

The output is `workspace/<board>/deploy/`:

```
boot/                    kernel Image (or fitImage), device trees, boot files
usr/lib/modules/<release>/
deploy-info.txt          what was deployed, from which source
```

`install` copies that tree onto the running board over ssh (password from
`SSHPASS` or `--password`; ssh keys and passwordless sudo otherwise). It first
runs `verify`, saves every file it replaces on the board in
`~/rdk-utils-backup/<board>-<time>/` with a `restore.sh`, then runs depmod and
checks every file. With `--reboot` it reboots the board, waits for it and checks
the running kernel release. `--dry-run` lists what would be copied. Files a
board must never get this way (e.g. the RZ/V2H IPL) are excluded by the board;
the board pages say what to look out for.

`build.sh` runs from any directory. Without a terminal (scripts, CI) it never
prompts. On a terminal it opens a menu when run without arguments, and
`doctor` (also run by `all`) asks before installing missing host packages
(`-y`: without asking).

## Commands

```bash
./build.sh list                       # boards
./build.sh help <board>               # targets, sub-commands, variants, options, paths
./build.sh <board> [target] [sub] [args...] [--variant <name>] [-j <n>]
```

Targets every board has:

| Target | What it does |
|---|---|
| `kernel` | Image, device trees, in-tree modules. Sub: `all defconfig menuconfig image dtbs modules install clean distclean reset-src` |
| `modules` | out-of-tree modules (`modules all <name>` for one) |
| `boot` | the board's boot chain targets (IPL, U-Boot, ...) |
| `deploy` | collect what is built into `workspace/<board>/deploy/` |
| `all` | `doctor`, then `kernel modules boot deploy` (the default) |
| `clean` | `clean` on every target; sources and the kernel `.config` are kept |
| `verify` | check the deploy tree without a board: release, variant, module vermagic, board files |
| `install` | `install <user@host> [--reboot] [--password <pw>] [--port <n>] [--wait <s>] [--dry-run]` |

Boards add their own targets (e.g. `ipl`); `./build.sh help <board>` lists them.

A second run only rebuilds what changed and does not fetch again.

## Variant

```bash
./build.sh <board> --variant preempt-rt
```

builds the PREEMPT_RT kernel, with its own release (the standard one plus
`-rt`), so its modules do not overwrite the standard ones on the board.
Switching variants regenerates the kernel config and rebuilds; `deploy`,
`verify` and `install` take the same `--variant` and refuse a build of the
other one.

## Kernel configuration

```bash
./build.sh <board> kernel menuconfig
./build.sh <board>                    # keeps the changed .config
./build.sh <board> kernel defconfig   # back to the board defconfig
```

A `.config` the tool generated is regenerated on every build; one changed
since (menuconfig, editor) is kept.

## Menu

```bash
./build.sh            # on a terminal
./build.sh --menu
```

Pick board, target, variant and options; the menu prints the equivalent
command line and runs it. Needs `whiptail`.

## Overriding paths and pins

Any variable from a board's `board.conf` or the path layout can be set in the
environment; it wins over the file:

```bash
WORKSPACE_DIR=/data/ws ./build.sh rzv2h-rdk          # sources and output elsewhere
KERNEL_DIR=~/src/linux-rz KERNEL_REV= ./build.sh rzv2h-rdk kernel   # your own tree, as it is
GIT_SHALLOW=0 ./build.sh rzv2h-rdk                   # full git history
IPL_BOARDS="ver1 ver101" ./build.sh rzv2h-rdk ipl     # board option, see 'help <board>'
```

| Variable | Default |
|---|---|
| `WORKSPACE_DIR` | `workspace/<board>` |
| `KERNEL_DIR` | `$WORKSPACE_DIR/linux` |
| `KERNEL_REV` | pinned commit in `board.conf`; empty builds the tree as it is |
| `EXT_MODULES_SRC_DIR` | `$WORKSPACE_DIR/ext-modules` |
| `KERNEL_MODULES_OUTPUT_DIR` | `$WORKSPACE_DIR/kernel-modules` |
| `DOWNLOAD_DIR` | `$WORKSPACE_DIR/downloads` |
| `DEPLOY_DIR` | `$WORKSPACE_DIR/deploy` |
| `JOBS` | `nproc` |

A kernel tree with local changes is never moved to the pinned commit: the
build stops and says so.

## Adding a board

One directory under `boards/`, no change to `build.sh` or `lib/`: see
[docs/adding-a-board.md](docs/adding-a-board.md).

## License

[BSD 3-Clause](LICENSE).
