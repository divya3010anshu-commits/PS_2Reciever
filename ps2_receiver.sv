`timescale 1ns/1ps

//==============================================================================
// Module      : ps2_receiver
// Project     : PS/2 Keyboard Receiver (RTL Rush 2026)
// Description : Top-level PS/2 Keyboard Receiver integrating:
//                 1. ps2_synchronizer    (Input Sampling Module)
//                 2. ps2_frame_validator (Frame Validation Module)
//                 3. ps2_event_decoder   (Event Decoder Module)
//==============================================================================

module ps2_receiver (
    input  logic       clk,          // System clock
    input  logic       rst,          // Synchronous active-high reset
    input  logic       ps2_clk,      // Asynchronous PS/2 clock input
    input  logic       ps2_data,     // Asynchronous PS/2 data input
    output logic [7:0] scan_code,    // Decoded 8-bit PS/2 Set 2 scan code
    output logic       key_release,  // 1 = key release, 0 = key press
    output logic       key_extended, // 1 = E0-prefixed extended key
    output logic       event_valid,  // One-clock-cycle pulse on valid key event
    output logic       error         // One-clock-cycle pulse on invalid frame
);

    // Interconnect signals between submodules
    logic       ps2_clk_sync;
    logic       ps2_data_sync;
    logic       bit_valid;
    logic       bit_data;

    logic [7:0] frame_byte;
    logic       byte_valid;
    logic       frame_error;

    //--------------------------------------------------------------------------
    // A. Input Sampling Module
    //--------------------------------------------------------------------------
    ps2_synchronizer u_synchronizer (
        .clk           (clk),
        .rst           (rst),
        .ps2_clk       (ps2_clk),
        .ps2_data      (ps2_data),
        .ps2_clk_sync  (ps2_clk_sync),
        .ps2_data_sync (ps2_data_sync),
        .bit_valid     (bit_valid),
        .bit_data      (bit_data)
    );

    //--------------------------------------------------------------------------
    // B. Frame Validation Module
    //--------------------------------------------------------------------------
    ps2_frame_validator u_frame_validator (
        .clk         (clk),
        .rst         (rst),
        .bit_valid   (bit_valid),
        .bit_data    (bit_data),
        .data_byte   (frame_byte),
        .byte_valid  (byte_valid),
        .frame_error (frame_error)
    );

    //--------------------------------------------------------------------------
    // C. Event Decoder Module
    //--------------------------------------------------------------------------
    ps2_event_decoder u_event_decoder (
        .clk          (clk),
        .rst          (rst),
        .data_byte    (frame_byte),
        .byte_valid   (byte_valid),
        .frame_error  (frame_error),
        .scan_code    (scan_code),
        .key_release  (key_release),
        .key_extended (key_extended),
        .event_valid  (event_valid),
        .error        (error)
    );

endmodule
