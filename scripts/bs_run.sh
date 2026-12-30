#!/bin/bash
# Load the DDR3 benchmark bitstream onto a Storey Peak card over on-board FT232H JTAG
# (volatile SRAM load — a power cycle restores the factory flash image) and run the
# System Console benchmarks.
#
# Usage:
#   [SKIP_PGM=1] [TESTS="speed random"] [HEAT_MINS=10] ./scripts/bs_run.sh [path/to/ddr3_test.sof] [size_bytes]
#
# Prerequisites on the JTAG host:
#   - Quartus Programmer + System Console (set QUARTUS_ROOTDIR if not on PATH)
#   - libjtag_hw_otma.so installed in $QUARTUS_ROOTDIR/linux64/ (or set JTAG_OTMA_SO)
#   - System /usr/bin/openocd (for initial FT232H MPSSE setup)
#   - PCIe AER/SERR masked on the card's root port (see host/catapult-mask-aer)
set -euo pipefail
D="$(cd "$(dirname "$0")" && pwd)"
if [ -n "${QUARTUS_ROOTDIR:-}" ]; then
  export PATH="$QUARTUS_ROOTDIR/bin:$QUARTUS_ROOTDIR/sopc_builder/bin:$PATH"
fi
export LC_ALL=C

SOF=${1:-$D/../project/output_files/ddr3_test.sof}
if [ -n "${JTAG_OTMA_SO:-}" ] && [ -n "${QUARTUS_ROOTDIR:-}" ]; then
  cp -u "$JTAG_OTMA_SO" "$QUARTUS_ROOTDIR/linux64/"
fi

# The OTMA FT232H driver does not initialize MPSSE mode itself: let system OpenOCD do it once.
# Use /usr/bin/openocd explicitly because Quartus bundles an older openocd without FTDI configs.
/usr/bin/openocd -f interface/ftdi/um232h.cfg -c "adapter speed 6000; transport select jtag; \
  jtag newtap auto0 tap -irlen 10 -expected-id 0x029070dd; init; exit" 2>&1 | grep -E "tap/device found|Error" || true
jtagconfig

if [ "${SKIP_PGM:-0}" != 1 ]; then
  quartus_pgm -c 1 -m jtag -o "p;$SOF@1"
  sleep 2   # EMIF calibration completes well under a second
fi

# -disable_readline and </dev/null: without both, System Console suppresses script output.
SC="system-console -cli -disable_readline"
for t in ${TESTS:-speed random}; do
  case $t in
    speed)  $SC --script="$D/ddr3_speed.tcl" ${2:-} ;;
    random) $SC --script="$D/ddr3_random.tcl" ;;
    heat)   $SC --script="$D/ddr3_heat.tcl" ${HEAT_MINS:-10} ;;
  esac </dev/null 2>&1 | sed -n '/^%/,$p' | grep -vE 'java.lang.Exception: exit|^"(error "exit|exit [0-9])' || true
done
