#!/usr/bin/env bash
set -euo pipefail

INTERACTIVE=0
for arg in "$@"; do
  case "$arg" in
    --interactive)
      INTERACTIVE=1
      ;;
    -h|--help)
      echo "Usage: $0 [--interactive]"
      exit 0
      ;;
    *)
      echo "Unknown option: $arg" >&2
      exit 1
      ;;
  esac
done

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
RV32X_DIR="$(cd "$SCRIPT_DIR/../.." && pwd)"
SIM_DIR="$RV32X_DIR/simulation"
BUILD_ROOT="/tmp/linux_build"

if [[ ! -x /tmp/bin/riscv32-linux-musl-gcc || ! -x /tmp/bin/dtc ]]; then
  "$SCRIPT_DIR/install_host_tools.sh"
fi

mkdir -p "$BUILD_ROOT"

# 1. Build static BusyBox (musl v1.2.5) and stage initramfs
if [[ ! -d "$BUILD_ROOT/busybox/.git" ]]; then
  rm -rf "$BUILD_ROOT/busybox"
  git clone --depth=1 https://github.com/twinkletia/busybox.git "$BUILD_ROOT/busybox"
fi
if [[ ! -f "$BUILD_ROOT/busybox/_install/bin/busybox" ]]; then
  (
    cd "$BUILD_ROOT/busybox"
    PATH="/tmp/bin:$PATH" make ARCH=riscv CROSS_COMPILE=riscv32-linux-musl- defconfig
    sed -i -e 's/^# CONFIG_STATIC is not set$/CONFIG_STATIC=y/' \
           -e 's/^CONFIG_HWCLOCK=y$/# CONFIG_HWCLOCK is not set/' .config
    yes "" | PATH="/tmp/bin:$PATH" make ARCH=riscv CROSS_COMPILE=riscv32-linux-musl- oldconfig >/dev/null
    PATH="/tmp/bin:$PATH" make ARCH=riscv CROSS_COMPILE=riscv32-linux-musl- CONFIG_EXTRA_CFLAGS="-Wno-error" install -j"$(nproc)"
  )
fi

rm -rf "$BUILD_ROOT/fsbuild"
mkdir -p "$BUILD_ROOT/fsbuild"
cp -a "$BUILD_ROOT/busybox/_install/." "$BUILD_ROOT/fsbuild/"
mkdir -p "$BUILD_ROOT/fsbuild"/{proc,sys,dev,tmp,root,etc/init.d}
ln -sf bin/busybox "$BUILD_ROOT/fsbuild/init"
cat > "$BUILD_ROOT/fsbuild/etc/init.d/rcS" <<'EOF'
#!/bin/sh
mount -t proc none /proc
mount -t sysfs none /sys
echo "=== RV32X NSXC LINUX BOOTED ==="
EOF
chmod +x "$BUILD_ROOT/fsbuild/etc/init.d/rcS"
cat > "$BUILD_ROOT/fsbuild/etc/inittab" <<'EOF'
::sysinit:/etc/init.d/rcS
::askfirst:-/bin/sh
EOF
cat > "$BUILD_ROOT/initramfs_devs.txt" <<'EOF'
dir /dev 0755 0 0
nod /dev/console 0600 0 0 c 5 1
nod /dev/hvc 0600 0 0 c 229 0
nod /dev/hvc0 0600 0 0 c 229 0
nod /dev/loop0 0660 0 0 b 7 0
nod /dev/null 0666 0 0 c 1 3
slink /dev/tty2 null 0777 0 0
slink /dev/tty3 null 0777 0 0
slink /dev/tty4 null 0777 0 0
EOF

# 2. Build RV32 Linux Image (uncompressed initramfs, legacy desktop drivers trimmed)
if [[ ! -d "$BUILD_ROOT/linux/.git" ]]; then
  rm -rf "$BUILD_ROOT/linux"
  git clone --depth=1 --branch rv32xSoC https://github.com/twinkletia/linux.git "$BUILD_ROOT/linux"
fi
(
  cd "$BUILD_ROOT/linux"
  if [[ ! -f .config ]]; then
    PATH="/tmp/bin:$PATH" make ARCH=riscv CROSS_COMPILE=riscv32-unknown-elf- rv32xSoC_ramfs_defconfig
  fi
  ./scripts/config --file .config \
    --set-str INITRAMFS_SOURCE "$BUILD_ROOT/fsbuild $BUILD_ROOT/initramfs_devs.txt" \
    --set-val INITRAMFS_ROOT_UID 0 \
    --set-val INITRAMFS_ROOT_GID 0 \
    -e COMPAT_32BIT_TIME \
    -d INITRAMFS_COMPRESSION_GZIP \
    -e INITRAMFS_COMPRESSION_NONE \
    -d LEGACY_PTYS \
    -d BLK_DEV_RAM \
    -d VT \
    -d INPUT \
    -d SERIO \
    -d HID \
    -d SLUB_DEBUG \
    -d HZ_250 \
    -e HZ_100
  PATH="/tmp/bin:$PATH" make ARCH=riscv CROSS_COMPILE=riscv32-unknown-elf- olddefconfig
  PATH="/tmp/bin:$PATH" make ARCH=riscv CROSS_COMPILE=riscv32-unknown-elf- Image -j"$(nproc)"
)

# 3. Compile DTB & OpenSBI fw_payload.elf (staged copy keeps submodule clean)
/tmp/bin/dtc -I dts -O dtb -o "$BUILD_ROOT/rv32xsoc.dtb" "$RV32X_DIR/software/bootrom/rv32xsoc.dts"
rm -rf "$BUILD_ROOT/opensbi"
cp -a "$RV32X_DIR/software/opensbi" "$BUILD_ROOT/opensbi"
if [[ -f "$SCRIPT_DIR/patches/opensbi-rv32xsoc.patch" ]] && \
   patch --dry-run -N -s -p1 -d "$BUILD_ROOT/opensbi" < "$SCRIPT_DIR/patches/opensbi-rv32xsoc.patch" >/dev/null 2>&1; then
  patch -N -s -p1 -d "$BUILD_ROOT/opensbi" < "$SCRIPT_DIR/patches/opensbi-rv32xsoc.patch"
fi
(
  cd "$BUILD_ROOT/opensbi"
  rm -rf build
  PATH="/tmp/bin:$PATH" make PLATFORM=rv32xsoc CROSS_COMPILE=riscv32-unknown-elf- \
    FW_PAYLOAD_PATH="$BUILD_ROOT/linux/arch/riscv/boot/Image" \
    FW_FDT_PATH="$BUILD_ROOT/rv32xsoc.dtb" -j"$(nproc)"
)

# 4. Build rv32x_simulation and run Linux + BusyBox
rm -f "$SIM_DIR/rv32x_simulation"
make -C "$SIM_DIR" obj_dir SIMOPT=-DKERNEL_START_ADDR=0x80400000
make -C "$SIM_DIR" rv32x_simulation SIMOPT=-DKERNEL_START_ADDR=0x80400000 -j"$(nproc)"

FW_PAYLOAD="$BUILD_ROOT/opensbi/build/platform/rv32xsoc/firmware/fw_payload.elf"
if [[ $INTERACTIVE -eq 1 ]]; then
  cd "$SIM_DIR"
  exec ./rv32x_simulation "$FW_PAYLOAD" --no-sim-exit
else
  exec python3 "$SCRIPT_DIR/run_linux_busybox_test.py" --elf "$FW_PAYLOAD" --log "$BUILD_ROOT/boot.log"
fi
