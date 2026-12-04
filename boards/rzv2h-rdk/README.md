# rzv2h-rdk: RZ/V2H Robotic Development Kit (RDK), ver1 and ver101

This board builds the kernel, the out-of-tree modules and the IPL for the
RZ/V2H Robotic Development Kit, RDK for short. The kernel configuration is
`renesas_defconfig`. The release is `6.18.20-rzv2h-rdk`, or
`6.18.20-rzv2h-rdk-rt` with `--variant preempt-rt`.

Both RDK versions use one kernel. They differ in the device tree that U-Boot
loads and in the IPL.

| Board | RAM | Device tree | IPL |
|---|---|---|---|
| ver1 | 16GB | `rzv2h-rdk-ver1.dtb` | `IPL_BOARDS=ver1` |
| ver101 | 8GB | `rzv2h-rdk-ver101.dtb` | `IPL_BOARDS=ver101` (default) |

```bash
./build.sh help rzv2h-rdk
./build.sh rzv2h-rdk                          # kernel, modules, boot chain, deploy
./build.sh rzv2h-rdk --variant preempt-rt
./build.sh rzv2h-rdk modules all vspm         # one module
IPL_BOARDS="ver1 ver101" ./build.sh rzv2h-rdk ipl
IPL_MODE=cm33-coldboot ./build.sh rzv2h-rdk   # another IPL mode, see Boot chain
```

## Vendor tarballs

`mali_kbase` and `uvcs_drv` build from proprietary Renesas tarballs that are
not in git. Put them in `vendor/` first, as [vendor/README.md](vendor/README.md)
describes, or point `MALI_DDK_TAR` and `UVCS_TAR` at them.

Without the tarballs those two modules fail and `all` stops after `modules`.
`./build.sh rzv2h-rdk deploy` still collects the kernel and the other modules,
but `verify` reports the two missing modules and `install` refuses that tree.

## Boot chain

| Target | Builds | Needed to boot a new kernel |
|---|---|---|
| `ipl` | BL2 and the FIP, which holds TF-A BL31 and U-Boot, for each board in `IPL_BOARDS` | no |

`IPL_MODE` sets the Multi-OS mode of the IPL. The menu offers it under
Settings.

| `IPL_MODE` | What it means | Remoteproc overlay on the board |
|---|---|---|
| `remoteproc` (default) | Linux starts the CM33 and CR8 cores with remoteproc, or U-Boot starts them | on |
| `ca55-1.8ghz` | BL2 loads the CM33 firmware, and the CA55 runs at 1.8GHz. xSPI boot only | off |
| `cm33-coldboot` | the CM33 boots first and starts the CA55. xSPI boot only | off |
| `custom` | the options in `ipl/machine-features.conf`, in `IPL_FEATURES_FILE=<file>` or in `IPL_FEATURES="<options>"` | as the options say |

The mode `remoteproc` also covers the mode of the Multi-OS package where
U-Boot starts the cores, because both build the same IPL. Linux then attaches
to the cores that U-Boot started. In the modes with the overlay off, remove
`enable_overlay_remoteproc=1` from `/boot/uEnv.txt` on the board. The build ends with a line `Important: ...`
that says so, and the menu shows it in its result box.

Build the kernel and the IPL with the same `IPL_MODE`. In the mode
`ca55-1.8ghz` the `kernel` target applies
`patches/kernel/0001-arm64-dts-renesas-r9a09g057-CA55-OPPs-for-1.8GHz-PLL.patch`
to the kernel tree, and in every other mode it takes the patch out again.
`verify` fails when the device trees and a built IPL do not agree on the CA55
clock.

| Sub-command | What it does |
|---|---|
| `all` | checks out and patches the sources, then builds. It builds a source tree with local changes as it is and says so |
| `keep` | rebuilds the sources as they are |
| `force` | discards local changes, then does what `all` does |
| `clean` | removes the output and keeps the sources |

