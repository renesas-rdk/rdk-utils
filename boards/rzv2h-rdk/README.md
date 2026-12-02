# rzv2h-rdk: RZ/V2H Robotic Development Kit (RDK), ver1 and ver101

This board builds the kernel, the out-of-tree modules and the IPL for the
RZ/V2H Robotic Development Kit, RDK for short. Both RDK versions use one kernel, built from `renesas_defconfig`.
Its release is `6.18.20-rzv2h-rdk`, or `6.18.20-rzv2h-rdk-rt` with
`--variant preempt-rt`. The two versions differ in the device tree that U-Boot
loads and in the IPL.

| Board | RAM | Device tree | IPL |
|---|---|---|---|
| ver1 | 16GB | `rzv2h-rdk-ver1.dtb` | `IPL_BOARDS=ver1` |
| ver101 | 8GB | `rzv2h-rdk-ver101.dtb` | `IPL_BOARDS=ver101` (default) |

```bash
./build.sh help rzv2h-rdk
./build.sh rzv2h-rdk                          # kernel, modules, IPL, deploy
./build.sh rzv2h-rdk --variant preempt-rt
./build.sh rzv2h-rdk modules all vspm         # one module
IPL_BOARDS="ver1 ver101" ./build.sh rzv2h-rdk ipl
```

## Vendor tarballs

`mali_kbase` and `uvcs_drv` build from proprietary Renesas tarballs that are
not in git. Put them in `vendor/` first, as [vendor/README.md](vendor/README.md)
describes, or point `MALI_DDK_TAR` and `UVCS_TAR` at them. Without the
tarballs those two modules fail and `all` stops after `modules`.
`./build.sh rzv2h-rdk deploy` then deploys the rest.

## IPL

`ipl` builds BL2 and the FIP, which holds TF-A BL31 and U-Boot, for each
board in `IPL_BOARDS`. `ipl/machine-features.conf` sets the Multi-OS mode, and
the default mode is remoteproc. `IPL_FEATURES="<options>"` or
`IPL_FEATURES_FILE=<file>` picks another mode.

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

## Deploy tree

`workspace/rzv2h-rdk/deploy/` has the layout of the board's rootfs:

```
boot/Image
boot/dtb/renesas/rzv2h-rdk-{ver1,ver101}.dtb
boot/dtb/renesas/overlays/rzv2h-rdk-*.dtbo
boot/uEnv.txt                                   from boot/uEnv.txt of this directory
boot/{bl2_bp_esd,fip}-rzv2h-rdk-<ver>.bin       IPL, for flashing only
usr/lib/modules/<release>/                      in-tree modules, out-of-tree ones in extra/
deploy-info.txt
```

U-Boot imports `/boot/uEnv.txt` from microSD partition 2. It loads
`/boot/Image` and `/boot/dtb/renesas/rzv2h-rdk-<ver>.dtb`, and applies each
overlay that `uEnv.txt` enables with `enable_overlay_<name>=1`. The remoteproc
nodes for CM33 and CR8 exist only in `rzv2h-rdk-remoteproc.dtbo`. Keep
`enable_overlay_remoteproc=1` with the remoteproc IPL and leave it unset in
the other IPL modes.

## On the board

```bash
./build.sh rzv2h-rdk verify
SSHPASS=<password> ./build.sh rzv2h-rdk install <user>@<board-ip> --reboot
```

`install` copies the kernel, the device trees and the modules. It never
copies the IPL files (`bl2_*`, `fip-*`) or `uEnv.txt`, because
`INSTALL_EXCLUDE` in `board.conf` names them. The IPL only takes effect once
you write it to the boot media, as [ipl/README.md](ipl/README.md) describes,
and the board keeps its own `uEnv.txt`.

The standard build has the same release as the stock kernel, so `install`
replaces `/usr/lib/modules/6.18.20-rzv2h-rdk`. It first saves the old module
tree, `/boot/Image` and the device trees in
`~/rdk-utils-backup/rzv2h-rdk-<time>/` on the board. To go back, run
`sudo sh restore.sh` there and reboot. The preempt-rt build installs next to
the standard one as `6.18.20-rzv2h-rdk-rt`.
