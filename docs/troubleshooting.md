# Troubleshooting

Every error of `build.sh` starts with `Error:` and says what to do. The menu
keeps the log of each run in `workspace/<board>/logs/`.

This page covers only the messages that need more than their own text. For a
board that does not boot, and for problems of one board, see the Recovery
and Known issues sections of [your board page](boards/README.md).

| You see | Cause | What to do |
|---|---|---|
| `host tools missing`, or a command is `not found` | A host package is missing | `./build.sh doctor <board>` |
| `another build.sh is already running` | A second build, or a second menu, uses the same workspace | Wait for the other run, or close the other menu |
| `checksum mismatch for <file>` | A download is incomplete or changed | Delete the file in `workspace/<board>/downloads/` and build again |
| `<dir> is configured for variant '<a>', not '<b>'` | The kernel is built for the other variant | Build the kernel with the `--variant` you want first |
| `the customized .config was generated for variant ...` | You changed `.config` for the other variant | Build with that variant, or discard your options with `kernel defconfig --variant <name>` |
| `... is at <commit>, ... not based on the pinned ...` | Your commits are not on top of the pinned commit, or an update of this repository moved the pin | Rebase onto the pinned commit. Or go back with `kernel reset-src` or `modules reset-src <name>` |
| `the kernel patch ... does not apply` | Your change touches the same lines as a patch of the board | Remove your change, or run `kernel reset-src` |
| `Skip: modules: the kernel configuration, its exported symbols or its headers changed ...` | You changed one of these in the kernel after the modules were built | `./build.sh <board> modules`, then `deploy` |
| `verify` prints many `FAIL` lines about the variant or PREEMPT_RT | `--variant` or `KERNEL_VARIANT` names another variant than the deploy tree has | Leave the variant out, or build that variant first |
| `FAIL  ... differs from ...` or `device trees differ from the kernel build` | The kernel was rebuilt after `deploy` | `./build.sh <board>` |
| `nothing to deploy, because no kernel is built for the ... kernel type` | The kernel in the workspace is the other variant | Build with the `--variant` you want, or run `deploy` with the variant that is built |
| `logged in ..., but sudo failed` | Wrong password, or a key login without passwordless sudo | Give the password with `SSHPASS`, or allow passwordless sudo for that user |
| `did not come back within <n>s` | The board is slow, or the new kernel does not boot | Look at the serial console. A slow board needs `--wait <seconds>`. Else see Recovery on your board page |
| `FAIL  the board runs another build of <release>` | The board loads its kernel from another partition or device than the root file system | See the install section of your board page |
| The board misbehaves after `install` | | `./build.sh <board> install <user>@<host> --restore --reboot` |

To start again, `./build.sh <board> clean` removes the build output and keeps
the sources. Deleting `workspace/<board>/` removes the sources too, and the
install backups in `workspace/<board>/backup/`.
