# rzv2h-rdk: RZ/V2H Robotic Development Kit (RDK), ver1 and ver101

This directory holds the build description of the board. The user
documentation is in [docs/boards/rzv2h-rdk.md](../../docs/boards/rzv2h-rdk.md).

| Here | What it is |
|---|---|
| `board.conf`, `board.sh`, `verify.sh` | Sources, targets, options and checks of the board |
| [modules/](modules), [patches/](patches) | Out-of-tree modules and every patch |
| [targets/](targets) | The `ipl` target |
| [ipl/](ipl/README.md) | The IPL build script, its options and how to flash |
| [boot/uEnv.txt](boot/uEnv.txt) | Template for `/boot/uEnv.txt` on the board |
| [vendor/](vendor/README.md) | Where the two proprietary tarballs go |
