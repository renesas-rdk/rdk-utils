# rzv2h-rdk

- **Board:** RZ/V2H Robotic Development Kit. Also called RDK, RZ/V2H RDK.
- **`<board>`:** `rzv2h-rdk`
- **Versions:** ver1 and ver101. One `<board>` name covers both.

| Version | RAM | Device tree U-Boot loads | IPL |
|---|---|---|---|
| ver1 | 16GB | `rzv2h-rdk-ver1.dtb` | `IPL_BOARDS=ver1` |
| ver101 | 8GB | `rzv2h-rdk-ver101.dtb` | `IPL_BOARDS=ver101` (default) |

Both versions use the same kernel and the same modules. Only the IPL and the
device tree differ.

This page states what differs from the [README](../../README.md) and the
[command reference](../commands.md).

## What you can build

| What | Command | Output |
|---|---|---|
| Kernel, modules and the deploy tree | `./build.sh rzv2h-rdk` | `workspace/rzv2h-rdk/deploy/` |
| Kernel `6.18.20-rzv2h-rdk`, device trees, in-tree modules | `./build.sh rzv2h-rdk kernel` | in the kernel tree |
| PREEMPT_RT kernel `6.18.20-rzv2h-rdk-rt` | add `--variant preempt-rt` | |
| Out-of-tree modules | `./build.sh rzv2h-rdk modules` | staged in `workspace/rzv2h-rdk/kernel-modules/` |
| One module | `./build.sh rzv2h-rdk modules all vspm` | |
| IPL: BL2 and FIP (TF-A BL31 and U-Boot) | `./build.sh rzv2h-rdk ipl` | `workspace/rzv2h-rdk/ipl-out/rzv2h-rdk-<ver>/` |
| IPL for both versions | `IPL_BOARDS="ver1 ver101" ./build.sh rzv2h-rdk ipl` | |

`all` runs `kernel modules deploy`. `boot` runs `ipl`, which `all` leaves
out.

Out-of-tree modules, in build order:

| Module | What it is | Source |
|---|---|---|
| `mmngr`, `mmngrbuf` | memory manager | git |
| `vspm`, `vspm_if` | VSP manager and its interface | git |
| `mali_kbase` | Mali-G31 GPU driver | vendor tarball |
| `uvcs_drv` | video codec driver | vendor tarball |

### Options

Set these in the environment, or under **Settings** in the menu.

| Variable | Default | Choices |
|---|---|---|
| `IPL_BOARDS` | `ver101` | `ver101`, `ver1`, `"ver1 ver101"` |
| `IPL_MODE` | `remoteproc` | `remoteproc`, `ca55-1.8ghz`, `cm33-coldboot` |

`IPL_MODE` sets who starts the CM33 and CR8 cores, and the CA55 clock.

| `IPL_MODE` | What it means | Boot from | `enable_overlay_remoteproc=1` in `/boot/uEnv.txt` |
|---|---|---|---|
| `remoteproc` | Linux starts the CM33 and CR8 cores with remoteproc, or U-Boot starts them | xSPI or SD | keep it |
| `ca55-1.8ghz` | BL2 loads the CM33 firmware. The CA55 runs at 1.8GHz | xSPI only | remove it, or comment it out with `#` |
| `cm33-coldboot` | The CM33 boots first and starts the CA55 | xSPI only | remove it, or comment it out with `#` |

Build the kernel and the IPL with the same `IPL_MODE`:

- In the mode `ca55-1.8ghz`, the `kernel` target applies the patch
  `patches/kernel/0001-arm64-dts-renesas-r9a09g057-CA55-OPPs-for-1.8GHz-PLL.patch`
  to the kernel tree. In every other mode, the `kernel` target takes that
  patch out again.
- A build in a mode that needs action on the board ends with a line
  `Important: ...`.

### ipl sub-commands

| Sub-command | What it does |
|---|---|
| `all` | Checks out and patches TF-A and U-Boot, then builds. It builds a source tree with local changes as it is and prints `Modified source:` |
| `force` | Discards local changes, then does what `all` does |
| `clean` | Removes the output and keeps the sources |

