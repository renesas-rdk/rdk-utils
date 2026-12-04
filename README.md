# rdk-utils

Build the Linux kernel, out-of-tree modules and boot chain for Renesas
development boards from source with one script, `build.sh`. RDK is short for
Robotic Development Kit.

| Board | `<board>` | Kernel release | Board page |
|---|---|---|---|
| RZ/V2H Robotic Development Kit (RDK), ver1 and ver101 | `rzv2h-rdk` | `6.18.20-rzv2h-rdk` | [boards/rzv2h-rdk](boards/rzv2h-rdk/README.md) |
| R-Car V4H Sparrow Hawk | `rcar-v4h-sh` | `6.18.54-rcarv4h-sh` | [boards/rcar-v4h-sh](boards/rcar-v4h-sh/README.md) |

## Quick start

You need an Ubuntu 24.04 host or container and about 30GB of free disk space
per board.

### With the menu

```bash
./build.sh
```

Run without arguments on a terminal, `build.sh` opens a menu. Start here if
you are new to the repository.

```
┌───────────────────────── rdk-utils: rzv2h-rdk ───────────────────────────┐
│ Board:        RZ/V2H Robotic Development Kit (RDK), ver1 and ver101      │
│               (rzv2h-rdk)                                                │
│ Kernel type:  standard                                                   │
│ Built:        6.18.20-rzv2h-rdk                                          │
│ Output:       workspace/rzv2h-rdk/deploy                                 │
│ ┌──────────────────────────────────────────────────────────────────────┐ │
│ │R  Run again                     all, starts at once                  │ │
│ │1  Build everything              start here                           │ │
│ │2  Put the build on a board      over the network                     │ │
│ │3  Check the build               without a board                      │ │
│ │4  Rebuild one part only         kernel, modules, ...                 │ │
│ │5  Change kernel options         menuconfig                           │ │
│ │6  Delete the build output       sources are kept                     │ │
│ │-  ------------------------------------------------------------------ │ │
│ │S  Settings                      board, kernel type, options          │ │
│ │T  Check this PC                 install missing tools                │ │
│ └──────────────────────────────────────────────────────────────────────┘ │
├──────────────────────────────────────────────────────────────────────────┤
│                       <Select>            < Exit >                       │
└──────────────────────────────────────────────────────────────────────────┘
```

- Every task says what it does, shows the equivalent `./build.sh` command and
  asks before it runs.
- A build shows its steps with their times and a progress bar. The bar goes
  by the time each step took in the last run. Press Esc, or click, to stop it.
- "Run again" starts the last build command again at once.
- "Put the build on a board" asks for `<user>@<ip>` and the password, and
  tries the login and sudo before it copies anything.
- The menu remembers the board, the kernel type, the options and the board
  address for the next run. It remembers the password only if you agree.
- When a build used sources you changed in the workspace, the result says so.

The menu works with the keyboard and the mouse. It needs `dialog` and offers
to install it when it is missing. `./build.sh --menu` opens it too. Without a
terminal, as in scripts and CI, `build.sh` never opens the menu and never
prompts.

### With commands

```bash
./build.sh doctor <board>       # lists missing tools, then asks before installing them
./build.sh <board>              # everything: kernel, modules, boot chain, deploy
./build.sh <board> verify       # check the deploy tree
./build.sh <board> install <user>@<board-ip> --reboot     # copy it to the board
```

`rzv2h-rdk` also needs two proprietary tarballs in `boards/rzv2h-rdk/vendor/`
for the GPU and codec modules. Its [vendor/README.md](boards/rzv2h-rdk/vendor/README.md)
says where to get them.

The output is `workspace/<board>/deploy/`:

```
boot/                    kernel Image (or fitImage), device trees, boot files
usr/lib/modules/<release>/
deploy-info.txt          what was deployed, from which source
```

`install` copies that tree onto the running board over ssh. It takes the
password from `SSHPASS` or `--password`. Without a password it uses ssh keys
and passwordless sudo. It first runs `verify` and saves every file it replaces
on the board in `workspace/<board>/backup/<time>/` on this PC.
`install <user>@<board-ip> --restore` copies the newest backup back.
Then it replaces the module tree of the release, runs depmod and checks every
file. With `--reboot` it reboots the board, waits for it and checks that the
board runs the build it installed. `--dry-run` lists
what it would copy, and `--check` only tries the login and sudo. It never
touches the IPL or `uEnv.txt` on the board.
The board pages say what to look out for.

`build.sh` runs from any directory. `doctor`, which `all` also runs, asks on
a terminal before it installs missing host packages. `-y` installs them
without asking.

## Commands

```bash
./build.sh list                       # boards
./build.sh help <board>               # targets, sub-commands, variants, options, paths
./build.sh <board> [target] [sub] [args...] [--variant <name>] [-j <n>]
```

Targets every board has:

| Target | What it does |
|---|---|
| `kernel` | Builds the Image, the device trees and the in-tree modules. Sub-commands: `all defconfig menuconfig image dtbs modules install clean distclean reset-src` |
| `modules` | Builds the out-of-tree modules. `modules all <name>` builds one |
| `boot` | Builds the board's boot chain, for example the IPL or U-Boot |
| `deploy` | Collects what is built in `workspace/<board>/deploy/` |
| `all` | Runs `doctor`, then `kernel`, `modules`, `boot` and `deploy`. This is the default target |
| `clean` | Runs `clean` on every target. It keeps the sources and the kernel `.config` |
| `verify` | Checks the deploy tree without a board: the release, the variant, the module vermagic and the board files |
| `install` | `install <user@host> [--reboot] [--password <pw>] [--port <n>] [--wait <s>] [--dry-run] [--check] [--restore [<time>]]` |

Boards add their own targets, such as `ipl`. `./build.sh help <board>` lists them.

A second run only rebuilds what changed and does not fetch again.

## Variant

```bash
./build.sh <board> --variant preempt-rt
```

This builds the PREEMPT_RT kernel. Its release is the standard one plus `-rt`,
so its modules do not overwrite the standard ones on the board. Switching
variants regenerates the kernel config and rebuilds. `deploy`, `verify` and
`install` take the same `--variant` and refuse a build of the other variant.

## Kernel configuration

```bash
./build.sh <board> kernel menuconfig
./build.sh <board>                    # keeps the changed .config
./build.sh <board> kernel defconfig   # back to the board defconfig
```

The tool regenerates a `.config` that it generated itself on every build. It
keeps a `.config` you changed afterwards with menuconfig or an editor.

## Overriding paths and pins

You can set any variable from a board's `board.conf` that holds one value, or
from the path layout, in the environment. The environment wins over the file.
The lists in `board.conf`, written with `( )`, change only in the file.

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
| `KERNEL_REV` | the commit pinned in `board.conf`. Empty builds the tree as it is |
| `EXT_MODULES_SRC_DIR` | `$WORKSPACE_DIR/ext-modules` |
| `KERNEL_MODULES_OUTPUT_DIR` | `$WORKSPACE_DIR/kernel-modules` |
| `DOWNLOAD_DIR` | `$WORKSPACE_DIR/downloads` |
| `DEPLOY_DIR` | `$WORKSPACE_DIR/deploy` |
| `JOBS` | `nproc` |
| `USE_CCACHE` | `1`. The build compiles through `ccache` when it is installed. `0` turns that off |

With `ccache` installed (`sudo apt install ccache`), a build after `clean` or
after a change of the kernel variant takes most objects from the cache
instead of compiling them again. The first build fills the cache.

## Changing the sources

You can edit the sources in `workspace/<board>/` and build again. The build
uses your changes and says so in a line `Modified source: ...`. `all` lists
those lines again at the end, and the menu shows them in its result box.

| Source | Changed files | Your own commits | Back to the pinned source |
|---|---|---|---|
| kernel | built | built, if they are on top of the pinned commit | `kernel reset-src` discards changed and new source files. It keeps `.config` and the build |
| TF-A of `rcar-v4h-sh` | built | built, if they are on top of the pinned commit | `git checkout` in the source tree |
| out-of-tree modules | built | built, if they are on top of the pinned commit | `modules fetch <name>` |
| IPL of `rzv2h-rdk` | built | built | `ipl force` |
| U-Boot of `rcar-v4h-sh` | built | built | `uboot fetch` |

The build stops, and changes nothing, when your work is not based on the
pinned commit. That happens when you check out another commit, or when an
update of this repository moves the pin. A module that comes as a tarball
builds your changes too, but the build cannot tell that it has any.

## Troubleshooting

Every error starts with `Error:` and says what to do. The menu keeps the log
of each run in `workspace/<board>/logs/`.

| You see | What to do |
|---|---|
| `host tools missing`, or a command is `not found` | `./build.sh doctor <board>` |
| a vendor tarball is `not found` (`rzv2h-rdk`) | Put it in `boards/rzv2h-rdk/vendor/`, see its README |
| `another build.sh is already running` | Wait for the other run, or close the other menu |
| `the customized .config was generated for variant ...` | Build with that variant, or drop your options with `kernel defconfig --variant <name>` |
| `... is at <commit>, not at the pinned ...` | Put your work on top of the pinned commit, or go back with `kernel reset-src` or `modules fetch <name>` |
| `the kernel patch ... does not apply` | Your change touches the same lines. Remove it, or run `kernel reset-src` |
| `Skip: modules: <name>.ko not built` | `./build.sh <board> modules`, and read its error |
| `nothing built to deploy`, `no deploy tree` | `./build.sh <board>` |
| `verify` prints `FAIL` | The line names the cause. Build everything again with one variant and one set of options |
| `cannot log in`, `sudo failed` | Check the address and the password with `install <user@host> --check` |
| `did not come back within ...` | Look at the board's console. A slow board needs `--wait <seconds>` |
| `the board runs another build` | The board boots its kernel from another partition or device than the rootfs |
| the board misbehaves after `install` | `./build.sh <board> install <user@host> --restore --reboot` |

To start again, `./build.sh <board> clean` removes the build output and keeps
the sources. Deleting `workspace/<board>/` removes the sources too.

## Adding a board

A board is one directory under `boards/`. Nothing in `build.sh` or `lib/`
changes. A board starts as a `board.conf` of seven lines.
[docs/adding-a-board.md](docs/adding-a-board.md) goes through it step by step,
and [docs/board-reference.md](docs/board-reference.md) lists every key.

## License

[BSD 3-Clause](LICENSE).
