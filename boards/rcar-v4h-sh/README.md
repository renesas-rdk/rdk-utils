# rcar-v4h-sh: R-Car V4H Sparrow Hawk

Kernel, out-of-tree modules, fitImage and IPL for the R-Car V4H Sparrow Hawk
(`sparrow_hawk_defconfig` + `sparrow_hawk.config`, release
`6.18.54-rcarv4h-sh`, `-rcarv4h-sh-rt` with `--variant preempt-rt`).

```bash
./build.sh help rcar-v4h-sh
./build.sh rcar-v4h-sh                        # kernel, modules, boot chain, deploy
./build.sh rcar-v4h-sh --variant preempt-rt
./build.sh rcar-v4h-sh modules all cmem       # one module
./build.sh rcar-v4h-sh fitimage               # after a kernel or boot.cmd change
```

## Boot chain

| Target | Builds | Needed to boot a new kernel |
|---|---|---|
| `bl31` | TF-A BL31, loaded by every FIT configuration | yes |
| `initramfs` | static busybox + PCIe driver and firmware, for a rootfs not on eMMC/SD | yes |
| `fitimage` | `fitImage`: kernel, base DTB, overlays, BL31, initramfs, boot script | yes |
| `uboot` | U-Boot `flash.bin` (needs `libgnutls28-dev` on the host) | no |
| `ipl` | package that writes `flash.bin` to the QSPI flash ([ipl/burning](ipl/burning)) | no |

U-Boot loads `/boot/fitImage` and runs the script inside it
([boot/boot.cmd](boot/boot.cmd)), which probes the cameras and display and
picks the FIT configuration, e.g. `default#fan-argon40#uio`.

Before that U-Boot imports `/boot/uEnv.txt`, the place for per-board settings:
the fan overlay (`fan=pwm` or `fan=argon40`; none by default), `disable_uio=1`,
extra FIT configurations (`conf_append`) and the kernel command line
(`bootargs`). [boot/uEnv.txt](boot/uEnv.txt) is a template with every setting
commented out.

`uboot` and `ipl` only build files. Nothing in this repository writes the
board's flash.

## Out-of-tree modules

`cmem` (cmemdrv), `qos` and `gles` (PowerVR `pvrsrvkm` plus its GPU firmware),
pinned in [modules/](modules) with patches in [patches/](patches).

## Deploy tree

`workspace/rcar-v4h-sh/deploy/` holds the board rootfs layout:

```
boot/fitImage
boot/r8a779g3-sparrow-hawk.dtb
boot/r8a779g3-sparrow-hawk-*.dtbo
boot/uEnv.txt                                   template, from boot/uEnv.txt of this directory
usr/lib/modules/<release>/                      in-tree + out-of-tree
usr/lib/firmware/                               PCIe PHY and GPU firmware
usr/lib/modules-load.d/  usr/lib/modprobe.d/    cmemdrv, pvrsrvkm, uio_pdrv_genirq
usr/include/                                    cmemdrv and qos headers
deploy-info.txt
```

## On the board

```bash
./build.sh rcar-v4h-sh verify
SSHPASS=<password> ./build.sh rcar-v4h-sh install <user>@<board-ip> --reboot
```

`verify` checks that the fitImage carries the kernel just built, every overlay
applies, and the modules and firmware match. `install` replaces
`/boot/fitImage` but never `/boot/uEnv.txt` (`INSTALL_EXCLUDE` in
`board.conf`): the board keeps its own settings; copy the template there by
hand once. Everything it replaces is saved in
`~/rdk-utils-backup/rcar-v4h-sh-<time>/` on the board (`sudo sh restore.sh`,
then reboot, to go back).
