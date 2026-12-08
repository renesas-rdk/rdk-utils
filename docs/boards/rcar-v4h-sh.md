# rcar-v4h-sh

- **Board:** R-Car V4H Sparrow Hawk. Also called Sparrow Hawk. The device
  trees name it `r8a779g3-sparrow-hawk`.
- **`<board>`:** `rcar-v4h-sh`

This page states what differs from the [README](../../README.md) and the
[command reference](../commands.md).

## What you can build

| What | Command | Output |
|---|---|---|
| Kernel, modules, fitImage and the deploy tree | `./build.sh rcar-v4h-sh` | `workspace/rcar-v4h-sh/deploy/` |
| Kernel `6.18.54-rcarv4h-sh`, device trees, in-tree modules | `./build.sh rcar-v4h-sh kernel` | in the kernel tree |
| PREEMPT_RT kernel `6.18.54-rcarv4h-sh-rt` | add `--variant preempt-rt` | |
| Out-of-tree modules | `./build.sh rcar-v4h-sh modules` | staged in `workspace/rcar-v4h-sh/kernel-modules/` |
| One module | `./build.sh rcar-v4h-sh modules all cmem` | |
| `fitImage`, after a kernel or `boot.cmd` change | `./build.sh rcar-v4h-sh fitimage` | `workspace/rcar-v4h-sh/fitimage/fitImage` |
| U-Boot `flash.bin` | `./build.sh rcar-v4h-sh uboot` | `workspace/rcar-v4h-sh/u-boot-release/` |
| IPL burning package | `./build.sh rcar-v4h-sh ipl` | `workspace/rcar-v4h-sh/ipl-burning/` |

The board does not boot a plain `Image`. It boots `fitImage`, which carries
the kernel. After `kernel`, run `fitimage` and `deploy`, or run `all`.

Out-of-tree modules, in build order:

| Module | What it builds | Source |
|---|---|---|
| `cmem` | `cmemdrv.ko`, the contiguous memory allocator | git |
| `qos` | `qos.ko`, the bus QoS driver | git |
| `gles` | `pvrsrvkm.ko`, the PowerVR GPU driver, plus its GPU firmware | tarball, downloaded by the build |

### Boot chain targets

| Target | Sub-commands (default first) | Builds | Needed to boot a new kernel |
|---|---|---|---|
| `bl31` | `all clean reset-src` | TF-A BL31. Every FIT configuration loads it | yes |
| `initramfs` | `all clean` | A static busybox with the PCIe driver and its firmware. It mounts a root file system that is not on eMMC or SD | yes |
| `fitimage` | `all clean` | `fitImage`: kernel, base device tree, overlays, BL31, initramfs and the boot script | yes |
| `uboot` | `all clean reset-src` | U-Boot `flash.bin` | no |
| `ipl` | `all clean` | The package that writes `flash.bin` to the QSPI flash | no |

`all` runs `kernel modules bl31 initramfs fitimage deploy`. It leaves out
`uboot` and `ipl`, because the board boots a new kernel without them. `ipl`
builds both, because it runs `uboot` first.

- `fitimage` builds `bl31` and `initramfs` when their output is missing. It
  builds `initramfs` again when the kernel's PCIe module or the init script
  is newer.
- `bl31` compiles TF-A from the start on every run, and `initramfs` and
  `fitimage` pack their output again. A run of `all` without a change
  therefore still takes some time.
- `uboot` builds only when the source, the patches or the configuration
  changed. `uboot clean` forces a build and keeps the source.
- `ipl` runs `uboot` first.

### Options

This board has no options. The sources of the boot chain are in
`workspace/rcar-v4h-sh/arm-trusted-firmware/` and
`workspace/rcar-v4h-sh/u-boot/`.

### Building your own boot chain changes

