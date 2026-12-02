# rcar-v4h-sh: R-Car V4H Sparrow Hawk

This board builds the kernel, the out-of-tree modules, the fitImage and the
IPL for the R-Car V4H Sparrow Hawk. The kernel configuration is
`sparrow_hawk_defconfig` plus `sparrow_hawk.config`. The release is
`6.18.54-rcarv4h-sh`, or `6.18.54-rcarv4h-sh-rt` with `--variant preempt-rt`.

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
| `initramfs` | static busybox with the PCIe driver and firmware, for a rootfs that is not on eMMC or SD | yes |
| `fitimage` | `fitImage`: kernel, base DTB, overlays, BL31, initramfs, boot script | yes |
| `uboot` | U-Boot `flash.bin` (needs `libgnutls28-dev` on the host) | no |
| `ipl` | package that writes `flash.bin` to the QSPI flash ([ipl/burning](ipl/burning)) | no |

U-Boot loads `/boot/fitImage` and runs the script inside it,
[boot/boot.cmd](boot/boot.cmd). The script probes the cameras and the display
and picks the FIT configuration, for example `default#fan-argon40#uio`.

Before that, U-Boot imports `/boot/uEnv.txt`. Set these variables there:

| Variable | Effect |
|---|---|
| `fan=pwm` or `fan=argon40` | applies that fan overlay. Without it the board gets no fan overlay |
| `disable_uio=1` | leaves out the UIO overlay |
| `conf_append=#<name>` | adds FIT configurations after the detected ones |
| `bootargs=...` | replaces the kernel command line |

[boot/uEnv.txt](boot/uEnv.txt) is a template with its settings commented out.

`uboot` checks out the pinned U-Boot and applies the patches. If you change the
U-Boot tree in the workspace afterwards, `uboot` builds it as it is and says
so. `uboot fetch` goes back to the pinned, patched tree.

`uboot` and `ipl` only build files. Nothing in this repository writes the
board's flash.

## Out-of-tree modules

The board builds `cmem` (cmemdrv), `qos` and `gles`. `gles` is the PowerVR
`pvrsrvkm` module with its GPU firmware. [modules/](modules) pins their
sources and [patches/](patches) holds their patches.

## Deploy tree

`workspace/rcar-v4h-sh/deploy/` has the layout of the board's rootfs:

```
boot/fitImage
boot/r8a779g3-sparrow-hawk.dtb
boot/r8a779g3-sparrow-hawk-*.dtbo
boot/uEnv.txt                                   template, from boot/uEnv.txt of this directory
usr/lib/modules/<release>/                      in-tree and out-of-tree modules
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

`verify` checks that the fitImage carries the kernel just built, that every
overlay applies, and that the modules and the firmware match.

`install` replaces `/boot/fitImage`. It never replaces `/boot/uEnv.txt`,
because `INSTALL_EXCLUDE` in `board.conf` names it, so the board keeps its own
settings. Copy the template to the board by hand once.

`install` saves everything it replaces in
`~/rdk-utils-backup/rcar-v4h-sh-<time>/` on the board. To go back, run
`sudo sh restore.sh` there and reboot.
