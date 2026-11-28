#!/usr/bin/env bash
set -euo pipefail

# Navigate to project root (PS2_Keyboard_Receiver/)
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PROJECT_DIR="$(cd "${SCRIPT_DIR}/.." && pwd)"
cd "${PROJECT_DIR}"

mkdir -p sim waves

echo "[1/2] Compiling RTL and Testbench with Icarus Verilog (SystemVerilog-2012)..."
iverilog -g2012 -Wall -o sim/sim.out \
    rtl/ps2_synchronizer.sv \
    rtl/ps2_frame_validator.sv \
    rtl/ps2_event_decoder.sv \
    rtl/ps2_receiver.sv \
    tb/tb_ps2_receiver.sv

echo "[2/2] Running simulation with vvp..."
vvp sim/sim.out

echo ""
echo "Waveform saved to: ${PROJECT_DIR}/waves/ps2_receiver.vcd"
echo "To view in GTKWave, run:"
echo "  gtkwave waves/ps2_receiver.vcd waves/ps2_receiver.gtkw"
