`timescale 1ns / 1ps

module tb_aes128_core_ext;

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
            key_in      = t_key;
            block_in    = t_pt;
            start       = 1'b1;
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
        $display("   Starting Extended AES-128 Core Test Suite");
        $display("==========================================================");

        // -----------------------------------------------------------------
        // TEST 1: Key Change Between Consecutive Blocks
        // -----------------------------------------------------------------
        run_and_check(
            128'h2b7e1516_28aed2a6_abf71588_09cf4f3c,
            128'h3243f6a8_885a308d_313198a2_e0370734,
            128'h3925841d_02dc09fb_dc118597_196a0b32,
            "Test 1a: Key A (NIST App B)"
        );
        run_and_check(
            128'h00010203_04050607_08090a0b_0c0d0e0f,
            128'h00112233_44556677_8899aabb_ccddeeff,
            128'h69c4e0d8_6a7b0430_d8cdb780_70b4c55a,
            "Test 1b: Key B (NIST App C.1)"
        );

        // -----------------------------------------------------------------
        // TEST 2: Back-to-Back Streaming WITH Simultaneous Key Switch (II = 11)
        // -----------------------------------------------------------------
        $display("\n--- Running Test 2: Back-to-Back Blocks with Key Switch ---");
        @(negedge clk);
        key_in   = 128'h2b7e1516_28aed2a6_abf71588_09cf4f3c;
        block_in = 128'h3243f6a8_885a308d_313198a2_e0370734;
        start    = 1'b1;
        @(posedge clk);
        @(negedge clk);
        start    = 1'b0;

        wait (done == 1'b1);
        #1;
        if (block_out !== 128'h3925841d_02dc09fb_dc118597_196a0b32) begin
            $display("[FAIL] Test 2 Block 1 mismatch!");
            err_count = err_count + 1;
        end else begin
            $display("[PASS] Test 2 Block 1 (Key A) valid on done cycle.");
        end

        // Switch BOTH key_in and block_in on the exact done cycle
        @(negedge clk);
        key_in   = 128'h00010203_04050607_08090a0b_0c0d0e0f;
        block_in = 128'h00112233_44556677_8899aabb_ccddeeff;
        start    = 1'b1;
        @(posedge clk);
        @(negedge clk);
        start    = 1'b0;

        wait (done == 1'b1);
        #1;
        if (block_out === 128'h69c4e0d8_6a7b0430_d8cdb780_70b4c55a && err == 1'b0) begin
            $display("[PASS] Test 2 Block 2 Back-to-Back Key Switch valid! CT: %h", block_out);
        end else begin
            $display("[FAIL] Test 2 Block 2 failed! CT: %h, err: %b", block_out, err);
            err_count = err_count + 1;
        end

        // -----------------------------------------------------------------
        // TEST 3: Key Stability Check (Changing key_in mid-operation must NOT corrupt active block)
        // -----------------------------------------------------------------
        $display("\n--- Running Test 3: Mid-Operation Key Isolation Check ---");
        @(negedge clk);
        key_in   = 128'h2b7e1516_28aed2a6_abf71588_09cf4f3c;
        block_in = 128'h3243f6a8_885a308d_313198a2_e0370734;
        start    = 1'b1;
        @(posedge clk);
        @(negedge clk);
        start    = 1'b0;

        repeat (3) @(posedge clk);
        @(negedge clk);
        key_in   = 128'hffffffff_ffffffff_ffffffff_ffffffff; // Change external key while busy

        wait (done == 1'b1);
        #1;
        if (block_out === 128'h3925841d_02dc09fb_dc118597_196a0b32 && err == 1'b0) begin
            $display("[PASS] Test 3: Internal key_reg isolated from external key_in changes.");
        end else begin
            $display("[FAIL] Test 3: Active encryption affected by external key_in change! CT: %h", block_out);
            err_count = err_count + 1;
        end

        // -----------------------------------------------------------------
        // Summary
        // -----------------------------------------------------------------
        #20;
        $display("\n==========================================================");
        if (err_count == 0)
            $display("   ALL EXTENDED TESTS PASSED (0 ERRORS)!");
        else
            $display("   EXTENDED TESTBENCH COMPLETED WITH %0d ERROR(S).", err_count);
        $display("==========================================================");
        $finish;
    end

endmodule