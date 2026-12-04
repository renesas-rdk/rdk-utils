# RZ/V2H RDK IPL for ver1 and ver101

This directory holds the tools that build the IPL for the two RZ/V2H RDK boards from
source. RDK is short for Robotic Development Kit. The IPL is BL2 and a FIP with BL31 and
U-Boot. The patches are in `../patches/`.

| Board | RAM | Ethernet PHY reset | TF-A `BOARD` | U-Boot defconfig | Kernel DT loaded by U-Boot |
|---|---|---|---|---|---|
| RDK ver1 | 16GB LPDDR4X (same as RZ/V2H EVK) | none (RC power-on reset) | `rdk_1` | `rzv2h-rdk-ver1_defconfig` | `boot/dtb/renesas/rzv2h-rdk-ver1.dtb` |
| RDK ver101 | 8GB Foresee LPDDR4X (4GB per channel) | P47 | `rdk_101` | `rzv2h-rdk-ver101_defconfig` | `boot/dtb/renesas/rzv2h-rdk-ver101.dtb` |

## Contents

```
../patches/trusted-firmware-a/   TF-A patches and series, which sets their order
../patches/u-boot/               U-Boot patches and series, which sets their order
../patches/kernel/               kernel patch for RZ_CA55_CPU_CLOCKUP: CA55 OPPs for 1.8GHz
../boot/uEnv.txt                 sample boot/uEnv.txt: DT overlays, rootfs on SSD
flash-writer/           Flash_Writer_SCIF_RZV2H_DEV_INTERNAL_MEMORY.mot, prebuilt. It runs
                        from internal RAM and works on both boards
machine-features.conf   IPL options that build_ipl.sh reads
build_ipl.sh            builds the two components below
```

| Component | Repository | Commit |
|---|---|---|
| TF-A | https://github.com/renesas-rz/rzg_trusted-firmware-a.git | `3c83dd6f498574d7e8d029c4b1545f36c6d6e083` |
| U-Boot | https://github.com/renesas-rz/renesas-u-boot-cip.git | `8e0b7870026f1c7debdc503435fa51bfa3ae7006` |

`../board.conf` pins both, in `TFA_URL`, `TFA_REV`, `UBOOT_URL` and `UBOOT_REV`.

## Options

The options and the modes below follow the RZ/V2H Multi-OS Package Quick Start Guide
(R01QS0077EJ0420). The default is `RZ_SRAM_REGION_ACCESS` and `RZ_REMOTEPROC`.

| Option | Default | TF-A make option | Effect on the IPL |
|---|---|---|---|
| `RZ_SRAM_REGION_ACCESS` | on | `ENABLE_SRAM_REGION_ACCESS_MCPU=1` | Sets the MCPU SRAM region to unprivileged, so Linux can access it |
| `RZ_REMOTEPROC` | on | none | No change to the IPL. Set `enable_overlay_remoteproc=1` in `boot/uEnv.txt`, see Notes |
| `RZ_CM33_COLDBOOT` | off | `ENABLE_RZV2H_CM33_BOOT=1` | CM33 cold boot. CM33 boots first from xSPI, then starts CA55. BL2 and the FIP move to other xSPI addresses, see Flash |
| `RZ_CM33_FIRMWARE_LOAD` | off | `ENABLE_CM33_FIRMWARE_LOAD=1` | BL2 loads the CM33 firmware from xSPI and starts CM33. Works with xSPI boot only |
| `RZ_CA55_CPU_CLOCKUP` | off | `ENABLE_CA55_CLOCKUP=1` | CA55 runs at 1.8GHz. Apply `../patches/kernel/0001-*-CA55-OPPs-for-1.8GHz-PLL.patch` to the kernel, see the next section |

`build_ipl.sh` accepts these combinations and rejects the others:

| Mode | Options | Boot |
|---|---|---|
| Remoteproc (default) | `RZ_SRAM_REGION_ACCESS RZ_REMOTEPROC` | xSPI or SD |
| CM33/CR8 started from U-Boot | `RZ_SRAM_REGION_ACCESS` | xSPI or SD |
| CA55 cold boot with CA55 at 1.8GHz | `RZ_CM33_FIRMWARE_LOAD RZ_CA55_CPU_CLOCKUP` | xSPI |
| CM33 cold boot | `RZ_CM33_COLDBOOT` | xSPI |

- `RZ_REMOTEPROC` cannot be combined with `RZ_CM33_COLDBOOT`, `RZ_CM33_FIRMWARE_LOAD` or
  `RZ_CA55_CPU_CLOCKUP`.
- `RZ_CM33_COLDBOOT` cannot be combined with `RZ_CM33_FIRMWARE_LOAD` or `RZ_CA55_CPU_CLOCKUP`.
- With `RZ_CM33_COLDBOOT` or `RZ_CM33_FIRMWARE_LOAD`, only the xSPI BL2 is built.

