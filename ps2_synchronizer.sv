`timescale 1ns/1ps

//==============================================================================
// Module      : ps2_synchronizer
// Project     : PS/2 Keyboard Receiver (RTL Rush 2026)
// Description : Input Sampling Module.
//               Synchronizes asynchronous PS/2 clock and data signals into the
//               system clock domain using multi-stage flip-flop synchronizers,
//               detects the falling edge of the synchronized PS/2 clock, and
//               samples exactly one data bit per falling edge.
//==============================================================================

module ps2_synchronizer (
    input  logic clk,           // System clock
    input  logic rst,           // Synchronous active-high reset
    input  logic ps2_clk,       // Asynchronous PS/2 clock input (idle high)
    input  logic ps2_data,      // Asynchronous PS/2 data input (idle high)
    output logic ps2_clk_sync,  // Synchronized PS/2 clock (for observation/debug)
    output logic ps2_data_sync, // Synchronized PS/2 data (for observation/debug)
    output logic bit_valid,     // One-clock-cycle pulse when a bit is sampled
    output logic bit_data       // Sampled PS/2 data bit
);

    // 3-stage flip-flop chain for PS/2 clock:
    //   [0] : stage-1 metastability resolution flip-flop
    //   [1] : stage-2 synchronized PS/2 clock
    //   [2] : delayed synchronized PS/2 clock for falling-edge detection
    logic [2:0] ps2_clk_ff;

    // 2-stage flip-flop synchronizer for PS/2 data (time-aligned with ps2_clk_ff[1])
    logic [1:0] ps2_data_ff;

    // Combinational falling-edge strobe of synchronized PS/2 clock
    logic ps2_clk_fall;

    assign ps2_clk_sync  = ps2_clk_ff[1];
    assign ps2_data_sync = ps2_data_ff[1];
    assign ps2_clk_fall  = ps2_clk_ff[2] & ~ps2_clk_ff[1];

    always_ff @(posedge clk) begin
        if (rst) begin
            // PS/2 bus idles high; reset synchronizers high to prevent false edges
            ps2_clk_ff  <= 3'b111;
            ps2_data_ff <= 2'b11;
            bit_valid   <= 1'b0;
            bit_data    <= 1'b1;
        end else begin
            // Shift asynchronous inputs through synchronizer chains
            ps2_clk_ff  <= {ps2_clk_ff[1:0], ps2_clk};
            ps2_data_ff <= {ps2_data_ff[0], ps2_data};

            // Sample exactly one data bit on each falling edge of ps2_clk
            bit_valid   <= ps2_clk_fall;
            if (ps2_clk_fall) begin
                bit_data <= ps2_data_ff[1];
            end
        end
    end

endmodule
