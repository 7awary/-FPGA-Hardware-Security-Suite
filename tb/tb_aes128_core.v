`timescale 1ns / 1ps

module tb_aes128_core;

    // Clock & Reset
    reg          clk;
    reg          rst_n;

    // Core Inputs & Outputs
    reg  [127:0] key_in;
    reg  [127:0] block_in;
    reg          start;
    wire [127:0] block_out;
    wire         done;
    wire         busy;
    wire         err;

    integer cycle_count;
    integer err_count = 0;

    // Instantiate DUT (Device Under Test)
    aes128_core uut (
        .clk       (clk),
        .rst_n     (rst_n),
        .key_in    (key_in),
        .block_in  (block_in),
        .start     (start),
        .block_out (block_out),
        .done      (done),
        .busy      (busy),
        .err       (err)
    );

    // 100 MHz Clock Generation (10ns period)
    initial clk = 0;
    always #5 clk = ~clk;

    // Task to run a single block and verify output + exact 11-cycle latency
    task run_and_check;
        input [127:0] t_key;
        input [127:0] t_pt;
        input [127:0] expected_ct;
        input [255:0] test_name;
        begin
            @(negedge clk);
            key_in   = t_key;
            block_in = t_pt;
            start    = 1'b1;
            cycle_count = 0;

            @(posedge clk); // Cycle 0: start sampled
            cycle_count = cycle_count + 1;

            @(negedge clk);
            start = 1'b0;

            // Wait for done pulse
            while (!done) begin
                @(posedge clk);
                cycle_count = cycle_count + 1;
                if (cycle_count > 20) begin
                    $display("[FAIL] %s: Timeout waiting for done!", test_name);
                    err_count = err_count + 1;
                    disable run_and_check;
                end
            end

            // Verify results on the done cycle
            #1;
            if (block_out === expected_ct && cycle_count == 11 && busy == 1'b0) begin
                $display("[PASS] %s | Cycles: %0d | CT: %h", test_name, cycle_count, block_out);
            end else begin
                $display("[FAIL] %s | Cycles: %0d (Expected 11) | Busy: %b", test_name, cycle_count, busy);
                $display("       Got     : %h", block_out);
                $display("       Expected: %h", expected_ct);
                err_count = err_count + 1;
            end
        end
    endtask

    initial begin
        // Initialize Inputs
        rst_n    = 0;
        key_in   = 128'd0;
        block_in = 128'd0;
        start    = 0;

        // Apply Reset
        repeat (3) @(posedge clk);
        rst_n = 1;
        @(posedge clk);

        $display("==========================================================");
        $display("   Starting AES-128 Core Acceptance Test Suite");
        $display("==========================================================");

        // -----------------------------------------------------------------
        // TEST 1: NIST FIPS 197 Appendix B Official Vector
        // -----------------------------------------------------------------
        run_and_check(
            128'h2b7e1516_28aed2a6_abf71588_09cf4f3c,
            128'h3243f6a8_885a308d_313198a2_e0370734,
            128'h3925841d_02dc09fb_dc118597_196a0b32,
            "Test 1: NIST Appendix B"
        );

        // -----------------------------------------------------------------
        // TEST 2: NIST FIPS 197 Appendix C.1 Vector
        // -----------------------------------------------------------------
        run_and_check(
            128'h00010203_04050607_08090a0b_0c0d0e0f,
            128'h00112233_44556677_8899aabb_ccddeeff,
            128'h69c4e0d8_6a7b0430_d8cdb780_70b4c55a,
            "Test 2: NIST Appendix C.1"
        );

        // -----------------------------------------------------------------
        // TEST 3: All-Zero Key & Plaintext (GCM Hash Subkey H check)
        // -----------------------------------------------------------------
        run_and_check(
            128'h00000000_00000000_00000000_00000000,
            128'h00000000_00000000_00000000_00000000,
            128'h66e94bd4_ef8a2c3b_884cfa59_ca342b2e,
            "Test 3: All-Zero (GCM H)"
        );

        // -----------------------------------------------------------------
        // TEST 4: Back-to-Back Streaming (II = 11 Cycles, Zero Idle Gap)
        // -----------------------------------------------------------------
        $display("\n--- Running Test 4: Back-to-Back Blocks (II = 11) ---");
        @(negedge clk);
        key_in   = 128'h2b7e1516_28aed2a6_abf71588_09cf4f3c;
        block_in = 128'h3243f6a8_885a308d_313198a2_e0370734;
        start    = 1'b1;
        @(posedge clk);
        @(negedge clk);
        start    = 1'b0;

        // Wait until exact cycle when done == 1, then immediately pulse start
        wait (done == 1'b1);
        #1;
        if (block_out !== 128'h3925841d_02dc09fb_dc118597_196a0b32) begin
            $display("[FAIL] Test 4 Block 1 mismatch!");
            err_count = err_count + 1;
        end else begin
            $display("[PASS] Test 4 Block 1 valid on done cycle.");
        end

        // Assert new start on the exact same cycle done is high
        @(negedge clk);
        block_in = 128'h00000000_00000000_00000000_00000000;
        start    = 1'b1;
        @(posedge clk);
        @(negedge clk);
        start    = 1'b0;

        wait (done == 1'b1);
        #1;
        if (block_out === 128'h7df76b0c_1ab899b3_3e42f047_b91b546f && err == 1'b0) begin
            $display("[PASS] Test 4 Block 2 Back-to-Back valid! CT: %h", block_out);
        end else begin
            $display("[FAIL] Test 4 Block 2 failed! CT: %h, err: %b", block_out, err);
            err_count = err_count + 1;
        end

        // -----------------------------------------------------------------
        // TEST 5: Illegal start while busy (Error Reporting Check)
        // -----------------------------------------------------------------
        $display("\n--- Running Test 5: Illegal Start & Error Flag Check ---");
        @(negedge clk);
        key_in   = 128'h2b7e1516_28aed2a6_abf71588_09cf4f3c;
        block_in = 128'h3243f6a8_885a308d_313198a2_e0370734;
        start    = 1'b1;
        @(posedge clk);
        @(negedge clk);
        start    = 1'b0;

        // Wait 4 cycles into computation, then illegally pulse start
        repeat (4) @(posedge clk);
        @(negedge clk);
        block_in = 128'hffffffff_ffffffff_ffffffff_ffffffff; // Attempt to corrupt input
        start    = 1'b1;
        @(posedge clk);
        @(negedge clk);
        start    = 1'b0;
        #1;
        if (err === 1'b1) begin
            $display("[PASS] Test 5a: err flag asserted on illegal start.");
        end else begin
            $display("[FAIL] Test 5a: err flag did NOT assert!");
            err_count = err_count + 1;
        end

        // Verify original encryption still finishes cleanly without corruption
        wait (done == 1'b1);
        #1;
        if (block_out === 128'h3925841d_02dc09fb_dc118597_196a0b32) begin
            $display("[PASS] Test 5b: Active block protected and completed accurately.");
        end else begin
            $display("[FAIL] Test 5b: Active block corrupted! CT: %h", block_out);
            err_count = err_count + 1;
        end

        // -----------------------------------------------------------------
        // TEST 6: Mid-Operation Reset & Recovery
        // -----------------------------------------------------------------
        $display("\n--- Running Test 6: Mid-Operation Reset Recovery ---");
        @(negedge clk);
        start = 1'b1;
        @(posedge clk);
        @(negedge clk);
        start = 1'b0;

        repeat (5) @(posedge clk);
        @(negedge clk);
        rst_n = 0; // Assert reset mid-encryption
        @(posedge clk);
        #1;
        if (busy == 1'b0 && done == 1'b0) begin
            $display("[PASS] Test 6a: Core cleared immediately on synchronous reset.");
        end else begin
            $display("[FAIL] Test 6a: Core did not clear on reset!");
            err_count = err_count + 1;
        end

        @(negedge clk);
        rst_n = 1;
        // Run normal encryption immediately after reset recovery
        run_and_check(
            128'h2b7e1516_28aed2a6_abf71588_09cf4f3c,
            128'h3243f6a8_885a308d_313198a2_e0370734,
            128'h3925841d_02dc09fb_dc118597_196a0b32,
            "Test 6b: Post-Reset Encryption"
        );

        // -----------------------------------------------------------------
        // Summary
        // -----------------------------------------------------------------
        #20;
        $display("\n==========================================================");
        if (err_count == 0)
            $display("   ALL ACCEPTANCE TESTS PASSED (0 ERRORS)!");
        else
            $display("   TESTBENCH COMPLETED WITH %0d ERROR(S).", err_count);
        $display("==========================================================");
        $finish;
    end

endmodule
