`timescale 1ns/1ps

//==============================================================================
// Module      : ps2_frame_validator
// Project     : PS/2 Keyboard Receiver (RTL Rush 2026)
// Description : Frame Validation Module.
//               Collects 11-bit PS/2 serial frames:
//                 bit  0    : Start bit (must be 0)
//                 bits 1..8 : 8 data bits (LSB first)
//                 bit  9    : Odd parity bit (total 1s across data + parity is odd)
//                 bit 10    : Stop bit (must be 1)
//               Validates start, stop, and odd parity bits. Outputs a one-cycle
//               byte_valid pulse with the decoded byte on valid frames, or a
//               one-cycle frame_error pulse while discarding invalid frames.
//==============================================================================

module ps2_frame_validator (
    input  logic       clk,         // System clock
    input  logic       rst,         // Synchronous active-high reset
    input  logic       bit_valid,   // One-cycle strobe indicating sampled bit
    input  logic       bit_data,    // Sampled serial bit from input sampler
    output logic [7:0] data_byte,   // Validated 8-bit scan code byte
    output logic       byte_valid,  // One-clock-cycle pulse for valid frame
    output logic       frame_error  // One-clock-cycle pulse for invalid frame
);

    typedef enum logic {
        S_IDLE    = 1'b0,
        S_RECEIVE = 1'b1
    } frame_state_t;

    frame_state_t state;
    logic [3:0]   bit_count;   // Counts bits 0..10 within an 11-bit PS/2 frame
    logic [10:0]  shift_reg;   // Shift register capturing incoming bits LSB-first

    // Combinational next-shift value and frame integrity checks
    logic [10:0]  next_shift;
    logic         start_ok;
    logic         stop_ok;
    logic         parity_ok;
    logic         frame_ok;

    // Shift incoming bit into MSB so after 11 bits:
    //   next_shift[0]    = start bit
    //   next_shift[8:1]  = data[7:0] (LSB first)
    //   next_shift[9]    = parity bit
    //   next_shift[10]   = stop bit
    assign next_shift = {bit_data, shift_reg[10:1]};
    assign start_ok   = (next_shift[0]  == 1'b0);
    assign stop_ok    = (next_shift[10] == 1'b1);
    assign parity_ok  = (^next_shift[9:1] == 1'b1); // Odd parity across 8 data + 1 parity
    assign frame_ok   = start_ok && stop_ok && parity_ok;

    always_ff @(posedge clk) begin
        if (rst) begin
            state       <= S_IDLE;
            bit_count   <= 4'd0;
            shift_reg   <= 11'd0;
            data_byte   <= 8'h00;
            byte_valid  <= 1'b0;
            frame_error <= 1'b0;
        end else begin
            // Default: ensure output pulses are strictly one clock cycle wide
            byte_valid  <= 1'b0;
            frame_error <= 1'b0;

            case (state)
                S_IDLE: begin
                    if (bit_valid) begin
                        shift_reg <= next_shift;
                        bit_count <= 4'd1;
                        state     <= S_RECEIVE;
                    end
                end

                S_RECEIVE: begin
                    if (bit_valid) begin
                        shift_reg <= next_shift;
                        if (bit_count == 4'd10) begin
                            // 11th bit (stop bit) received: evaluate complete frame
                            bit_count <= 4'd0;
                            state     <= S_IDLE;
                            if (frame_ok) begin
                                data_byte  <= next_shift[8:1];
                                byte_valid <= 1'b1;
                            end else begin
                                frame_error <= 1'b1;
                            end
                        end else begin
                            bit_count <= bit_count + 4'd1;
                        end
                    end
                end

                default: begin
                    state     <= S_IDLE;
                    bit_count <= 4'd0;
                end
            endcase
        end
    end

endmodule
