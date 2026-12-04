# Boards

Each board has one page. A board page states only what differs from the
shared documentation in the [README](../../README.md) and the
[command reference](../commands.md).

`./build.sh list` prints the `<board>` names. Use that name in every command.

| Board | `<board>` | Kernel | IPL | Install over ssh | Notes |
|---|---|---|---|---|---|
| RZ/V2H Robotic Development Kit (RDK), ver1 (16GB) or ver101 (8GB) | [`rzv2h-rdk`](rzv2h-rdk.md) | ✓ `6.18.20-rzv2h-rdk`, as `boot/Image` | ✓ built: BL2 and FIP. ✗ written by hand, with the Flash Writer or `dd` | ✓ kernel, device trees, modules | Two modules need vendor tarballs. The IPL has three modes |
| R-Car V4H Sparrow Hawk | [`rcar-v4h-sh`](rcar-v4h-sh.md) | ✓ `6.18.54-rcarv4h-sh`, inside `boot/fitImage` | ✓ built: `flash.bin` and a burning package. ✗ written by hand, with the package | ✓ fitImage, device trees, modules, firmware | The build needs extra host packages |

Both boards build `--variant preempt-rt`. On both, `install` never writes
the IPL or `/boot/uEnv.txt`.