Select the options in one of three ways:
- edit `machine-features.conf` and comment or uncomment the `MACHINE_FEATURES:append` lines
- pass `-c <file>` to use another file
- pass `-f "<list>"` to override the file

`./build.sh rzv2h-rdk ipl` does not read the file by default. It takes the options from
`IPL_MODE`, and the menu offers that under Settings. Its modes are `remoteproc`,
`ca55-1.8ghz` and `cm33-coldboot`. The mode with CM33/CR8 started from U-Boot has no name
there, because its IPL is the one of `remoteproc`. `IPL_MODE=custom` reads
`machine-features.conf`.

## Kernel patch for CA55 1.8GHz

With `RZ_CA55_CPU_CLOCKUP`, PLLCA55 runs at 1.8GHz instead of 1.7GHz. The CA55 OPP table of
the kernel, in `r9a09g057.dtsi`, must then list 1.8GHz, 900MHz, 450MHz and 225MHz.
`../patches/kernel/0001-arm64-dts-renesas-r9a09g057-CA55-OPPs-for-1.8GHz-PLL.patch` makes
that change. The kernel branch does not have it because it is wrong in the other modes. A
build with `RZ_CA55_CPU_CLOCKUP` copies the patch to the output directory and names it in
`ipl-info.md`.

`./build.sh rzv2h-rdk` with `IPL_MODE=ca55-1.8ghz` applies the patch to the kernel tree by
itself, and takes it out again in the other modes. If you build the kernel another way,
apply it and rebuild the device trees:

```sh
git -C <linux-rz> am <path>/0001-arm64-dts-renesas-r9a09g057-CA55-OPPs-for-1.8GHz-PLL.patch
```

## Build with the script

The host needs:
- git, make, gcc and objcopy
- the OpenSSL headers (`libssl-dev`), which fiptool needs
- an AArch64 cross toolchain, for example the Arm GNU Toolchain `aarch64-none-linux-gnu-` or
  Ubuntu `gcc-aarch64-linux-gnu`

`./build.sh rzv2h-rdk ipl` runs the script for the boards in `IPL_BOARDS`, with the options
from `IPL_FEATURES` or `IPL_FEATURES_FILE`. It puts `WORK_DIR` and `OUT_DIR` under
`workspace/rzv2h-rdk/`. You can also run the script on its own:

```sh
cd boards/rzv2h-rdk/ipl
export CROSS_COMPILE=aarch64-linux-gnu-

./build_ipl.sh                                                # ver101, options from machine-features.conf
./build_ipl.sh ver1 ver101                                   # both boards
./build_ipl.sh -c my-features.conf ver101                    # another options file
./build_ipl.sh -f "RZ_CM33_FIRMWARE_LOAD RZ_CA55_CPU_CLOCKUP" ver101
./build_ipl.sh -k                                            # rebuild work/ as it is, with local edits
./build_ipl.sh -F                                            # discard local edits, patch again
./build_ipl.sh -h                                            # help
```

The output goes to `out/rzv2h-rdk-<ver>/`. The script keeps the sources in
`work/rzv2h-rdk-<ver>/{u-boot,trusted-firmware-a}`.

### Changing U-Boot or TF-A

Each run checks out the pinned commits again and applies the patches in `../patches/u-boot/`
and `../patches/trusted-firmware-a/`, in the order of their `series` file. It then commits
the result as `build_ipl.sh: patches from series`. Everything after that commit counts as a
local change, whether it is an edit, a new file or a commit of your own.

- Without `-k` or `-F`, the script stops if a tree has local changes. It lists them, does
  not touch `out/` and deletes nothing.
- `-a` builds a tree that has local changes as it is, and checks out and patches the other
  trees. It prints a `Modified source:` line for each tree it keeps, and `ipl-info.md` names
  them. A kept tree does not get a pin or a patch that changed since it was patched, and
  the line says so. `./build.sh rzv2h-rdk ipl` runs the script with `-a`.
- `-k` builds the trees in `work/` as they are. `ipl-info.md` then says so, because nobody
  can reproduce that build from the patches.
- To keep a change for every build, turn it into a patch:

  ```sh
  cd work/rzv2h-rdk-ver101/u-boot
  git add -A && git commit -m "<subject>"
  git format-patch <baseline>..HEAD -o ../../../../patches/u-boot/   # <baseline> is in the error message
  ```

  Add the new file names to `../patches/u-boot/series`, then run once with `-F`.
- `-F` discards the local changes and patches the trees again.

The output directory holds these files:

