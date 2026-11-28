`timescale 1ns/1ps

//==============================================================================
// Testbench   : tb_ps2_receiver
// Project     : PS/2 Keyboard Receiver (RTL Rush 2026)
// Description : Self-checking SystemVerilog testbench for ps2_receiver.
//               Generates realistic asynchronous 11-bit PS/2 frames with odd
//               parity and verifies:
//                 - Test 1: Normal key press & release sequence (1C, F0, 1C)
//                 - Test 2: Bad-parity frame followed immediately by valid key
//                 - Test 3: Bad start-bit & bad stop-bit rejection + recovery
//                 - Test 4: Pending prefix clearing (E0 and F0) after frame error
//                 - Test 5: Bonus E0-prefixed arrow keys (Up, Down, Left, Right)
//                 - Test 6: Consecutive mixed normal/extended press & release
//                 - Test 7: Single-cycle pulse width & protocol invariants
//==============================================================================

module tb_ps2_receiver;

    //--------------------------------------------------------------------------
    // Timing Parameters
    //--------------------------------------------------------------------------
    localparam int CLK_PERIOD      = 20;   // 50 MHz system clock (20 ns period)
    localparam int PS2_HALF_PERIOD = 400;  // 1.25 MHz accelerated PS/2 clock (40 sys clks/bit)
    localparam int ASYNC_OFFSET    = 7;    // Non-multiple of CLK_PERIOD to test CDC synchronizer
    localparam int INTER_FRAME_GAP = 1000; // Idle gap between frames (ns)

    //--------------------------------------------------------------------------
    // DUT Signals
    //--------------------------------------------------------------------------
    logic       clk;
    logic       rst;
    logic       ps2_clk;
    logic       ps2_data;

    logic [7:0] scan_code;
    logic       key_release;
    logic       key_extended;
    logic       event_valid;
    logic       error;

    //--------------------------------------------------------------------------
    // DUT Instantiation
    //--------------------------------------------------------------------------
    ps2_receiver dut (
        .clk          (clk),
        .rst          (rst),
        .ps2_clk      (ps2_clk),
        .ps2_data     (ps2_data),
        .scan_code    (scan_code),
        .key_release  (key_release),
        .key_extended (key_extended),
        .event_valid  (event_valid),
        .error        (error)
    );

    //--------------------------------------------------------------------------
    // System Clock Generation (50 MHz)
    //--------------------------------------------------------------------------
    initial clk = 1'b0;
    always #(CLK_PERIOD / 2) clk = ~clk;

    //--------------------------------------------------------------------------
    // VCD Waveform Dumping & Time Formatting
    //--------------------------------------------------------------------------
    initial begin
        $timeformat(-9, 0, " ns", 8);
        $dumpfile("waves/ps2_receiver.vcd");
        $dumpvars(0, tb_ps2_receiver);
    end

    //--------------------------------------------------------------------------
    // Scoreboard, Event Capture & Protocol Invariant Monitor
    //--------------------------------------------------------------------------
    int pass_count = 0;
    int fail_count = 0;

    // Recorded key events buffer
    localparam int MAX_EVENTS = 64;
    logic [7:0] captured_code [0:MAX_EVENTS-1];
    logic       captured_rel  [0:MAX_EVENTS-1];
    logic       captured_ext  [0:MAX_EVENTS-1];
    int         total_events  = 0;
    int         total_errors  = 0;

    // Single-cycle pulse & mutual-exclusion protocol checks
    logic prev_event_valid = 1'b0;
    logic prev_error       = 1'b0;
    int   pulse_violations = 0;
    int   mutex_violations = 0;

    always @(posedge clk) begin
        if (rst) begin
            prev_event_valid <= 1'b0;
            prev_error       <= 1'b0;
        end else begin
            // Check single-cycle pulse width for event_valid
            if (event_valid && prev_event_valid) begin
                $display("[ERROR] @%0t: event_valid stayed HIGH for >1 clock cycle!", $time);
                pulse_violations++;
            end

            // Check single-cycle pulse width for error
            if (error && prev_error) begin
                $display("[ERROR] @%0t: error stayed HIGH for >1 clock cycle!", $time);
                pulse_violations++;
            end

            // Check mutual exclusion between event_valid and error
            if (event_valid && error) begin
                $display("[ERROR] @%0t: event_valid and error asserted simultaneously!", $time);
                mutex_violations++;
            end

            // Capture completed key event
            if (event_valid) begin
                if (total_events < MAX_EVENTS) begin
                    captured_code[total_events] = scan_code;
                    captured_rel[total_events]  = key_release;
                    captured_ext[total_events]  = key_extended;
                end
                $display("  [EVENT #%0d] @%0t: scan_code=0x%02h | key_release=%0b | key_extended=%0b",
                         total_events + 1, $time, scan_code, key_release, key_extended);
                total_events++;
            end

            // Capture frame error pulse
            if (error) begin
                $display("  [ERROR_PULSE #%0d] @%0t: frame error detected",
                         total_errors + 1, $time);
                total_errors++;
            end

            prev_event_valid <= event_valid;
            prev_error       <= error;
        end
    end

    //--------------------------------------------------------------------------
    // Helper Tasks
    //--------------------------------------------------------------------------

    // Apply synchronous reset while PS/2 lines idle high
    task automatic apply_reset(input int cycles);
        begin
            ps2_clk  = 1'b1;
            ps2_data = 1'b1;
            rst      = 1'b1;
            repeat (cycles) @(posedge clk);
            @(negedge clk);
            rst = 1'b0;
            repeat (4) @(posedge clk);
        end
    endtask

    // Transmit one 11-bit PS/2 serial frame (LSB first, odd parity)
    // Optional fault injection flags: bad_start, bad_parity, bad_stop
    task automatic send_ps2_frame(
        input logic [7:0] data_val,
        input logic       bad_start  = 1'b0,
        input logic       bad_parity = 1'b0,
        input logic       bad_stop   = 1'b0
    );
        logic        start_bit;
        logic        parity_bit;
        logic        stop_bit;
        logic [10:0] frame;
        int          i;
        begin
            start_bit  = bad_start  ? 1'b1 : 1'b0;
            // Odd parity: total 1s across data_val[7:0] and parity_bit is odd
            parity_bit = bad_parity ? (^data_val) : (~(^data_val));
            stop_bit   = bad_stop   ? 1'b0 : 1'b1;

            // Frame bit order: [0]=start, [8:1]=data LSB-first, [9]=parity, [10]=stop
            frame = {stop_bit, parity_bit, data_val, start_bit};

            // Introduce asynchronous phase offset relative to system clock
            #(ASYNC_OFFSET);

            for (i = 0; i < 11; i++) begin
                // Update data while PS/2 clock is high (satisfies PS/2 setup time)
                ps2_clk  = 1'b1;
                ps2_data = frame[i];
                #(PS2_HALF_PERIOD / 2);

                // Falling edge of PS/2 clock: receiver samples bit here
                ps2_clk  = 1'b0;
                #(PS2_HALF_PERIOD);

                // Rising edge of PS/2 clock
                ps2_clk  = 1'b1;
                #(PS2_HALF_PERIOD / 2);
            end

            // Return PS/2 bus to idle high state
            ps2_data = 1'b1;
            ps2_clk  = 1'b1;
            #(INTER_FRAME_GAP);
        end
    endtask

    // Check assertion helper
    task automatic check_cond(input logic cond, input string msg);
        begin
            if (cond) begin
                $display("  [PASS] %s", msg);
                pass_count++;
            end else begin
                $display("  [FAIL] %s", msg);
                fail_count++;
            end
        end
    endtask

    // Verify a recorded event at index idx
    task automatic check_event(
        input int         idx,
        input logic [7:0] exp_code,
        input logic       exp_rel,
        input logic       exp_ext,
        input string      label
    );
        logic match;
        begin
            match = (idx < total_events) &&
                    (captured_code[idx] === exp_code) &&
                    (captured_rel[idx]  === exp_rel)  &&
                    (captured_ext[idx]  === exp_ext);
            if (match) begin
                $display("  [PASS] %s -> code=0x%02h rel=%0b ext=%0b",
                         label, captured_code[idx], captured_rel[idx], captured_ext[idx]);
                pass_count++;
            end else begin
                $display("  [FAIL] %s -> expected (code=0x%02h rel=%0b ext=%0b), got (code=0x%02h rel=%0b ext=%0b, total_events=%0d)",
                         label, exp_code, exp_rel, exp_ext,
                         captured_code[idx], captured_rel[idx], captured_ext[idx], total_events);
                fail_count++;
            end
        end
    endtask

    //--------------------------------------------------------------------------
    // Main Test Sequence
    //--------------------------------------------------------------------------
    int ev_start;
    int err_start;

    initial begin
        $display("======================================================================");
        $display("  PS/2 KEYBOARD RECEIVER - SELF-CHECKING VERIFICATION (RTL RUSH 2026) ");
        $display("======================================================================");

        // Initialize and reset
        apply_reset(5);

        //----------------------------------------------------------------------
        // TEST 1: Normal Key Press & Release Sequence (1C, F0, 1C)
        //----------------------------------------------------------------------
        $display("\n--- TEST 1: Normal Key Press & Release Sequence (1C, F0, 1C) ---");
        ev_start  = total_events;
        err_start = total_errors;

        send_ps2_frame(8'h1C); // Press 'A'
        send_ps2_frame(8'hF0); // Break prefix (must not generate an event)
        check_cond((total_events - ev_start) == 1,
                   "F0 prefix alone did not generate a key event");
        send_ps2_frame(8'h1C); // Release 'A'

        check_cond((total_events - ev_start) == 2,
                   "Sequence 1C, F0, 1C generated exactly 2 key events");
        check_cond((total_errors - err_start) == 0,
                   "Zero errors during valid 1C, F0, 1C sequence");
        check_event(ev_start + 0, 8'h1C, 1'b0, 1'b0, "Event 1: Normal Press 1C ('A')");
        check_event(ev_start + 1, 8'h1C, 1'b1, 1'b0, "Event 2: Normal Release 1C ('A')");

        //----------------------------------------------------------------------
        // TEST 2: Bad-Parity Frame Followed Immediately by Valid Key Press
        //----------------------------------------------------------------------
        $display("\n--- TEST 2: Bad-Parity Frame + Immediate Recovery Without Reset ---");
        ev_start  = total_events;
        err_start = total_errors;

        // Inject damaged frame with inverted parity
        send_ps2_frame(8'h1C, 1'b0, 1'b1, 1'b0);
        check_cond((total_errors - err_start) == 1,
                   "Exactly 1 error pulse asserted for bad-parity frame");
        check_cond((total_events - ev_start) == 0,
                   "No key event generated for bad-parity frame");

        // Immediately send valid key press (0x23 = 'D') without resetting receiver
        send_ps2_frame(8'h23);
        check_cond((total_events - ev_start) == 1,
                   "Next valid key decoded cleanly without reset");
        check_cond((total_errors - err_start) == 1,
                   "No spurious error pulse on subsequent valid key");
        check_event(ev_start + 0, 8'h23, 1'b0, 1'b0, "Recovered Normal Press 23 ('D')");

        //----------------------------------------------------------------------
        // TEST 3: Bad Start Bit and Bad Stop Bit Rejection + Recovery
        //----------------------------------------------------------------------
        $display("\n--- TEST 3: Bad Start Bit & Bad Stop Bit Rejection + Recovery ---");
        ev_start  = total_events;
        err_start = total_errors;

        // Bad start bit (start = 1)
        send_ps2_frame(8'h32, 1'b1, 1'b0, 1'b0);
        check_cond((total_errors - err_start) == 1,
                   "Bad start-bit frame generated 1 error pulse");
        check_cond((total_events - ev_start) == 0,
                   "Bad start-bit frame discarded with 0 key events");

        // Bad stop bit (stop = 0)
        send_ps2_frame(8'h32, 1'b0, 1'b0, 1'b1);
        check_cond((total_errors - err_start) == 2,
                   "Bad stop-bit frame generated 1 error pulse");
        check_cond((total_events - ev_start) == 0,
                   "Bad stop-bit frame discarded with 0 key events");

        // Recover with valid key press (0x1B = 'S')
        send_ps2_frame(8'h1B);
        check_cond((total_events - ev_start) == 1,
                   "Valid key decoded cleanly after start/stop errors");
        check_event(ev_start + 0, 8'h1B, 1'b0, 1'b0, "Recovered Normal Press 1B ('S')");

        //----------------------------------------------------------------------
        // TEST 4: Pending Prefix State Cleared After Frame Error
        //----------------------------------------------------------------------
        $display("\n--- TEST 4: Pending Prefix (E0 & F0) Cleared After Frame Error ---");
        ev_start  = total_events;
        err_start = total_errors;

        // Send E0 prefix, then bad-parity frame, then normal key 0x1C
        send_ps2_frame(8'hE0);
        check_cond((total_events - ev_start) == 0,
                   "E0 prefix alone did not generate a key event");
        send_ps2_frame(8'h75, 1'b0, 1'b1, 1'b0); // bad parity
        check_cond((total_errors - err_start) == 1,
                   "Frame error after E0 asserted 1 error pulse");
        send_ps2_frame(8'h1C);
        check_event(ev_start + 0, 8'h1C, 1'b0, 1'b0,
                    "Pending E0 cleared on error (1C decoded as non-extended press)");

        // Send F0 prefix, then bad-stop frame, then normal key 0x1C
        send_ps2_frame(8'hF0);
        send_ps2_frame(8'h1C, 1'b0, 1'b0, 1'b1); // bad stop bit
        check_cond((total_errors - err_start) == 2,
                   "Frame error after F0 asserted 1 error pulse");
        send_ps2_frame(8'h1C);
        check_event(ev_start + 1, 8'h1C, 1'b0, 1'b0,
                    "Pending F0 cleared on error (1C decoded as press, not release)");

        //----------------------------------------------------------------------
        // TEST 5: Bonus - E0-Prefixed Arrow Keys (Up, Down, Left, Right)
        //----------------------------------------------------------------------
        $display("\n--- TEST 5: Bonus - Extended Arrow Keys (Up, Down, Left, Right) ---");
        ev_start  = total_events;
        err_start = total_errors;

        // Up Arrow: Press (E0 75), Release (E0 F0 75)
        send_ps2_frame(8'hE0);
        send_ps2_frame(8'h75);
        send_ps2_frame(8'hE0);
        send_ps2_frame(8'hF0);
        send_ps2_frame(8'h75);

        // Down Arrow: Press (E0 72), Release (E0 F0 72)
        send_ps2_frame(8'hE0);
        send_ps2_frame(8'h72);
        send_ps2_frame(8'hE0);
        send_ps2_frame(8'hF0);
        send_ps2_frame(8'h72);

        // Left Arrow: Press (E0 6B), Release (E0 F0 6B)
        send_ps2_frame(8'hE0);
        send_ps2_frame(8'h6B);
        send_ps2_frame(8'hE0);
        send_ps2_frame(8'hF0);
        send_ps2_frame(8'h6B);

        // Right Arrow: Press (E0 74), Release (E0 F0 74)
        send_ps2_frame(8'hE0);
        send_ps2_frame(8'h74);
        send_ps2_frame(8'hE0);
        send_ps2_frame(8'hF0);
        send_ps2_frame(8'h74);

        check_cond((total_events - ev_start) == 8,
                   "All 4 arrow keys press+release generated exactly 8 key events");
        check_cond((total_errors - err_start) == 0,
                   "Zero errors during arrow key sequences");

        check_event(ev_start + 0, 8'h75, 1'b0, 1'b1, "Up Arrow Press     (E0 75)");
        check_event(ev_start + 1, 8'h75, 1'b1, 1'b1, "Up Arrow Release   (E0 F0 75)");
        check_event(ev_start + 2, 8'h72, 1'b0, 1'b1, "Down Arrow Press   (E0 72)");
        check_event(ev_start + 3, 8'h72, 1'b1, 1'b1, "Down Arrow Release (E0 F0 72)");
        check_event(ev_start + 4, 8'h6B, 1'b0, 1'b1, "Left Arrow Press   (E0 6B)");
        check_event(ev_start + 5, 8'h6B, 1'b1, 1'b1, "Left Arrow Release (E0 F0 6B)");
        check_event(ev_start + 6, 8'h74, 1'b0, 1'b1, "Right Arrow Press  (E0 74)");
        check_event(ev_start + 7, 8'h74, 1'b1, 1'b1, "Right Arrow Release(E0 F0 74)");

        //----------------------------------------------------------------------
        // TEST 6: Consecutive Mixed Normal & Extended Key Sequences
        //----------------------------------------------------------------------
        $display("\n--- TEST 6: Consecutive Mixed Normal & Extended Sequences ---");
        ev_start  = total_events;
        err_start = total_errors;

        send_ps2_frame(8'h1D); // Press 'W'
        send_ps2_frame(8'hE0);
        send_ps2_frame(8'h75); // Press Up Arrow
        send_ps2_frame(8'hF0);
        send_ps2_frame(8'h1D); // Release 'W'
        send_ps2_frame(8'hE0);
        send_ps2_frame(8'hF0);
        send_ps2_frame(8'h75); // Release Up Arrow
        send_ps2_frame(8'h15); // Press 'Q'

        check_cond((total_events - ev_start) == 5,
                   "Mixed sequence generated exactly 5 key events");
        check_cond((total_errors - err_start) == 0,
                   "Zero errors during mixed sequence");

        check_event(ev_start + 0, 8'h1D, 1'b0, 1'b0, "Mixed #1: Press 'W' (1D)");
        check_event(ev_start + 1, 8'h75, 1'b0, 1'b1, "Mixed #2: Press Up  (E0 75)");
        check_event(ev_start + 2, 8'h1D, 1'b1, 1'b0, "Mixed #3: Release 'W' (F0 1D)");
        check_event(ev_start + 3, 8'h75, 1'b1, 1'b1, "Mixed #4: Release Up (E0 F0 75)");
        check_event(ev_start + 4, 8'h15, 1'b0, 1'b0, "Mixed #5: Press 'Q' (15)");

        //----------------------------------------------------------------------
        // TEST 7: Pulse-Width & Mutual-Exclusion Protocol Invariants
        //----------------------------------------------------------------------
        $display("\n--- TEST 7: Pulse-Width & Mutual-Exclusion Protocol Invariants ---");
        check_cond(pulse_violations == 0,
                   "All event_valid and error pulses were strictly 1 clock cycle wide");
        check_cond(mutex_violations == 0,
                   "event_valid and error were never asserted simultaneously");

        //----------------------------------------------------------------------
        // Final Summary
        //----------------------------------------------------------------------
        repeat (10) @(posedge clk);
        $display("\n======================================================================");
        $display("  SIMULATION SUMMARY");
        $display("  Total Checks Passed : %0d", pass_count);
        $display("  Total Checks Failed : %0d", fail_count);
        $display("  Total Key Events    : %0d", total_events);
        $display("  Total Error Pulses  : %0d", total_errors);
        if (fail_count == 0) begin
            $display("  OVERALL RESULT      : PASS");
        end else begin
            $display("  OVERALL RESULT      : FAIL");
        end
        $display("======================================================================");

        if (fail_count != 0) begin
            $fatal(1, "One or more verification checks failed!");
        end
        $finish;
    end

endmodule
