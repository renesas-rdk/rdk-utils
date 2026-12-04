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
| `uboot` | U-Boot `flash.bin` | no |
| `ipl` | package that writes `flash.bin` to the QSPI flash ([ipl/burning](ipl/burning)) | no |

`all` builds the first three, runs `deploy`, and only then builds `uboot` and
`ipl`. A failure in those two leaves the deploy tree ready to install.

`uboot` checks out the pinned U-Boot and applies the patches. It builds again
only when the source, the patches or the configuration changed.
`uboot clean` forces a build and keeps the source.

`uboot` and `ipl` only build files. Nothing in this repository writes the
board's flash.

U-Boot loads `/boot/fitImage` and runs the script inside it,
[boot/boot.cmd](boot/boot.cmd). The script probes the cameras and the display
and picks the FIT configuration, for example `default#fan-argon40#uio`. If
that configuration does not boot, the script boots without overlays.

Before that, U-Boot imports `/boot/uEnv.txt`. Set these variables there:

| Variable | Effect |
|---|---|
| `fan=pwm` or `fan=argon40` | applies that fan overlay. Without it the board gets no fan overlay |
| `disable_uio=1` | leaves out the UIO overlay |
| `conf_append=#<name>` | adds FIT configurations after the detected ones |
| `bootargs=...` | replaces the kernel command line |

[boot/uEnv.txt](boot/uEnv.txt) is a template with its settings commented out.

The U-Boot of this repository boots from eMMC or SD (`bootcmd` is
`run autoconf_mmc`). Its environment also has `autoconf_nvme` and
`autoconf_usb`, which load `/boot/fitImage` from the first partition of an
NVMe or USB disk. The fitImage then boots through the initramfs, which loads
the PCIe driver and mounts the rootfs. `root=` in `bootargs` can be
`/dev/<device>`, `UUID=<uuid>` or `LABEL=<label>`.

## Out-of-tree modules

The board builds `cmem` (cmemdrv), `qos` and `gles`. `gles` is the PowerVR
`pvrsrvkm` module with its GPU firmware. [modules/](modules) pins their
sources and [patches/](patches) holds their patches.

## Changing the sources

The build uses what you change in `workspace/rcar-v4h-sh/` and says so. The
[main page](../../README.md#changing-the-sources) has the rules. For this
board:

- A changed U-Boot tree is built as it is. `uboot fetch` goes back to the
  pinned, patched tree. `uboot` works only in a clone it made itself and
  refuses any other directory at `UBOOT_SRC_DIR`.
- `gles` comes from a tarball. The build uses your changes to it but cannot
  tell that there are any.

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

`verify` checks that the fitImage carries the kernel and the device trees
just built, that every overlay applies, and that the modules and the firmware
match. It also checks the IPL package if that is built.

`install` replaces `/boot/fitImage`, the device trees next to it and
`/usr/lib/modules/<release>`. It never copies `/boot/uEnv.txt`, because
`INSTALL_EXCLUDE` in `board.conf` names it, so the board keeps its own
settings. Copy the template to the board by hand once. The IPL package is not
part of the deploy tree.

The preempt-rt build has its own module tree, `6.18.54-rcarv4h-sh-rt`, next
to the standard one. `/boot/fitImage` is one file, so the board boots the
kernel that was installed last.

`install` saves everything it replaces in `workspace/rcar-v4h-sh/backup/<time>/`
on the PC. To go back, run `./build.sh rcar-v4h-sh install <user>@<board-ip>
--restore --reboot`. The backups stay until you remove them.
