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
picks the FIT configuration, e.g. `default#uio#fan-argon40`. The fan overlay
is chosen from the U-Boot variable `fan` (`pwm` or `argon40`); with `fan`
unset no fan overlay is applied.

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
`/boot/fitImage`; everything it replaces is saved in
`~/rdk-utils-backup/rcar-v4h-sh-<time>/` on the board (`sudo sh restore.sh`,
then reboot, to go back).
