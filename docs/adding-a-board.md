# Adding a board

A board is one directory, `boards/<board>/`. Nothing in `build.sh` or `lib/`
changes. Start with the seven lines of step 1 and add a file only when the
board needs it. [board-reference.md](board-reference.md) lists every key and
hook.

## 1. The smallest board

Create `boards/my-board/board.conf`:

```bash
DESCRIPTION="My Board"

KERNEL_URL=https://github.com/<org>/<linux>.git
KERNEL_BRANCH=<branch>
KERNEL_REV=<full commit SHA on that branch>
DEFCONFIG=<name>_defconfig                  # in arch/arm64/configs/
KERNEL_LOCALVERSION=-my-board               # release becomes <version>-my-board

DEPLOY_DTBS=("<vendor>/<my-board>*.dtb")    # under arch/arm64/boot/dts/
```

That is a complete board. It builds for arm64 with the cross compiler
`aarch64-linux-gnu-`.

```bash
./build.sh list                 # my-board is listed
./build.sh help my-board        # targets, kernel source, paths
./build.sh my-board             # kernel, then the deploy tree
./build.sh my-board verify
./build.sh my-board install <user>@<board-ip> --reboot
```

The output is `workspace/my-board/deploy/`, with `boot/Image`, `boot/dtb/...`
and `usr/lib/modules/<release>/`. The menu, `./build.sh` without arguments,
shows the board too.

## 2. Add what the board needs

Each block below is independent of the others.

### An out-of-tree kernel module

`boards/my-board/modules/mydrv.sh`:

```bash
MOD_SRC=git
MOD_URL=https://github.com/<org>/<mydrv>.git
MOD_REV=<full commit SHA>
MOD_BUILD_DIR=drv            # where its Makefile is, default "."
```

Its patches go to `boards/my-board/patches/mydrv/`, as `*.patch` files and a
`series` file that names them in order. With several modules, set the build
order in `board.conf` with `MODULES=(first second)`.

### A PREEMPT_RT kernel

Add one line to `board.conf`. All boards share the config fragment.

```bash
VARIANTS=("preempt-rt|-my-board-rt|PREEMPT_RT kernel")
```

`./build.sh my-board --variant preempt-rt` then builds the release
`<version>-my-board-rt`.

### A boot file to build

A boot script, a firmware or U-Boot needs a build step of its own. Such a step
is a target. `boards/my-board/targets/bootscript.sh`:

```bash
BOOTSCRIPT_OUT="${WORKSPACE_DIR}/bootscript"

target_bootscript() {
	case "${1:-all}" in
		all)
			mkdir -p "${BOOTSCRIPT_OUT}" || die "cannot create ${BOOTSCRIPT_OUT}"
			mkimage -T script -d "${BOARD_DIR}/boot/boot.cmd" "${BOOTSCRIPT_OUT}/boot.scr" ||
				die "mkimage failed"
			;;
		clean) rm -rf "${BOOTSCRIPT_OUT}" ;;
		*) die "bootscript: unknown sub-command '$1'" ;;
	esac
}

# Called by 'deploy': copy the result into the deploy tree.
deploy_bootscript() {
	[ -f "${BOOTSCRIPT_OUT}/boot.scr" ] || { echo "Skip: boot.scr: not built" >&2; return 0; }
	install -m 644 "${BOOTSCRIPT_OUT}/boot.scr" "$1/boot/boot.scr"
}
```

Then name the target in `board.conf`. Once you set `TARGETS`, it must list
every target of the board. A built-in target keeps its defaults when you leave
its fields empty.

```bash
TARGETS=(
	"kernel||"
	"modules||"
	"bootscript|all clean|Boot script boot.scr"
	"boot||"
	"deploy||"
)
BOOT_TARGETS=(bootscript)        # what 'boot' (and so 'all') builds, in order
HOST_TOOLS=(mkimage)             # 'doctor' checks it is installed
```

`./build.sh my-board bootscript` builds it alone.

### A ready-made file in the deploy tree

A hook in `boards/my-board/board.sh` copies a file that needs no build step:

```bash
hook_deploy() {
	install -m 644 "${BOARD_DIR}/boot/uEnv.txt" "$1/boot/uEnv.txt"
}
```

### Files `install` must never overwrite on the board

```bash
INSTALL_EXCLUDE=("boot/uEnv.txt")
```

### A choice in the menu

The menu offers this variable under Settings, and a target reads it.

```bash
OPTIONS=("MY_RAM|RAM size of the board|8g|8g,16g")
MY_RAM=8g
```

A fifth field gives the menu one text per choice, as in
`"MY_RAM|RAM size of the board|8g|8g,16g|the small board,the large board"`.

### Checks of your own in `verify`

In `board.sh`:

```bash
hook_verify() {
	[ -f "$1/boot/boot.scr" ] && verify_ok "boot/boot.scr is there" ||
		verify_fail "boot/boot.scr is missing"
}
```

## 3. Before you commit

```bash
./build.sh doctor my-board      # host tools
./build.sh my-board             # a full build from nothing
./build.sh my-board verify
./build.sh my-board clean
```

Add a `boards/my-board/README.md` that says what the board builds and what to
look out for on the hardware. Add a row to the table in the top-level
`README.md`.

A board that grows puts its files here:

```
boards/<board>/
  board.conf            data only (required)
  board.sh              hooks
  verify.sh             hook_verify when it is long; sourced by board.sh
  README.md             board page
  modules/<name>.sh     one file per out-of-tree kernel module
  targets/<name>.sh     one file per board-specific target
  patches/<name>/       series and *.patch, for modules, kernel, u-boot
  boot/                 sources of what the board boots from: uEnv.txt,
                        boot script, initramfs init
  ipl/                  what writes the IPL to the board: flash writer, tools
  vendor/               packages that cannot be in git, with a README
```
