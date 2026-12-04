# Build your own out-of-tree kernel module

This page shows two ways to build a kernel module of your own for a board.

| Way | Use it when | The module reaches the board with |
|---|---|---|
| [By hand](#by-hand) | You try a module out | `scp` and `insmod` |
| [As a module of the board](#as-a-module-of-the-board) | The module belongs to every build | `install`, like the other modules |

Both ways build against the kernel in `workspace/<board>/linux/`. Build that
kernel first:

```bash
./build.sh <board> kernel
```

The examples use this module. Put the two files in a directory of their own,
outside this repository.

`hello.c`:

```c
// SPDX-License-Identifier: GPL-2.0
#include <linux/module.h>

static int __init hello_init(void)
{
	pr_info("hello: loaded\n");
	return 0;
}

static void __exit hello_exit(void)
{
	pr_info("hello: removed\n");
}

module_init(hello_init);
module_exit(hello_exit);
MODULE_LICENSE("GPL");
MODULE_DESCRIPTION("Example out-of-tree module");
```

`Makefile`, with a tab in front of each command:

```make
obj-m := hello.o

KERNELSRC ?= /lib/modules/$(shell uname -r)/build

all:
	$(MAKE) -C $(KERNELSRC) M=$(CURDIR) modules

clean:
	$(MAKE) -C $(KERNELSRC) M=$(CURDIR) clean
```

## By hand

**Goal:** `hello.ko` runs on the board, without a change to this repository.

1. Build the module in its directory. `<repository>` is the path of this
   repository:

   ```bash
   make KERNELSRC=<repository>/workspace/<board>/linux ARCH=arm64 CROSS_COMPILE=aarch64-linux-gnu-
   ```

2. Check that the module is built for the kernel of the board:

   ```bash
   modinfo -F vermagic hello.ko      # on this PC
   uname -r                          # on the board
   ```

   The first word of the vermagic must be the release that `uname -r`
   prints. The kernel tree holds one variant at a time. For a board that
   runs the PREEMPT_RT kernel, build that kernel first, with
   `./build.sh <board> kernel --variant preempt-rt`.

3. Copy the module to the board and load it:

   ```bash
   scp hello.ko <user>@<board-ip>:/tmp/
   ssh <user>@<board-ip>
   sudo insmod /tmp/hello.ko
   sudo dmesg | tail -n 2
   ```

   ```
   hello: loaded
   ```

**Undo:** `sudo rmmod hello` on the board.

To keep the module on the board, copy it to
`/usr/lib/modules/$(uname -r)/extra/` and run `sudo depmod`. The next
`./build.sh <board> install` removes it again, because `install` replaces the
whole module tree of that release. The backup of that install holds it.

## As a module of the board

**Goal:** `./build.sh <board>` builds the module, and `install` puts it on
the board with the others.

The tool takes the source from a git repository or from a tarball. For your
own work, a git repository on this PC is enough.

1. Commit the source and print the commit:

   ```bash
   cd <module directory>
   git init && git add hello.c Makefile && git commit -m "hello module"
   git rev-parse HEAD
   ```

2. Describe the module in `boards/<board>/modules/hello.sh`:

   ```bash
   # shellcheck shell=bash
   # hello: example module.
   MOD_SRC=git
   MOD_URL=<module directory, as an absolute path, or the URL of the repository>
   MOD_REV=<the commit from step 1>
   ```

3. Add the name to `MODULES` in `boards/<board>/board.conf`. The list sets
   the build order:

   ```bash
   MODULES=(cmem qos gles hello)
   ```

4. Build the module, then collect and check the build:

   ```bash
   ./build.sh <board> modules all hello
   ./build.sh <board> deploy
   ./build.sh <board> verify
   ```

**What you see:** `modules` ends with

```
  extra/hello.ko
  ...
  hello        OK
```

**Check:** `workspace/<board>/deploy/usr/lib/modules/<release>/extra/hello.ko`
is there. After `./build.sh <board> install <user>@<board-ip> --reboot`,
`sudo modprobe hello` loads it on the board.

From now on `./build.sh <board>` builds the module with the others.

### How the tool builds a module

The tool clones the source to `workspace/<board>/ext-modules/<name>/`, applies
the patches, and runs `make` in the build directory. It passes the kernel
tree in three variables, because vendor makefiles differ in the name they
read: `KERNELSRC`, `KERNELDIR` and `KERNEL_SRC`. `ARCH` and `CROSS_COMPILE`
are set too. The tool then copies every `.ko` of the build directory to the
staged module tree and runs `depmod`.

A module file can set these keys. Only the first three are needed.

| Key | Default | Meaning |
|---|---|---|
| `MOD_SRC` | none | `git` or `tar` |
| `MOD_URL` | none | The repository, or the URL of the tarball. `file://<path>` names a tarball on this PC |
| `MOD_REV` | none | The commit, for `git` |
| `MOD_SHA256` | none | The checksum of the tarball, for `tar` |
| `MOD_BUILD_DIR` | `.` | The directory with the makefile, below the source |
| `MOD_MAKE_ARGS` | empty | More arguments for `make`, as an array |
| `MOD_KO` | every `.ko` in the build directory | The module files, as a pattern below the source |
| `MOD_INSTALL_DIR` | `extra` | The directory below `/usr/lib/modules/<release>/` |
| `MOD_DEPENDS` | empty | Modules of the board that this one links against, as an array. They come first in `MODULES` and set `MOD_EXPORT_SYMVERS=1` |
| `MOD_EXPORT_SYMVERS` | `0` | `1` keeps the symbol list of this module for the modules that link against it |

Three more things a board can add:

- **Patches.** Put them in `boards/<board>/patches/<name>/` with a file
  `series` that lists them in order. The tool applies them after it checks
  the source out.
- **More files to install.** A function `mod_install_extra` in the module
  file gets the staging directory as its first argument.
  `boards/rcar-v4h-sh/modules/cmem.sh` installs a header that way.
- **Load at boot.** Add `boards/<board>/rootfs/usr/lib/modules-load.d/<name>.conf`
  with the module name in it. `deploy` copies the file, and `install` checks
  after the reboot that the module is loaded.

### Change the module later

- Edit the source in `workspace/<board>/ext-modules/<name>/` and run
  `./build.sh <board> modules all <name>`. The build uses your changes and
  prints `Modified source: ...`.
- To make a change permanent, commit it in your repository and set `MOD_REV`
  to the new commit. The next build stops if the source in the workspace has
  your changes and is not based on the new commit. Run
  `./build.sh <board> modules reset-src <name>` then. It discards the changes
  in the workspace.

### Remove the module

1. Remove `boards/<board>/modules/<name>.sh` and the name in `MODULES`.
2. Remove `workspace/<board>/ext-modules/<name>/`.
3. Remove the staged file,
   `workspace/<board>/kernel-modules/usr/lib/modules/<release>/extra/<name>.ko`.
4. Run `./build.sh <board> modules` and `./build.sh <board> deploy`.