The sources go to `workspace/rzv2h-rdk/ipl-work` (`IPL_WORK_DIR`) and the
output to `workspace/rzv2h-rdk/ipl-out` (`IPL_OUT_DIR`).
[ipl/README.md](ipl/README.md) describes the options, the modes and how to
flash.

`ipl` only builds files. Nothing in this repository writes the board's boot
media.

U-Boot imports `/boot/uEnv.txt` from microSD partition 2. It loads
`/boot/Image` and `/boot/dtb/renesas/rzv2h-rdk-<ver>.dtb`, and applies each
overlay that `uEnv.txt` enables with `enable_overlay_<name>=1`. The remoteproc
nodes for CM33 and CR8 exist only in `rzv2h-rdk-remoteproc.dtbo`. Keep
`enable_overlay_remoteproc=1` with the remoteproc IPL and leave it unset in
the modes `ca55-1.8ghz` and `cm33-coldboot`. [boot/uEnv.txt](boot/uEnv.txt) is a template for the
remoteproc mode.

## Out-of-tree modules

The board builds `mmngr`, `mmngrbuf`, `vspm`, `vspm_if`, `mali_kbase` (the
Mali-G31 GPU driver) and `uvcs_drv` (the video codec driver).
[modules/](modules) pins their sources and [patches/](patches) holds their
patches.

## Changing the sources

The build uses what you change in `workspace/rzv2h-rdk/` and says so. The
[main page](../../README.md#changing-the-sources) has the rules. For this
board:

- A changed TF-A or U-Boot tree of the IPL is built as it is. It then does not
  get a pin or a patch that changed in this repository, and the build says
  that too. `ipl force` goes back to the pinned, patched sources.
- `mali_kbase` and `uvcs_drv` come from tarballs. The build uses your changes
  to them but cannot tell that there are any.

## Deploy tree

`workspace/rzv2h-rdk/deploy/` has the layout of the board's rootfs:

```
boot/Image
boot/dtb/renesas/rzv2h-rdk-{ver1,ver101}.dtb
boot/dtb/renesas/overlays/rzv2h-rdk-*.dtbo
usr/lib/modules/<release>/                      in-tree modules, out-of-tree ones in extra/
deploy-info.txt
```

The IPL and `uEnv.txt` are not in the deploy tree. `ipl` leaves the IPL in
`workspace/rzv2h-rdk/ipl-out/rzv2h-rdk-<ver>/`, and the template for
`uEnv.txt` is [boot/uEnv.txt](boot/uEnv.txt).

## On the board

```bash
./build.sh rzv2h-rdk verify
SSHPASS=<password> ./build.sh rzv2h-rdk install <user>@<board-ip> --reboot
```

`verify` checks that the kernel, the device trees of both versions, the
overlays and the modules are there and belong to one build.

`install` replaces `/boot/Image`, the device trees and
`/usr/lib/modules/<release>`. It does not touch `/boot/uEnv.txt` or the IPL.
The board keeps its own `uEnv.txt`. Copy the template
[boot/uEnv.txt](boot/uEnv.txt) to the board by hand once. You write the IPL
to the boot media, as [ipl/README.md](ipl/README.md) describes.

The standard build has the same release as the stock kernel, so `install`
replaces the stock module tree. The preempt-rt build has its own module tree,
`6.18.20-rzv2h-rdk-rt`, next to the standard one. `/boot/Image` is one file,
so the board boots the kernel that was installed last.

`install` reads and writes the rootfs of the running system. U-Boot loads
`/boot/Image` from microSD partition 2. If the rootfs is somewhere else, for
example on an SSD, the new kernel does not boot, and the check after
`--reboot` reports that the board runs another build.

`install` saves everything it replaces in `workspace/rzv2h-rdk/backup/<time>/`
on the PC. To go back, run `./build.sh rzv2h-rdk install <user>@<board-ip>
--restore --reboot`. The backups stay until you remove them.
