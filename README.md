# PS/2 Keyboard Receiver — RTL Rush 2026

A modular, synthesizable SystemVerilog implementation and self-checking verification suite for a **PS/2 Keyboard Receiver (Scan Code Set 2)**.

## Features

- **Metastability-safe clock domain crossing (CDC)**: Multi-stage flip-flop synchronization for asynchronous `ps2_clk` and `ps2_data` inputs with single-bit sampling on every synchronized falling edge of `ps2_clk`.
- **Full 11-bit PS/2 frame validation**: Verifies start bit (`0`), 8 data bits (LSB first), odd parity bit, and stop bit (`1`). Discards corrupted frames and emits a single-cycle `error` pulse without requiring a reset.
- **Scan Code Set 2 decoding**:
  - Ordinary single-byte make (press) codes (e.g., `1C`).
  - `F0`-prefixed break (release) sequences (e.g., `F0 1C`).
  - **Bonus**: `E0`-prefixed extended key press and release sequences, including all four arrow keys:
    - Up: `E0 75` / `E0 F0 75`
    - Down: `E0 72` / `E0 F0 72`
    - Left: `E0 6B` / `E0 F0 6B`
    - Right: `E0 74` / `E0 F0 74`
- **Prefix safety**: Prefix bytes (`E0`, `F0`) never generate spurious key events, and any pending prefix state is automatically cleared upon a frame error.
- **Strict single-cycle pulses**: `event_valid` and `error` are guaranteed to be mutually exclusive, 1-clock-cycle pulses.

---

## Project Structure

```text
PS2_Keyboard_Receiver/
├── rtl/
│   ├── ps2_synchronizer.sv      # Module A: Input Sampling & CDC Synchronizer
│   ├── ps2_frame_validator.sv   # Module B: 11-Bit Frame Collector & Validator
│   ├── ps2_event_decoder.sv     # Module C: Scan Code Set 2 Event Decoder FSM
│   └── ps2_receiver.sv          # Top-Level PS/2 Receiver Wrapper
├── tb/
│   └── tb_ps2_receiver.sv       # Self-Checking SystemVerilog Testbench
├── sim/
│   ├── run_sim.sh               # Linux / macOS / Git Bash simulation script
│   └── run_sim.bat              # Windows Command Prompt simulation script
├── waves/
│   ├── ps2_receiver.gtkw        # Pre-configured GTKWave signal layout
│   └── ps2_receiver.vcd         # Generated simulation waveform (after running sim)
└── README.md
```

---

## Architecture Overview

```text
                +------------------+     bit_valid    +---------------------+   byte_valid   +-------------------+
ps2_clk  ------>|                  |----------------->|                     |--------------->|                   |---> scan_code[7:0]
                | ps2_synchronizer |     bit_data     | ps2_frame_validator |  data_byte[7:0]| ps2_event_decoder |---> key_release
ps2_data ------>| (Input Sampling) |----------------->|  (11-bit Frame Val) |--------------->| (Set 2 Event FSM) |---> key_extended
                +------------------+                  |                     |  frame_error   |                   |---> event_valid
                                                      +---------------------+--------------->|                   |---> error
                                                                                             +-------------------+
```

### Top-Level Port Interface (`ps2_receiver`)

| Port           | Direction | Width | Description                                           |
| -------------- | --------- | ----- | ----------------------------------------------------- |
| `clk`          | input     | 1     | System clock                                          |
| `rst`          | input     | 1     | Synchronous active-high reset                         |
| `ps2_clk`      | input     | 1     | Asynchronous PS/2 serial clock (idles high)           |
| `ps2_data`     | input     | 1     | Asynchronous PS/2 serial data (idles high)            |
| `scan_code`    | output    | 8     | Decoded 8-bit PS/2 Scan Code Set 2 byte               |
| `key_release`  | output    | 1     | `1` for break/release (`F0`), `0` for make/press      |
| `key_extended` | output    | 1     | `1` for extended (`E0`) key, `0` for ordinary key     |
| `event_valid`  | output    | 1     | One-clock-cycle pulse when a key event is complete    |
| `error`        | output    | 1     | One-clock-cycle pulse when an invalid frame is caught |

---

## Running the Simulation

### Prerequisites
- [Icarus Verilog](https://bleyer.org/icarus/) (`iverilog` & `vvp`)
- [GTKWave](https://gtkwave.sourceforge.net/) (bundled with the Windows Icarus Verilog installer)

### Option 1: Run Using Provided Scripts

**Windows (Command Prompt / PowerShell):**
```bat
cd PS2_Keyboard_Receiver
sim\run_sim.bat
```

**Linux / macOS / Git Bash:**
```bash
cd PS2_Keyboard_Receiver
bash sim/run_sim.sh
```

### Option 2: Manual Commands

From inside `PS2_Keyboard_Receiver/`:
```bash
iverilog -g2012 -Wall -o sim/sim.out \
    rtl/ps2_synchronizer.sv \
    rtl/ps2_frame_validator.sv \
    rtl/ps2_event_decoder.sv \
    rtl/ps2_receiver.sv \
    tb/tb_ps2_receiver.sv

vvp sim/sim.out
```

---

## Viewing Waveforms in GTKWave

After running the simulation, launch GTKWave with the pre-configured signal layout:

```bash
gtkwave waves/ps2_receiver.vcd waves/ps2_receiver.gtkw
```

The `.gtkw` layout automatically loads and groups:
1. **Clock & Reset**: `clk`, `rst`
2. **PS/2 Raw Bus & Input Sampler**: `ps2_clk`, `ps2_data`, `ps2_clk_sync`, `ps2_data_sync`, `bit_valid`, `bit_data`
3. **Frame Validator**: `state`, `bit_count[3:0]`, `shift_reg[10:0]`, `frame_byte[7:0]`, `byte_valid`, `frame_error`
4. **Event Decoder & Receiver Outputs**: `state[1:0]`, `scan_code[7:0]`, `event_valid`, `key_release`, `key_extended`, `error`

---

## Verification Suite Summary

`tb/tb_ps2_receiver.sv` runs 7 structured verification groups (40 automated checks):

1. **Normal Key Press & Release (`1C, F0, 1C`)**: Verifies exactly 2 key events (`1C` press, `1C` release), zero errors, and no event on `F0` alone.
2. **Bad-Parity Injection & Immediate Recovery**: Verifies 1 error pulse, 0 key events on the bad frame, and immediate clean decoding of the next valid key (`23`) without reset.
3. **Bad Start-Bit & Bad Stop-Bit Rejection**: Verifies invalid start (`1`) and invalid stop (`0`) frames each produce 1 error pulse and 0 events, followed by clean recovery (`1B`).
4. **Pending Prefix Clearing on Error**: Verifies that a frame error after `E0` or `F0` clears pending prefix state so the following `1C` decodes as a normal press (`rel=0, ext=0`).
5. **Bonus Extended Arrow Keys**: Verifies press and release sequences for Up (`E0 75`), Down (`E0 72`), Left (`E0 6B`), and Right (`E0 74`).
6. **Consecutive Mixed Sequences**: Verifies back-to-back interleaved normal and extended press/release sequences.
7. **Protocol Invariants**: Continuously monitors that `event_valid` and `error` are strictly 1-clock-cycle pulses and mutually exclusive.
