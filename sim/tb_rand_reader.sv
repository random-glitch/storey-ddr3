// iverilog -g2012 -o /tmp/tb sim/tb_rand_reader.sv ip_cores/rand_reader/rand_reader.sv && vvp /tmp/tb
`timescale 1ns/1ps
module tb;
    reg clk = 0, reset = 1;
    always #2.5 clk = ~clk;

    reg  [3:0]  csr_address = 0; reg csr_read = 0, csr_write = 0; reg [31:0] csr_writedata = 0;
    wire [31:0] csr_readdata;
    wire [31:0] m_address; wire [6:0] m_burstcount; wire m_read;
    reg  m_waitrequest = 0; reg [511:0] m_readdata = 0; reg m_readdatavalid = 0;

    rand_reader dut(.*);

    // ---- slave model: random waitrequest, FIFO of bursts, random latency + gaps
    integer q_n = 0, q_head = 0, q_tail = 0;
    reg [31:0] q_addr [0:1023]; reg [6:0] q_len [0:1023]; integer q_ready [0:1023];
    integer now = 0, beat = 0, errors = 0, max_inflight = 0, total_beats = 0;
    reg [31:0] model_xor = 0;
    reg [31:0] held_addr; reg held = 0;
    reg [31:0] cur_mask; integer cur_maxout;

    function [511:0] data_for(input [31:0] a, input integer b);
        integer i; begin
            for (i = 0; i < 16; i = i + 1) data_for[32*i +: 32] = a * 32'h9e3779b9 + b * 7 + i;
        end
    endfunction

    function [31:0] fold(input [511:0] d);
        integer i; begin fold = 0; for (i = 0; i < 16; i = i + 1) fold = fold ^ d[32*i +: 32]; end
    endfunction

    always @(posedge clk) begin
        now <= now + 1;
        // check address stability while held off
        if (held && m_read && m_address !== held_addr) begin
            $display("ERROR %0d: address changed under waitrequest", now); errors = errors + 1;
        end
        if (m_read && m_waitrequest) begin held <= 1; held_addr <= m_address; end else held <= 0;
        if (m_read && !m_waitrequest) begin
            if (m_address[5:0] != 0 || (m_address[31:6] & ~cur_mask[25:0]) != 0) begin
                $display("ERROR %0d: bad address %h", now, m_address); errors = errors + 1;
            end
            q_addr[q_tail % 1024] = m_address; q_len[q_tail % 1024] = m_burstcount;
            q_ready[q_tail % 1024] = now + 8 + ($urandom % 20);
            q_tail = q_tail + 1;
            if (q_tail - q_head > max_inflight) max_inflight = q_tail - q_head;
        end
        m_waitrequest <= ($urandom % 100) < 30;
        // return data
        m_readdatavalid <= 0;
        if (q_tail != q_head && q_ready[q_head % 1024] <= now && ($urandom % 100) < 80) begin
            m_readdatavalid <= 1;
            m_readdata <= data_for(q_addr[q_head % 1024], beat);
            model_xor = model_xor ^ fold(data_for(q_addr[q_head % 1024], beat));
            total_beats = total_beats + 1;
            if (beat == q_len[q_head % 1024] - 1) begin beat = 0; q_head = q_head + 1; end
            else beat = beat + 1;
        end
    end

    task csr_wr(input [3:0] a, input [31:0] d);
        begin @(negedge clk); csr_address = a; csr_writedata = d; csr_write = 1;
              @(negedge clk); csr_write = 0; end
    endtask
    task csr_rd(input [3:0] a, output [31:0] d);
        begin @(negedge clk); csr_address = a; csr_read = 1;
              @(negedge clk); csr_read = 0; d = csr_readdata; end
    endtask

    task run(input [31:0] count, input [31:0] burst, input [31:0] mask, input [31:0] maxout);
        reg [31:0] st, beats, x, cyc, id; integer t0, mo;
        begin
            cur_mask = mask; mo = (maxout == 0) ? 256 : maxout; cur_maxout = mo;
            max_inflight = 0; model_xor = 0; total_beats = 0;
            csr_wr(3, count); csr_wr(4, burst); csr_wr(5, mask); csr_wr(6, 32'h1234567); csr_wr(7, maxout);
            csr_wr(1, 1);
            t0 = now; st = 1;
            while (st[0]) begin csr_rd(2, st); if (now - t0 > 2000000) begin $display("ERROR timeout"); errors = errors + 1; st = 0; end end
            repeat (4) @(posedge clk);
            csr_rd(10, beats); csr_rd(11, x); csr_rd(8, cyc); csr_rd(0, id);
            if (!st[1]) begin $display("ERROR done not set"); errors = errors + 1; end
            if (beats != count * burst || total_beats != count * burst) begin
                $display("ERROR beats dut=%0d model=%0d want=%0d", beats, total_beats, count * burst); errors = errors + 1; end
            if (x != model_xor) begin $display("ERROR xor %h vs %h", x, model_xor); errors = errors + 1; end
            if (max_inflight > mo) begin $display("ERROR inflight %0d > maxout %0d", max_inflight, mo); errors = errors + 1; end
            if (id != 32'h52414e44) begin $display("ERROR id %h", id); errors = errors + 1; end
            $display("count=%0d burst=%0d maxout=%0d: beats=%0d cycles=%0d max_inflight=%0d", count, burst, maxout, beats, cyc, max_inflight);
        end
    endtask

    initial begin
        repeat (5) @(posedge clk); reset = 0;
        run(1000, 3, 32'h03ffffff, 0);
        run(500, 1, 32'h03fffffc, 1);
        run(300, 64, 32'h000000c0, 4);
        run(2000, 4, 32'h03fffffc, 16);
        run(1, 1, 32'h03ffffff, 1);
        run(0, 1, 32'h03ffffff, 1);
        if (errors == 0) $display("PASS"); else $display("FAIL: %0d errors", errors);
        $finish;
    end
endmodule
