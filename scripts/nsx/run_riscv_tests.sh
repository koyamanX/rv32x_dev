#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
RV32X_DIR="$(cd "$SCRIPT_DIR/../.." && pwd)"
SIM_DIR="$RV32X_DIR/simulation"

if [[ ! -x /tmp/bin/riscv32-unknown-elf-gcc ]]; then
  "$SCRIPT_DIR/install_host_tools.sh"
fi

rm -f "$SIM_DIR/rv32x_simulation"
make -C "$SIM_DIR" obj_dir
make -C "$SIM_DIR" rv32x_simulation -j"$(nproc)"
exec make -C "$SIM_DIR" run_riscv_tests
