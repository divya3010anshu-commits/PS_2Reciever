`timescale 1ns/1ps

//==============================================================================
// Module      : ps2_event_decoder
// Project     : PS/2 Keyboard Receiver (RTL Rush 2026)
// Description : Event Decoder Module.
//               Decodes validated PS/2 Scan Code Set 2 bytes into complete key
//               press and release events, handling normal keys, F0 break/release
//               prefixes, and E0 extended-key prefixes (including arrow keys).
//               Prefix bytes alone never generate events, and any frame error
//               clears pending prefix state and asserts a one-cycle error pulse.
//==============================================================================

module ps2_event_decoder (
    input  logic       clk,          // System clock
    input  logic       rst,          // Synchronous active-high reset
    input  logic [7:0] data_byte,    // Validated byte from frame validator
    input  logic       byte_valid,   // One-cycle pulse indicating valid byte
    input  logic       frame_error,  // One-cycle pulse indicating damaged frame
    output logic [7:0] scan_code,    // Decoded 8-bit scan code
    output logic       key_release,  // 1 = key release (F0 prefix), 0 = key press
    output logic       key_extended, // 1 = extended key (E0 prefix), 0 = normal
    output logic       event_valid,  // One-clock-cycle pulse on completed key event
    output logic       error         // One-clock-cycle pulse on invalid frame
);

    localparam logic [7:0] PREFIX_RELEASE  = 8'hF0;
    localparam logic [7:0] PREFIX_EXTENDED = 8'hE0;

    typedef enum logic [1:0] {
        ST_IDLE        = 2'b00, // No active prefix
        ST_RELEASE     = 2'b01, // Received F0 (break prefix)
        ST_EXTENDED    = 2'b10, // Received E0 (extended prefix)
        ST_EXT_RELEASE = 2'b11  // Received E0 followed by F0 (extended break)
    } decoder_state_t;

    decoder_state_t state;

    always_ff @(posedge clk) begin
        if (rst) begin
            state        <= ST_IDLE;
            scan_code    <= 8'h00;
            key_release  <= 1'b0;
            key_extended <= 1'b0;
            event_valid  <= 1'b0;
            error        <= 1'b0;
        end else begin
            // Default: one-clock-cycle pulses return low
            event_valid <= 1'b0;
            error       <= 1'b0;

            if (frame_error) begin
                // Damaged frame: clear any pending prefix state, assert error pulse
                state <= ST_IDLE;
                error <= 1'b1;
            end else if (byte_valid) begin
                case (state)
                    ST_IDLE: begin
                        if (data_byte == PREFIX_EXTENDED) begin
                            state <= ST_EXTENDED;
                        end else if (data_byte == PREFIX_RELEASE) begin
                            state <= ST_RELEASE;
                        end else begin
                            // Normal key press
                            scan_code    <= data_byte;
                            key_release  <= 1'b0;
                            key_extended <= 1'b0;
                            event_valid  <= 1'b1;
                            state        <= ST_IDLE;
                        end
                    end

                    ST_RELEASE: begin
                        if (data_byte == PREFIX_RELEASE) begin
                            state <= ST_RELEASE;
                        end else if (data_byte == PREFIX_EXTENDED) begin
                            state <= ST_EXTENDED;
                        end else begin
                            // Normal key release (F0 <key>)
                            scan_code    <= data_byte;
                            key_release  <= 1'b1;
                            key_extended <= 1'b0;
                            event_valid  <= 1'b1;
                            state        <= ST_IDLE;
                        end
                    end

                    ST_EXTENDED: begin
                        if (data_byte == PREFIX_RELEASE) begin
                            state <= ST_EXT_RELEASE;
                        end else if (data_byte == PREFIX_EXTENDED) begin
                            state <= ST_EXTENDED;
                        end else begin
                            // Extended key press (E0 <key>)
                            scan_code    <= data_byte;
                            key_release  <= 1'b0;
                            key_extended <= 1'b1;
                            event_valid  <= 1'b1;
                            state        <= ST_IDLE;
                        end
                    end

                    ST_EXT_RELEASE: begin
                        if (data_byte == PREFIX_RELEASE) begin
                            state <= ST_EXT_RELEASE;
                        end else if (data_byte == PREFIX_EXTENDED) begin
                            state <= ST_EXTENDED;
                        end else begin
                            // Extended key release (E0 F0 <key>)
                            scan_code    <= data_byte;
                            key_release  <= 1'b1;
                            key_extended <= 1'b1;
                            event_valid  <= 1'b1;
                            state        <= ST_IDLE;
                        end
                    end

                    default: begin
                        state <= ST_IDLE;
                    end
                endcase
            end
        end
    end

endmodule
