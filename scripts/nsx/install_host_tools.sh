#!/usr/bin/env bash
set -euo pipefail

INSTALL_APT=0
for arg in "$@"; do
  case "$arg" in
    --install-apt)
      INSTALL_APT=1
      ;;
    -h|--help)
      echo "Usage: $0 [--install-apt]"
      exit 0
      ;;
    *)
      echo "Unknown option: $arg" >&2
      exit 1
      ;;
  esac
done

APT_PKGS=(
  verilator
  gcc-riscv64-unknown-elf
  binutils-riscv64-unknown-elf
  picolibc-riscv64-unknown-elf
  binutils-multiarch
  binutils-multiarch-dev
)

need_apt=0
for cmd in verilator riscv64-unknown-elf-gcc riscv64-unknown-elf-as; do
  if ! command -v "$cmd" >/dev/null 2>&1; then
    need_apt=1
  fi
done
if [[ ! -d /usr/lib/picolibc/riscv64-unknown-elf/include || ! -f /usr/include/bfd.h ]]; then
  need_apt=1
fi

if [[ $need_apt -eq 1 ]]; then
  if [[ $INSTALL_APT -eq 1 ]]; then
    sudo apt-get update
    sudo apt-get install -y "${APT_PKGS[@]}"
  else
    echo "Missing required host apt packages. Re-run with --install-apt or run:" >&2
    echo "  sudo apt-get update && sudo apt-get install -y ${APT_PKGS[*]}" >&2
    exit 1
  fi
fi

mkdir -p /tmp/bin /tmp/rv32-bin /tmp/host-tools/debs /tmp/host-tools/root