| File | Use |
|---|---|
| `bl2_bp_spi-rzv2h-rdk-<ver>.srec` / `.bin` | BL2 for xSPI flash boot |
| `bl2_bp_esd-rzv2h-rdk-<ver>.srec` / `.bin` | BL2 for SD boot. Not built with `RZ_CM33_COLDBOOT` or `RZ_CM33_FIRMWARE_LOAD` |
| `fip-rzv2h-rdk-<ver>.srec` / `.bin` | BL31 and U-Boot |
| `Flash_Writer_SCIF_RZV2H_DEV_INTERNAL_MEMORY.mot` | Flash Writer |
| `ipl-info.md` | the board, the options and the flash offsets of this build |

Optional environment variables:
- `WORK_DIR` and `OUT_DIR` set the source and output directories.
- `JOBS` sets the number of parallel make jobs.
- `TFA_URL` and `UBOOT_URL` point to a local git mirror instead of GitHub. `TFA_REV` and
  `UBOOT_REV` build another commit. The defaults are in `../board.conf`.
- `GIT_SHALLOW=0` clones TF-A and U-Boot with their full history. The default, `1`, fetches
  only the pinned commits.

## Flash

### xSPI flash

Follow the [RDK Quick Setup Guide, Option 2: xSPI Boot Mode](https://renesas-rdk.github.io/rzv2h_rdk_documentation/latest/chapter-1/quick_setup_guide.html#option-2-xspi-boot-mode)
to boot the board in SCIF download mode and start
`Flash_Writer_SCIF_RZV2H_DEV_INTERNAL_MEMORY.mot`. Then write each file with `XLS2`. The
table gives the Program Top Address and the Qspi Save Address in hex, and both depend on
the mode:

| Mode | `bl2_bp_spi-rzv2h-rdk-<ver>.srec` | `fip-rzv2h-rdk-<ver>.srec` | CM33 firmware (S-record) |
|---|---|---|---|
| Remoteproc (default), CM33/CR8 from U-Boot | `8101E00` / `0` | `0` / `60000` | none |
| CA55 cold boot with 1.8GHz (`RZ_CM33_FIRMWARE_LOAD`) | `8101E00` / `0` | `0` / `60000` | `0` / `202000` |
| CM33 cold boot (`RZ_CM33_COLDBOOT`) | `8101E00` / `100000` | `0` / `280000` | built and written with the CM33 FSP project (Multi-OS guide, chapter 6.3) |

`ipl-info.md` lists the addresses for each build.

### SD card (eSD boot)

SD boot works only in the remoteproc mode and the CM33/CR8 from U-Boot mode. BL2 and the
FIP go into the raw area before the first partition:
- `bl2_bp_esd` from sector 0
- the FIP at sector 768, which is offset 0x60000

`bl2_bp_esd` holds redundant copies of the boot parameter in sectors 0 to 6. Skip sector 0
to keep the partition table:

```sh
dd if=bl2_bp_esd-rzv2h-rdk-<ver>.bin of=/dev/sdX bs=512 skip=1 seek=1 conv=notrunc
dd if=fip-rzv2h-rdk-<ver>.bin        of=/dev/sdX bs=512 seek=768 conv=notrunc
```

The first partition must start after the IPL area, at 1MiB or later.

## Notes

- Use the IPL that matches the board. A ver101 IPL on a ver1 board, or a ver1 IPL on a
  ver101 board, programs the wrong DDR configuration.
- U-Boot imports `boot/uEnv.txt` from mmc0 (microSD) partition 2 and applies the DT overlays
  enabled there. It then boots `boot/Image` with `boot/dtb/renesas/<board>.dtb` and `root=${rootdev}`.
  See `../boot/uEnv.txt`.
- The kernel remoteproc nodes (`cm33`, `cr8_0`, `cr8_1`) and their OpenAMP carveouts
  (`vdev0*` at 0x43000000 to 0x434fffff) are in the overlay `rzv2h-rdk-remoteproc.dtbo`, not
  in the base RDK device trees. Set `enable_overlay_remoteproc=1` in `boot/uEnv.txt` for the
  remoteproc mode. It may stay set when U-Boot starts the cores, because the IPL is the
  same and the driver attaches to cores that already run. A remoteproc `stop` or `start`
  then still resets such a core and loads it again. Leave it unset in the modes with
  `RZ_CM33_COLDBOOT` or `RZ_CM33_FIRMWARE_LOAD`. There the IPL or CM33 starts the remote
  cores, and without `RZ_SRAM_REGION_ACCESS` the driver's accesses to the MCPU SRAM abort.
- U-Boot has no RZ/V2H driver for PCIe, NVMe or USB3 (xHCI). To use an SSD for the rootfs,
  keep the kernel on microSD and set `rootdev` in `uEnv.txt`.