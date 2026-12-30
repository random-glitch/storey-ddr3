// Storey Peak DDR3 speed test top: DDR3 EMIF + MemChecker, driven over JTAG
// (System Console, jtag_master). LEDs: 7 = 125 MHz heartbeat, 6 = init done,
// 5 = cal success, 4 = cal fail. The same three bits read over JTAG at
// 0x80001000 (bit0 init done, bit1 cal success, bit2 cal fail), with the die temperature:
// bits 10:3 the last on-chip sensor code (deg C = code - 128), bits 18:11 a count of samples.
`default_nettype none
module ddr3_test_top (
    input  wire         CLK_125M,
    output wire [15:0]  memory_mem_a,
    output wire [ 2:0]  memory_mem_ba,
    output wire [ 0:0]  memory_mem_ck,
    output wire [ 0:0]  memory_mem_ck_n,
    output wire [ 0:0]  memory_mem_cke,
    output wire [ 0:0]  memory_mem_cs_n,
    output wire [ 8:0]  memory_mem_dm,
    output wire [ 0:0]  memory_mem_ras_n,
    output wire [ 0:0]  memory_mem_cas_n,
    output wire [ 0:0]  memory_mem_we_n,
    output wire         memory_mem_reset_n,
    inout  wire [71:0]  memory_mem_dq,
    inout  wire [ 8:0]  memory_mem_dqs,
    inout  wire [ 8:0]  memory_mem_dqs_n,
    output wire [ 0:0]  memory_mem_odt,
    input  wire         oct_rzqin,
    output wire [ 7:0]  LEDS
);
    logic [27:0] cntr = '0;
    always_ff @(posedge CLK_125M) cntr <= cntr + 1'd1;

    wire init_done, cal_success, cal_fail;

    // Die temperature (Stratix V TSD, clock <= 1 MHz): 125 MHz / 128. Each conversion ends
    // with tsdcaldone; one clr cycle starts the next.
    wire       tsd_clk = cntr[6];
    wire [7:0] tsd_code;
    wire       tsd_done;
    logic       tsd_clr = 1'b1;
    logic [7:0] tsd_last = '0, tsd_n = '0;
    always_ff @(posedge tsd_clk) begin
        tsd_clr <= 1'b0;
        if (tsd_done && !tsd_clr) begin
            tsd_last <= tsd_code;
            tsd_n    <= tsd_n + 1'd1;
            tsd_clr  <= 1'b1;
        end
    end
    stratixv_tsdblock #(.clock_divider_enable("false")) tsd (
        .ce(1'b1), .clk(tsd_clk), .clr(tsd_clr), .tsdcaldone(tsd_done), .tsdcalo(tsd_code));
    assign LEDS = {cntr[26], init_done, cal_success, cal_fail, 4'b0000};

    system inst_system (
        .clk_clk                           (CLK_125M),
        .reset_reset_n                     (1'b1),
        .cal_status_export                 ({tsd_n, tsd_last, cal_fail, cal_success, init_done}),
        .ddr3_mem_status_local_init_done   (init_done),
        .ddr3_mem_status_local_cal_success (cal_success),
        .ddr3_mem_status_local_cal_fail    (cal_fail),
        .memory_mem_a       (memory_mem_a),
        .memory_mem_ba      (memory_mem_ba),
        .memory_mem_ck      (memory_mem_ck),
        .memory_mem_ck_n    (memory_mem_ck_n),
        .memory_mem_cke     (memory_mem_cke),
        .memory_mem_cs_n    (memory_mem_cs_n),
        .memory_mem_dm      (memory_mem_dm),
        .memory_mem_ras_n   (memory_mem_ras_n),
        .memory_mem_cas_n   (memory_mem_cas_n),
        .memory_mem_we_n    (memory_mem_we_n),
        .memory_mem_reset_n (memory_mem_reset_n),
        .memory_mem_dq      (memory_mem_dq),
        .memory_mem_dqs     (memory_mem_dqs),
        .memory_mem_dqs_n   (memory_mem_dqs_n),
        .memory_mem_odt     (memory_mem_odt),
        .oct_rzqin          (oct_rzqin)
    );
endmodule
`default_nettype wire