# 1. Extract user-space host tools & RV32 Linux linker from apt .debs into /tmp/host-tools
if [[ ! -x /tmp/host-tools/root/usr/bin/bison || \
      ! -x /tmp/host-tools/root/usr/bin/flex || \
      ! -x /tmp/host-tools/root/usr/bin/m4 || \
      ! -x /tmp/host-tools/root/usr/bin/dtc || \
      ! -x /tmp/host-tools/root/usr/bin/riscv64-linux-gnu-ld.bfd ]]; then
  DEB_PKGS=(
    bison flex libfl2 libfl-dev m4
    device-tree-compiler libfdt1 libelf-dev libzstd-dev
    binutils-riscv64-linux-gnu
  )
  (
    cd /tmp/host-tools/debs
    apt download "${DEB_PKGS[@]}"
    for deb in ./*.deb; do
      dpkg-deb -x "$deb" /tmp/host-tools/root
    done
  )
fi

for tool in bison dtc flex m4; do
  cat > "/tmp/bin/$tool" <<EOF
#!/bin/bash
export M4=/tmp/host-tools/root/usr/bin/m4
export BISON_PKGDATADIR=/tmp/host-tools/root/usr/share/bison
export LD_LIBRARY_PATH="/tmp/host-tools/root/usr/lib/x86_64-linux-gnu:\${LD_LIBRARY_PATH:-}"
exec /tmp/host-tools/root/usr/bin/$tool "\$@"
EOF
  chmod +x "/tmp/bin/$tool"
done

# 3. Create RV32 bare-metal wrappers (/tmp/rv32-bin & /tmp/bin)
cat > /tmp/rv32-bin/as <<'EOF'
#!/usr/bin/env python3
import os, re, subprocess, sys, tempfile

CSR_MAP = {"sptbr": "satp", "sbadaddr": "stval", "mbadaddr": "mtval"}
pat = re.compile(r'\b(sptbr|sbadaddr|mbadaddr)\b')

args = sys.argv[1:]
new_args = []
tmps = []
try:
    for a in args:
        if a.startswith("-march=rv32") and "g" not in a[7:] and "_zicsr" not in a:
            a = a + "_zicsr_zifencei"
        elif not a.startswith("-") and a.endswith((".s", ".S")) and os.path.isfile(a):
            txt = open(a, "r", encoding="utf-8", errors="replace").read()
            new_txt = pat.sub(lambda m: CSR_MAP[m.group(1)], txt)
            if new_txt != txt:
                fd, tpath = tempfile.mkstemp(suffix=".s", prefix="rv32as_")
                os.close(fd)
                with open(tpath, "w", encoding="utf-8") as fp:
                    fp.write(new_txt)
                tmps.append(tpath)
                new_args.append(tpath)
                continue
        new_args.append(a)
    sys.exit(subprocess.call(["/usr/bin/riscv64-unknown-elf-as"] + new_args))
finally:
    for t in tmps:
        try:
            os.unlink(t)
        except OSError:
            pass
EOF
chmod +x /tmp/rv32-bin/as

cat > /tmp/rv32-bin/ld <<'EOF'
#!/bin/bash
export LD_LIBRARY_PATH="/tmp/host-tools/root/usr/lib/x86_64-linux-gnu:/tmp/host-tools/root/usr/lib/riscv64-linux-gnu${LD_LIBRARY_PATH:+:$LD_LIBRARY_PATH}"
exec /tmp/host-tools/root/usr/bin/riscv64-linux-gnu-ld.bfd "$@"
EOF
chmod +x /tmp/rv32-bin/ld
ln -sf ld /tmp/rv32-bin/real-ld
ln -sf ld /tmp/rv32-bin/riscv64-unknown-elf-ld

cat > /tmp/bin/riscv32-unknown-elf-gcc <<'EOF'
#!/bin/bash
args=()
use_picolibc=1
for arg in "$@"; do
  case "$arg" in
    -nostdinc|-nostdlib|-ffreestanding)
      use_picolibc=0
      args+=("$arg")
      ;;
    -march=rv32*)
      if [[ "$arg" != *g* && "$arg" != *_zicsr* ]]; then
        args+=("${arg}_zicsr_zifencei")
      else
        args+=("$arg")
      fi
      ;;
    *)
      args+=("$arg")
      ;;
  esac
done
extra=()
if [[ $use_picolibc -eq 1 ]]; then
  extra+=(-isystem /usr/lib/picolibc/riscv64-unknown-elf/include)
fi
exec /usr/bin/riscv64-unknown-elf-gcc -B/tmp/rv32-bin "${extra[@]}" "${args[@]}"
EOF
chmod +x /tmp/bin/riscv32-unknown-elf-gcc

cat > /tmp/bin/riscv32-unknown-elf-as <<'EOF'
#!/bin/bash
exec /tmp/rv32-bin/as -march=rv32ima_zicsr_zifencei -mabi=ilp32 "$@"
EOF
chmod +x /tmp/bin/riscv32-unknown-elf-as

cat > /tmp/bin/riscv32-unknown-elf-ld <<'EOF'
#!/bin/bash
if [[ " $* " == *" -m"* ]]; then
  exec /tmp/rv32-bin/ld "$@"
else
  exec /tmp/rv32-bin/ld -melf32lriscv "$@"
fi
EOF
chmod +x /tmp/bin/riscv32-unknown-elf-ld

for tool in ar cpp nm objcopy objdump ranlib readelf size strip; do
  cat > "/tmp/bin/riscv32-unknown-elf-$tool" <<EOF
#!/bin/bash
exec /usr/bin/riscv64-unknown-elf-$tool "\$@"
EOF
  chmod +x "/tmp/bin/riscv32-unknown-elf-$tool"
done

# 4. Build static RV32 musl libc in /tmp/linux_build/musl -> /tmp/rv32-musl
if [[ ! -f /tmp/rv32-musl/lib/libc.a || ! -f /tmp/rv32-musl/lib/musl-gcc.specs ]]; then
  mkdir -p /tmp/linux_build
  if [[ ! -d /tmp/linux_build/musl/.git ]]; then
    rm -rf /tmp/linux_build/musl
    git clone --depth=1 --branch v1.2.5 https://git.musl-libc.org/git/musl /tmp/linux_build/musl
  fi
  (
    cd /tmp/linux_build/musl
    PATH="/tmp/bin:$PATH" \
      AR=riscv64-unknown-elf-ar \
      RANLIB=riscv64-unknown-elf-ranlib \
      CC="riscv64-unknown-elf-gcc -march=rv32ima_zicsr_zifencei -mabi=ilp32 -B/tmp/rv32-bin" \
      ./configure --target=riscv32-linux-musl --prefix=/tmp/rv32-musl --syslibdir=/tmp/rv32-musl/lib --disable-shared
    PATH="/tmp/bin:$PATH" make -j"$(nproc)"
    PATH="/tmp/bin:$PATH" make install
  )
fi

cat > /tmp/bin/riscv32-linux-musl-gcc <<'EOF'
#!/bin/bash
exec /usr/bin/riscv64-unknown-elf-gcc -D__linux__ -D__unix__ -march=rv32ima_zicsr_zifencei -mabi=ilp32 -B/tmp/rv32-bin -specs=/tmp/rv32-musl/lib/musl-gcc.specs "$@"
EOF
chmod +x /tmp/bin/riscv32-linux-musl-gcc

for tool in as cpp ld; do
  cat > "/tmp/bin/riscv32-linux-musl-$tool" <<EOF
#!/bin/bash
exec /tmp/bin/riscv32-unknown-elf-$tool "\$@"
EOF
  chmod +x "/tmp/bin/riscv32-linux-musl-$tool"
done

for tool in ar nm objcopy objdump ranlib readelf size strip; do
  cat > "/tmp/bin/riscv32-linux-musl-$tool" <<EOF
#!/bin/bash
exec /usr/bin/riscv64-unknown-elf-$tool "\$@"
EOF
  chmod +x "/tmp/bin/riscv32-linux-musl-$tool"
done

echo "[host-tools] Installed/verified tools in /tmp/bin, /tmp/rv32-bin, and /tmp/rv32-musl"
