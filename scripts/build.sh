#!/bin/bash
# Build the Storey Peak DDR3 benchmark bitstream with Intel Quartus Prime Standard (tested on 25.1std).
#
# Prerequisites:
#   - Quartus on PATH (or QUARTUS_ROOTDIR set) with Stratix V device support
#   - REF_QSYS pointing to qsys/system.qsys from https://github.com/ruurdk/pp-sp-reference-design
set -euo pipefail
cd "$(dirname "$0")/.."

if [ -n "${QUARTUS_ROOTDIR:-}" ]; then
  export PATH="$QUARTUS_ROOTDIR/bin:$QUARTUS_ROOTDIR/sopc_builder/bin:$PATH"
fi

REF_QSYS="${REF_QSYS:-qsys/system_ref.qsys}"
if [ ! -f "$REF_QSYS" ]; then
  echo "Missing reference Platform Designer file: $REF_QSYS" >&2
  echo "Clone https://github.com/ruurdk/pp-sp-reference-design and run:" >&2
  echo "  REF_QSYS=/path/to/pp-sp-reference-design/qsys/system.qsys ./scripts/build.sh" >&2
  exit 1
fi

mkdir -p qsys
if [ "$(realpath "$REF_QSYS")" != "$(realpath -m qsys/system_ref.qsys)" ]; then
  cp "$REF_QSYS" qsys/system_ref.qsys
fi

SP="$PWD/ip_cores/**/*,\$"
rm -f qsys/system.qsys
qsys-script --script=scripts/make_qsys.tcl --search-path="$SP"
(cd qsys && qsys-generate system.qsys --synthesis=VERILOG --part=5SGSMD5K2F40I3L --search-path="$SP")
(cd project && quartus_sh --flow compile ddr3_test)
ls -l project/output_files/ddr3_test.sof
