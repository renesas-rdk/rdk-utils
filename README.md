# rdk-utils

Build the Linux kernel, out-of-tree modules and boot chain for Renesas
development boards from source with one script, `build.sh`. The same script
checks the build and copies it to a running board over ssh.

| Board | `<board>` | Kernel release | Board page |
|---|---|---|---|
| RZ/V2H Robotic Development Kit (RDK), ver1 and ver101 | `rzv2h-rdk` | `6.18.20-rzv2h-rdk` | [docs/boards/rzv2h-rdk.md](docs/boards/rzv2h-rdk.md) |
| R-Car V4H Sparrow Hawk | `rcar-v4h-sh` | `6.18.54-rcarv4h-sh` | [docs/boards/rcar-v4h-sh.md](docs/boards/rcar-v4h-sh.md) |

Most steps are the same for both boards. Where a board differs, this page
says so and the board page has the details.

- [docs/commands.md](docs/commands.md): every target, option and variable.
- [docs/boards/README.md](docs/boards/README.md): what each board supports.
- [docs/own-module.md](docs/own-module.md): build a kernel module of your
  own.
- [docs/troubleshooting.md](docs/troubleshooting.md): errors that need more
  than their own message.

## Quick start

You need an Ubuntu 24.04 host or container and about 10GB of free disk space
per board.

```bash
./build.sh doctor <board>       # lists missing tools, then asks before installing them
./build.sh <board>              # kernel, modules, deploy
./build.sh <board> verify       # check the result on this PC
./build.sh <board> install <user>@<board-ip> --reboot     # copy it to the board
```

