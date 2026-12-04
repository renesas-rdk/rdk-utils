# rcar-v4h-sh: R-Car V4H Sparrow Hawk

This directory holds the build description of the board. The user
documentation is in [docs/boards/rcar-v4h-sh.md](../../docs/boards/rcar-v4h-sh.md).

| Here | What it is |
|---|---|
| `board.conf`, `board.sh`, `verify.sh` | Sources, targets and checks of the board |
| [modules/](modules), [patches/](patches) | Out-of-tree modules and every patch |
| [targets/](targets) | The targets `bl31`, `initramfs`, `fitimage`, `uboot` and `ipl` |
| [ipl/burning/](ipl/burning) | The tools of the IPL burning package |
| [rootfs/](rootfs) | Files that `install` copies to the board as they are: which modules load at boot, and their parameters |
| [boot/](boot) | The boot script, the initramfs init and the template for `/boot/uEnv.txt` |