Same as the [shared rules](../commands.md#building-your-own-source-changes),
plus:

| Source | Changed files | Your own commits | Back to the pinned source |
|---|---|---|---|
| TF-A | built | built, if they are on top of the pinned commit | `bl31 reset-src` |
| U-Boot | built | built | `uboot reset-src` |

`uboot` works only in a clone that it made itself. It refuses any other
directory at `workspace/rcar-v4h-sh/u-boot/`.

## Before you start

### Host packages

`./build.sh doctor rcar-v4h-sh` asks for these on top of the shared list:

| Needed for | Ubuntu packages |
|---|---|
| `fitimage`, `verify` | `u-boot-tools`, `device-tree-compiler` |
| `initramfs` | `file` |

`doctor` does not check the packages of `uboot` and `ipl`, because `all` does
not build them. Each of the two targets names what is missing when it starts.

| Needed for | Ubuntu packages |
|---|---|
| `uboot` | `swig`, `srecord`, `python3-dev`, `python3-pyelftools`, `python3-setuptools`, `libgnutls28-dev` |
| `ipl` | `unzip` |

`uboot` needs `aarch64-linux-gnu-gcc` version 13 or later.

To write the IPL from Linux, `run.sh` needs the Python modules `serial`,
`colorama` and `tqdm`. It installs them in a local virtual environment when
`python3-venv` is installed. Or install `python3-serial`,
`python3-colorama` and `python3-tqdm`.

### Hardware

- `install` needs the board running Linux, on the network, with ssh.
- To write the IPL you need a USB cable from the board's serial port to your
  PC and access to DIP switch SW2. The burning tool talks at 921600 baud.

### uEnv.txt, once per board

The board keeps its own `/boot/uEnv.txt`. `install` never writes it.

1. Copy the template [boot/uEnv.txt](../../boards/rcar-v4h-sh/boot/uEnv.txt)
   to `/boot/uEnv.txt` on the board. Every setting in the template is
   commented out.
2. Set what you need:

| Variable | Effect |
|---|---|
| `fan=pwm` or `fan=argon40` | Applies that fan overlay. Without it the board gets no fan overlay |
| `disable_uio=1` | Leaves out the UIO overlay |
| `conf_append=#<name>` | Adds FIT configurations after the detected ones, for example `#j2-imx219` |
| `bootargs=...` | Replaces the whole kernel command line. Include `root=` |

## How the board boots

1. U-Boot runs `autoconf_mmc`: it imports `/boot/uEnv.txt` and loads
   `/boot/fitImage` from partition 1 of the eMMC or SD card.
2. U-Boot runs the script inside the fitImage,
   [boot/boot.cmd](../../boards/rcar-v4h-sh/boot/boot.cmd).
3. The script probes the cameras on J1 and J2 and the display on J4, and
   reads `fan`, `disable_uio` and `conf_append`.
4. The script boots the matching FIT configuration, for example
   `#default#fan-argon40#uio`.
5. If that configuration does not boot, the script boots without overlays.

When `root=` in `bootargs` is not an `mmcblk` device, the script boots
through the initramfs. The initramfs loads the PCIe driver, waits up to 30
seconds for the root device and switches to it. `root=` can be
`/dev/<device>`, `UUID=<uuid>` or `LABEL=<label>`.

The U-Boot environment also has `autoconf_nvme` and `autoconf_usb`. They
load `/boot/fitImage` from partition 1 of an NVMe or USB disk.

## Install / flash

### Kernel and modules: `install`

Same as the [common install](../../README.md#install-the-build-on-your-board),
except:

- `install` writes `/boot/fitImage`, `/boot/r8a779g3-sparrow-hawk.dtb` and
  `/boot/r8a779g3-sparrow-hawk-*.dtbo`, not `/boot/Image`.
- `install` also writes the PCIe PHY firmware and the GPU firmware to
  `/usr/lib/firmware/`, and the `cmemdrv` and `qos` headers to
  `/usr/include/`.
- `install` copies the files in
  [boards/rcar-v4h-sh/rootfs/](../../boards/rcar-v4h-sh/rootfs) to the same
  paths on the board. They load `cmemdrv`, `pvrsrvkm` and `uio_pdrv_genirq`
  at boot and set their parameters. To change one, such as the size that
  `cmemdrv` reserves, edit the file there and run `deploy`. A file of the
  same name in `/etc/modprobe.d/` on the board wins over the installed one.
- `/boot/fitImage` is one file. After you install both variants, the board
  boots the one you installed last.
- After `--reboot`, the check also expects `cmemdrv`, `pvrsrvkm` and
  `uio_pdrv_genirq` to be loaded.

Never installed this way:

| What | Why | How it gets on the board |
|---|---|---|
| U-Boot `flash.bin` and the IPL package | They go to the QSPI flash, not to the root file system | [Write the IPL](#write-the-ipl) |
| `/boot/uEnv.txt` | The board keeps its own settings | by hand, [once](#uenvtxt-once-per-board) |

`verify` adds these checks for this board:

- `boot/fitImage` parses and has the kernel, the device tree, BL31, the
  initramfs, the boot script and every overlay configuration.
- The kernel and the device tree inside the fitImage are the ones of the
  current kernel build.
- The PCIe module inside the initramfs is built for this kernel.
- Every overlay applies to the base device tree.
- The three out-of-tree modules, the PCIe and GPU firmware and the module
  settings are there.
- The IPL package, if it is built: its files, the size and content of
  `flash.bin`, and the U-Boot environment. `install` skips this check.

### Write the IPL

> **Warning:** This overwrites the boot loader in the QSPI flash. A wrong or
> interrupted write leaves the board unable to boot from the flash. Do not
> power off or unplug the cable while the tool writes. If the board does not
> start afterwards, see [Recovery](#recovery).

A new kernel does not need a new IPL. Write the IPL only when you need the
U-Boot of this repository.

`build.sh` only builds the package. The package writes the flash.

1. Build the package:

   ```bash
   ./build.sh rcar-v4h-sh ipl
   ```

2. Check the package:

   ```bash
   ./build.sh rcar-v4h-sh verify
   ```

   The section `IPL burning package` must show no `FAIL`.
3. Power off the board.
4. Set DIP switch SW2: 1 to 4 OFF, 5 to 8 ON.
5. Connect the board to the PC with the USB cable.
6. Close every program that has the serial port open.
7. Start the tool. On Linux:

   ```bash
   workspace/rcar-v4h-sh/ipl-burning/run.sh
   ```

   On Windows, copy the directory `ipl-burning` to the PC and run `run.bat`.
8. Press Enter when the tool asks, then power on the board. The tool looks
   for the board on every serial port for 30 seconds.
9. Wait until the tool has written `flash.bin` at flash address 0 and
   `rcar_gen4_pcie.bin` at 0x300000.
10. Power off the board.
11. Set DIP switch SW2: 1 to 3 ON, 4 OFF, 5 to 8 ON.
12. Power on. The board boots with the new U-Boot.

The tool prints both switch settings as a picture before each step.

To undo, write the previous `flash.bin` the same way. Keep a copy of a
package that works.

## Recovery

### The board boots, but misbehaves after `install`

Restore the backup; see
[Undo an install](../../README.md#undo-an-install).

Without a backup, reinstall the kernel package of the board image; see
[Boards with a packaged kernel](../commands.md#boards-with-a-packaged-kernel).

### The board does not boot after `install`

`--restore` needs ssh, so it cannot help here. What you have:

- If an overlay is the cause, the boot script boots without overlays by
  itself. Watch the serial console.
- The backup of the install is on your PC, in
  `workspace/rcar-v4h-sh/backup/<time>/`. `files.tar.gz` holds the replaced
  files with paths relative to `/`. If the root file system is on an SD
  card, you can mount the card on your PC.
- From the U-Boot prompt, `run autoconf_usb` or `run autoconf_nvme` boots
  another disk; see [How the board boots](#how-the-board-boots).

### The board does not start after an IPL write

The download mode of SW2 loads the flash writer over the serial port, so it
works with a bad flash.

1. Repeat [Write the IPL](#write-the-ipl) from step 3, with a package that
   is known to work.
2. If the tool prints `ERROR: Target board is not found.`, check the switch
   setting, the cable, and that no other program has the port open.

## Known issues

| Issue | Workaround |
|---|---|
| `gles` comes from a tarball. The build uses your changes to it but prints no `Modified source:` line | Keep track of those changes yourself |
| The standard and the PREEMPT_RT kernel share `/boot/fitImage` | Install the variant you want last |
| `verify` fails with `fitImage kernel differs from ...` after you rebuilt the kernel | Run `./build.sh rcar-v4h-sh fitimage`, then `deploy`, with the same `--variant` |