The sources are in `workspace/rzv2h-rdk/ipl-work/`. The output is in
`workspace/rzv2h-rdk/ipl-out/`.
[ipl/README.md](../../boards/rzv2h-rdk/ipl/README.md) lists the output files
and the options behind each mode.

A changed TF-A or U-Boot tree does not get a pin or a patch that changed in
this repository. `ipl force` goes back to the pinned, patched sources.

## Before you start

### Vendor tarballs

`mali_kbase` and `uvcs_drv` build from two proprietary Renesas tarballs that
are not in git.

1. Download the tarballs as
   [vendor/README.md](../../boards/rzv2h-rdk/vendor/README.md) describes.
2. Put both in `boards/rzv2h-rdk/vendor/`.

Without the tarballs, the build leaves those two modules out:

- `modules` prints `Skip: <module>: ... not found` for each, and the build
  goes on. It ends with a line `Important: ...` that names them.
- `verify` prints `skip` for the two modules and does not fail.
- `install` keeps the `mali_kbase.ko` and `uvcs_drv.ko` that the board
  already has, if they fit the new kernel. It checks that their vermagic is
  the one of this kernel and that the kernel exports every symbol they need.
  After `--reboot` it loads them and prints `ok` or `FAIL`.
- A file that does not fit is not kept, and `install` says why. The board
  then has no GPU driver or no video codec driver.
- `install` on a board without those files, or with `--variant preempt-rt`
  on a board that has only the standard ones, also leaves the board without
  the two drivers.

The check cannot see a change inside a kernel structure. If you changed the
kernel configuration a lot, get the tarballs and build the two modules.

### Host packages

