# NSX ビルド・検証スクリプト（`rv32x_dev`）

このディレクトリには、`nsxc` コンパイラ（組み込みプリプロセッサを含む）と Verilator・`/tmp` 配下のホストツールチェーンを用いて `rv32x_dev` をビルド・検証するためのスクリプトをまとめています。サードパーティ製ソース・`.deb`・生成物はすべて `/tmp/` 配下で扱います。

## スクリプト一覧

- `install_host_tools.sh`
  - ホスト側 `apt` パッケージ（`--install-apt` で自動導入可）を確認し、ユーザー空間ツール（`bison`, `flex`, `m4`, `dtc`, `binutils-riscv64-linux-gnu`）、RV32 ツールチェーンラッパ（`/tmp/bin`, `/tmp/rv32-bin`）、静的 RV32 `musl`（`/tmp/rv32-musl`）をセットアップします。
- Makefile ビルド（`simulation/Makefile`・`FPGA/Makefile`・`FPGA/sim/Makefile`）
  - 各 `.nsx` ソースを `nsxc --check` で個別検査した上で、`nsxc --target sim` / `--target synth` を直接呼び出し、`simulation/out/rv32x_simulation.sv` や `FPGA/synth/rv32x.sv` を生成します。`patches/mmcspi-nsx.patch` はビルド用コピーに適用するため、ネストされたサブモジュールを汚しません。
- `run_riscv_tests.sh`
  - `rv32x_simulation` と `software/riscv-tests/isa` をビルドし、`simulation/run_riscv_tests.py no_log` を実行します。
- `build_and_run_linux.sh` / `run_linux_busybox_test.py`
  - `patches/opensbi-rv32xsoc.patch` 等をビルド用コピー（`/tmp/linux_build/opensbi`）に適用の上、静的 BusyBox + initramfs（`/tmp/linux_build/fsbuild`）、Linux 5.11 `Image`、`rv32xsoc.dtb`、OpenSBI `fw_payload.elf`、`rv32x_simulation` をビルドして起動します。
  - 引数なしでは `run_linux_busybox_test.py` による UART 自動検証（`/tmp/linux_build/boot.log` 出力）、`--interactive` 指定時は対話コンソールを起動します。

## 実行例

```bash
# 1. ホストツール・RV32 musl のセットアップ（必要時のみ --install-apt）
./scripts/nsx/install_host_tools.sh --install-apt

# 2. riscv-tests のビルドと実行
./scripts/nsx/run_riscv_tests.sh

# 3. Linux 5.11 + BusyBox のビルドと UART 自動検証
./scripts/nsx/build_and_run_linux.sh
```
