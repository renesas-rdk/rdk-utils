# rzv2h-rdk: RZ/V2H RDK (ver1, ver101)

Kernel, out-of-tree modules and IPL for the RZ/V2H RDK. Both boards build from
one kernel (`renesas_defconfig`, release `6.18.20-rzv2h-rdk`, `-rzv2h-rdk-rt`
with `--variant preempt-rt`); they differ in the device tree U-Boot loads and in
the IPL.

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

`mali_kbase` and `uvcs_drv` are built from proprietary Renesas tarballs that
are not in git. Put them in `vendor/` first, see [vendor/README.md](vendor/README.md)
(or point `MALI_DDK_TAR` / `UVCS_TAR` at them). Without them those two modules
fail, `all` stops after `modules`, and `./build.sh rzv2h-rdk deploy` deploys
the rest.

## IPL

`ipl` builds BL2 and the FIP (TF-A BL31 + U-Boot) for each board in
`IPL_BOARDS`, in the Multi-OS mode set by `ipl/machine-features.conf`
(default: remoteproc). `IPL_FEATURES="<options>"` or `IPL_FEATURES_FILE=<file>`
pick another mode. Sub-commands: `all` (check out and patch; stops on local
changes in the sources), `keep` (rebuild the sources as they are), `force`
(discard local changes), `clean`. Sources go to `workspace/rzv2h-rdk/ipl-work`,
output to `workspace/rzv2h-rdk/ipl-out` (`IPL_WORK_DIR`, `IPL_OUT_DIR`).
Options, modes and how to flash: [ipl/README.md](ipl/README.md).

## Deploy tree

`workspace/rzv2h-rdk/deploy/` holds the board rootfs layout:

```
boot/Image
boot/dtb/renesas/rzv2h-rdk-{ver1,ver101}.dtb
boot/dtb/renesas/overlays/rzv2h-rdk-*.dtbo
boot/uEnv.txt                                   from boot/uEnv.txt of this directory
boot/{bl2_bp_esd,fip}-rzv2h-rdk-<ver>.bin       IPL, for flashing only
usr/lib/modules/<release>/                      in-tree + extra/ (out-of-tree)
deploy-info.txt
```

U-Boot imports `/boot/uEnv.txt` from microSD partition 2, loads `/boot/Image`
and `/boot/dtb/renesas/rzv2h-rdk-<ver>.dtb`, and applies the overlays enabled
there (`enable_overlay_<name>=1`). The remoteproc nodes (CM33, CR8) exist only
in `rzv2h-rdk-remoteproc.dtbo`: keep `enable_overlay_remoteproc=1` with the
remoteproc IPL, leave it unset in the other IPL modes.

## On the board

```bash
./build.sh rzv2h-rdk verify
SSHPASS=<password> ./build.sh rzv2h-rdk install <user>@<board-ip> --reboot
```

`install` copies the kernel, device trees and modules. It never copies the IPL
(`bl2_*`, `fip-*`) or `uEnv.txt` (`INSTALL_EXCLUDE` in `board.conf`): the IPL
only takes effect once written to the boot media as described in
[ipl/README.md](ipl/README.md), and the board keeps its own `uEnv.txt`.

The standard build has the same release as the stock kernel, so `install`
replaces `/usr/lib/modules/6.18.20-rzv2h-rdk`; the old tree, `/boot/Image` and
the device trees are saved in `~/rdk-utils-backup/rzv2h-rdk-<time>/` on the
board (`sudo sh restore.sh`, then reboot, to go back). The preempt-rt build
installs next to it as `6.18.20-rzv2h-rdk-rt`.