The shared list of `doctor` covers this board. Install
`device-tree-compiler` too; see [Known issues](#known-issues).

### Hardware

- The board boots the kernel from the microSD card: U-Boot reads
  `/boot/uEnv.txt`, `/boot/Image` and the device tree from partition 2.
- `install` needs the board running Linux, on the network, with ssh.
- To write the IPL you need the serial console and the boot mode switches.
  The [RDK Quick Setup Guide](https://renesas-rdk.github.io/rzv2h_rdk_documentation/latest/chapter-1/quick_setup_guide.html)
  shows the switch settings.
<!-- TODO: the switch positions for SCIF download mode, xSPI boot and SD boot are not in this repository. Copy them from the Quick Setup Guide once confirmed on ver1 and ver101. -->

### uEnv.txt, once per board

The board keeps its own `/boot/uEnv.txt`. `install` never writes it.

1. Copy the template [boot/uEnv.txt](../../boards/rzv2h-rdk/boot/uEnv.txt)
   to `/boot/uEnv.txt` on the board.
2. Set `enable_overlay_<name>=1` for each overlay you want U-Boot to apply.
3. To boot a root file system on an NVMe SSD, set `rootdev`. The kernel and
   `uEnv.txt` stay on the microSD card.
<!-- TODO: the template names the SPI overlay enable_overlay_spi, the overlay file is rzv2h-rdk-ext-spi.dtbo. Confirm the variable name against the U-Boot environment. -->

## Install / flash

### Kernel and modules: `install`

Same as the [common install](../../README.md#install-the-build-on-your-board),
except:

- `install` writes `/boot/Image`,
  `/boot/dtb/renesas/rzv2h-rdk-{ver1,ver101}.dtb`,
  `/boot/dtb/renesas/overlays/rzv2h-rdk-*.dtbo` and
  `/usr/lib/modules/<release>/`.
- The standard build has the same release as the stock kernel of the board,
  so `install` replaces the stock module tree. The backup holds the stock
  tree.
- `/boot/Image` is one file. After you install both variants, the board
  boots the one you installed last.
- `install` writes to the root file system that Linux runs from. U-Boot
  loads `/boot/Image` from microSD partition 2. If the root file system is
  elsewhere, for example on an SSD, the new kernel is not the one U-Boot
  loads. The check after `--reboot` then prints
  `FAIL  the board runs another build`.
- After `--reboot`, the check covers the release and the build. It does not
  check that the out-of-tree modules are loaded.

Never installed this way:

| What | Why | How it gets on the board |
|---|---|---|
| IPL (BL2, FIP) | It lives outside the root file system, in the xSPI flash or the raw area of the SD card | [Write the IPL](#write-the-ipl) |
| `/boot/uEnv.txt` | The board keeps its own settings | by hand, [once](#uenvtxt-once-per-board) |

`verify` adds these checks for this board:

- Both device trees are there and have `__symbols__`, which U-Boot needs to
  apply overlays.
- The overlays `audio-codec`, `can`, `ext-spi` and `remoteproc` are there.
- The device trees and each built IPL agree on the CA55 clock.
- Every out-of-tree module is in `extra/`.

### Write the IPL

> **Warning:** A wrong or interrupted IPL write leaves the board unable to
> boot. An IPL for the other board version programs the wrong DDR
> configuration. Check `IPL_BOARDS` against your board before you write.
> If the board does not start afterwards, see [Recovery](#recovery).

`build.sh` only builds the IPL. You write it yourself.

1. Build the IPL for your board version:

   ```bash
   IPL_BOARDS=ver101 ./build.sh rzv2h-rdk ipl
   ```

2. Open `workspace/rzv2h-rdk/ipl-out/rzv2h-rdk-<ver>/ipl-info.md`. It lists
   the files, the options and the flash addresses of this build.
3. Write the files as
   [ipl/README.md, section Flash](../../boards/rzv2h-rdk/ipl/README.md#flash)
   describes: with the Flash Writer for xSPI, or with `dd` for an SD card.
4. If the mode is `ca55-1.8ghz`, write the IPL before you boot the kernel of
   that build.
5. Set or remove `enable_overlay_remoteproc=1` in `/boot/uEnv.txt` as the
   table under [Options](#options) says.

## Recovery

### The board boots, but misbehaves after `install`

Restore the backup; see
[Undo an install](../../README.md#undo-an-install).

### The board does not boot after `install`

`--restore` needs ssh, so it cannot help here. What you have:

- The kernel is on the microSD card, partition 2. You can mount the card on
  your PC.
- The backup of the install is on your PC, in
  `workspace/rzv2h-rdk/backup/<time>/`. `files.tar.gz` holds the replaced
  files with paths relative to `/`, and `info.txt` names the kernel the
  board ran before.
- `install` does not change `/boot/uEnv.txt`. Check it on the card against
  the template anyway; a wrong `uEnv.txt` also stops the boot.
<!-- TODO: write the steps to put a backup back onto the card from a PC, after testing them on a board. -->

### The board does not start after an IPL write

The Flash Writer runs from internal RAM and is loaded over the serial port,
so a bad IPL in the flash does not stop it.

1. Put the board in SCIF download mode and start the Flash Writer again, as
   in [Write the IPL](#write-the-ipl).
2. Write an IPL that is known to work, built for your board version.
3. In the mode `remoteproc`, an SD card with the IPL in its raw area is a
   second way to boot.

## Known issues

| Issue | Workaround |
|---|---|
| `verify` reads the CA55 clock of the device tree with `fdtget`. `doctor` does not ask for it on this board. Without `fdtget`, `verify` takes every device tree for 1.7GHz and can report a false `FAIL` or a false `ok` for a `ca55-1.8ghz` build | `sudo apt install device-tree-compiler` |
| U-Boot has no RZ/V2H driver for PCIe, NVMe or USB3. It cannot load the kernel from an SSD | Keep the kernel on the microSD card and set `rootdev` in `uEnv.txt` |
| With the remoteproc overlay on, a remoteproc `stop` or `start` resets a core that U-Boot started and loads it again | none |
| `mali_kbase` and `uvcs_drv` come from tarballs. The build uses your changes to them but prints no `Modified source:` line | Keep track of those changes yourself |