Read [Install the build on your board](#install-the-build-on-your-board)
before you run the last line. It overwrites the kernel on the board.

Some boards need files or hardware setup first; see the "Before you start"
section of your board page.

### The menu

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
│ IPL_BOARDS:   ver101                                                     │
│ IPL_MODE:     remoteproc                                                 │
│ Built:        6.18.20-rzv2h-rdk                                          │
│ Output:       workspace/rzv2h-rdk/deploy                                 │
│ ┌──────────────────────────────────────────────────────────────────────┐ │
│ │R  Run again                     build the kernel, starts at once     │ │
│ │1  Build the kernel              Image, DTBs, modules, to install     │ │
│ │2  Put the build on a board      over the network                     │ │
│ │3  Build the IPL                 boot loader, flashed separately      │ │
│ │4  Change kernel options         menuconfig                           │ │
│ │5  Reset ...                     discard config or source changes     │ │
│ │6  Delete the build output       sources are kept                     │ │
│ │-  ------------------------------------------------------------------ │ │
│ │S  Settings                      board, kernel type, options          │ │
│ │T  Check this PC                 install missing tools                │ │
│ └──────────────────────────────────────────────────────────────────────┘ │
├──────────────────────────────────────────────────────────────────────────┤
│                       <Select>            < Exit >                       │
└──────────────────────────────────────────────────────────────────────────┘
```

- The lines above the list show the board, the kernel type, the options of
  the board and what is built.
- Each task explains what it does, shows the matching `./build.sh` command,
  and asks before running.
- Builds show each step with its state and duration, and the last line of
  the log. Press Esc or click to cancel.
- **Run again** repeats the last build command immediately. It asks first
  when that command discards something, and for an install it asks for the
  board again.
- **Build the kernel** is the only kernel build in the menu: after a change
  to a driver or a device tree it rebuilds only what changed, and its output
  is what **Put the build on a board** copies. To build one part alone, use
  the command line (see [Other tasks](#other-tasks)). When it ends, it runs
  `verify` and shows the result.
- **Build the IPL** builds the boot loader package. Nothing writes it to the
  board; see [Build and write the IPL](#build-and-write-the-ipl).
- **Reset ...** puts the kernel options back to the board default
  (`kernel defconfig`) or discards your changes to a source tree
  (`reset-src`). It asks first.
- **Put the build on a board** asks for `<user>@<ip>` and a password, then
  checks login and sudo before copying anything.
- The menu saves your board, kernel type, options and board address for next
  time. It saves the password only if you allow it.
- If the build used sources you changed in the workspace, the result says so.

The menu supports keyboard and mouse and needs `dialog` (it offers to install
it if missing). `./build.sh --menu` also opens it. Without a terminal (scripts,
CI), `build.sh` never opens the menu or prompts.

## Build everything for your board

**Goal:** a complete, consistent build in `workspace/<board>/deploy/`.

**Before you start:** some boards need vendor files that are not in git; see
your board page.

1. Check your PC. Answer `y` if `doctor` offers to install packages:

   ```bash
   ./build.sh doctor <board>
   ```

2. Build:

   ```bash
   ./build.sh <board>
   ```

3. Check the result:

   ```bash
   ./build.sh <board> verify
   ```

**What you see:** the build prints `==> <board>: <target> all` at the start
of each step. The first run downloads several GB of sources. A line
`Important: ...` at the end names something you must do on the board.

**Check:** `verify` ends with `0 failed`:

```
Result
  46 passed, 0 failed
```

The number of checks differs per board.

**Undo:** `./build.sh <board> clean` removes the build output. It keeps the
sources and your kernel configuration.

## Install the build on your board

**Goal:** the board runs the kernel and the modules you built.

**Before you start:**

- The board runs Linux and you can reach it with `ssh <user>@<board-ip>`.
- `<user>` can run `sudo` on the board.
- `verify` ends with `0 failed`.
- Some boards differ here; see the install section of your board page.

> **Warning:** The next steps overwrite the kernel, the device trees and the
> module tree on the board, and step 2 reboots it. If the new kernel does
> not boot, `--restore` cannot reach the board. Read the Recovery section of
> your board page first:
> [rzv2h-rdk](docs/boards/rzv2h-rdk.md#recovery),
> [rcar-v4h-sh](docs/boards/rcar-v4h-sh.md#recovery).

1. Try the login. This copies nothing:

   ```bash
   SSHPASS=<password> ./build.sh <board> install <user>@<board-ip> --check
   ```

   ```
   Board runs 6.18.20-rzv2h-rdk
   Login and sudo on <user>@<board-ip> work.
   ```

2. Install and reboot:

   ```bash
   SSHPASS=<password> ./build.sh <board> install <user>@<board-ip> --reboot
   ```

Leave out `SSHPASS` if you log in with an ssh key and have passwordless sudo.

**What you see:** the `verify` output, then:

```
==> Installing <release> from .../workspace/<board>/deploy on <user>@<board-ip>
Backup: .../workspace/<board>/backup/<time> (...)
Go back: ./build.sh <board> install <user>@<board-ip> --restore --reboot
==> Rebooting <user>@<board-ip>
board back after ~20s
  ok    running <release>
  ok    it is the installed build (...)
```

**Check:** every line after the reboot starts with `ok`. On the board,
`uname -r` prints the release of your build.

**Undo:** see [Undo an install](#undo-an-install).

`install` never writes the IPL or `/boot/uEnv.txt`.
[docs/commands.md](docs/commands.md#install) lists every option and each
step of `install`.

## Undo an install

**Goal:** the board has the files it had before the last `install`.

**Before you start:** the board still boots and answers on ssh. If it does
not, see the Recovery section of your board page.

`install` saves everything it replaces in `workspace/<board>/backup/<time>/`
on your PC before it changes the board.

> **Warning:** The next step overwrites the kernel, the device trees and the
> module tree on the board again, and reboots it.

1. Restore the newest backup and reboot:

   ```bash
   SSHPASS=<password> ./build.sh <board> install <user>@<board-ip> --restore --reboot
   ```

**Check:** after the last `Board runs` line, `--restore` prints
`ok    it is the kernel from before the install`.

To restore an older backup, name it: `--restore <time>`. Backups stay until
you remove them.

If the kernel of the board came from a Debian package, `install` put that
package on hold and `--restore` takes the hold off; see
[Boards with a packaged kernel](docs/commands.md#boards-with-a-packaged-kernel).

## Other tasks

| Goal | Command | Notes |
|---|---|---|
| Build the PREEMPT_RT kernel | `./build.sh <board> --variant preempt-rt` | `verify` and `install` need no `--variant`. See [Kernel variants](docs/commands.md#kernel-variants) |
| Change kernel options | `./build.sh <board> kernel menuconfig`, then `./build.sh <board>` | Later builds keep your `.config`. `kernel defconfig` goes back. You can also edit the board's defconfig file by hand. See [Kernel configuration](docs/commands.md#kernel-configuration) |
| Rebuild one part | `./build.sh <board> kernel` or `modules`, then `deploy` and `verify` | After a kernel rebuild you do not rebuild `modules`, unless `deploy` says so. Some boards need one more step; see your board page |
| Build sources you edited | Edit in `workspace/<board>/`, then build | The build prints `Modified source: ...`. See [the rules](docs/commands.md#building-your-own-source-changes) |
| Build a kernel module of your own | See [docs/own-module.md](docs/own-module.md) | By hand against the kernel of the workspace, or as a module of the board |
| Remove the build output | `./build.sh <board> clean` | Keeps the sources and `.config` |
| See what a board can do | `./build.sh help <board>` | Targets, sub-commands, variants, options, paths |

### Build and write the IPL

> **Warning:** Writing the IPL can leave a board unable to boot. `build.sh`
> never writes the IPL. A new kernel does not need a new IPL. Write the IPL
> only when you need to.

`./build.sh <board>` does not build the IPL. `./build.sh <board> ipl`, or
**Build the IPL** in the menu, does.

The files, the tools and the hardware setup differ on every board. Follow
your board page: [rzv2h-rdk](docs/boards/rzv2h-rdk.md#write-the-ipl),
[rcar-v4h-sh](docs/boards/rcar-v4h-sh.md#write-the-ipl).

## License

[BSD 3-Clause](LICENSE).
