// Random-address read engine for the DDR3 EMIF Avalon port.
// Issues COUNT read bursts of BURST beats (64 B each) at xorshift32-random beat
// addresses, keeps at most MAXOUT bursts in flight, and counts AFI cycles from
// start to the last beat. MAXOUT=1 gives round-trip latency; a large MAXOUT gives
// random-access throughput. Models the LM's expert fetches (a few beats each,
// scattered over 4 GiB).
//
// CSR (32-bit words, byte offset = 4 * index):
//   0 ID      0x52414e44 "RAND"         7 MAXOUT  bursts in flight, 0 = 256
//   1 CTRL    write bit0 = start          8 CYC_LO  cycles start..last beat
//   2 STATUS  bit0 busy, bit1 done        9 CYC_HI
//   3 COUNT   bursts to issue            10 BEATS   beats received
//   4 BURST   beats per burst (1..64)    11 XOR     fold of all read data
//   5 MASK    beat-index mask            12 MAXLAT  worst burst latency (cycles,
//   6 SEED    xorshift seed (0 -> 1)                MAXOUT=1 runs only)
// Address of a burst = (rnd & MASK) * 64 bytes. Clear MASK's low bits to align.
module rand_reader (
    input  wire         clk,
    input  wire         reset,
    // CSR slave, readLatency 1
    input  wire [3:0]   csr_address,
    input  wire         csr_read,
    input  wire         csr_write,
    input  wire [31:0]  csr_writedata,
    output reg  [31:0]  csr_readdata,
    // Avalon-MM read master, byte addresses, bursts in words
    output reg  [31:0]  m_address,
    output reg  [6:0]   m_burstcount,
    output reg          m_read,
    input  wire         m_waitrequest,
    input  wire [511:0] m_readdata,
    input  wire         m_readdatavalid
);
    localparam [31:0] ID = 32'h52414e44;

    reg  [31:0] count, mask, seed, beats, xacc, maxlat, lat;
    reg  [6:0]  burst;
    reg  [8:0]  maxout;
    reg  [31:0] issued, bdone, rnd;
    reg  [8:0]  outstanding;
    reg  [6:0]  beat;
    reg  [63:0] cycles;
    reg         busy, done;

    function [31:0] xs(input [31:0] x);
        reg [31:0] y;
        begin
            y = x ^ (x << 13);
            y = y ^ (y >> 17);
            xs = y ^ (y << 5);
        end
    endfunction

    function [31:0] fold(input [511:0] d);
        integer i;
        begin
            fold = 32'h0;
            for (i = 0; i < 16; i = i + 1) fold = fold ^ d[32*i +: 32];
        end
    endfunction

    wire        accept    = m_read & ~m_waitrequest;
    wire        burst_end = m_readdatavalid && (beat == burst - 7'd1);
    wire [8:0]  out_next  = outstanding + {8'd0, accept} - {8'd0, burst_end};
    wire [31:0] iss_next  = issued + {31'd0, accept};
    wire [31:0] bd_next   = bdone + {31'd0, burst_end};
    wire [31:0] rnd_next  = accept ? xs(rnd) : rnd;
    wire        start     = csr_write && csr_address == 4'd1 && csr_writedata[0] && !busy;

    always @(posedge clk) begin
        if (reset) begin
            busy <= 1'b0; done <= 1'b0; m_read <= 1'b0;
            count <= 32'd0; burst <= 7'd1; mask <= 32'h03ffffff; seed <= 32'h1;
            maxout <= 9'd256; issued <= 32'd0; bdone <= 32'd0; outstanding <= 9'd0;
            beat <= 7'd0; beats <= 32'd0; cycles <= 64'd0; xacc <= 32'd0;
            rnd <= 32'h1; maxlat <= 32'd0; lat <= 32'd0;
            m_address <= 32'd0; m_burstcount <= 7'd1;
        end else begin
            // CSR writes (configuration ignored while running)
            if (csr_write && !busy) case (csr_address)
                4'd3: count  <= csr_writedata;
                4'd4: burst  <= (csr_writedata[6:0] == 7'd0 || csr_writedata > 32'd64) ? 7'd64 : csr_writedata[6:0];
                4'd5: mask   <= csr_writedata;
                4'd6: seed   <= csr_writedata;
                4'd7: maxout <= (csr_writedata[7:0] == 8'd0) ? 9'd256 : {1'b0, csr_writedata[7:0]};
                default: ;
            endcase

            if (start) begin
                busy <= (count != 32'd0); done <= (count == 32'd0);
                issued <= 32'd0; bdone <= 32'd0; outstanding <= 9'd0; beat <= 7'd0;
                beats <= 32'd0; cycles <= 64'd0; xacc <= 32'd0; maxlat <= 32'd0; lat <= 32'd0;
                rnd <= (seed == 32'd0) ? 32'h1 : seed;
                m_read <= 1'b0;
            end else if (busy) begin
                cycles      <= cycles + 64'd1;
                issued      <= iss_next;
                bdone       <= bd_next;
                outstanding <= out_next;
                rnd         <= rnd_next;
                // A request, once raised, stays up (same address) until accepted:
                // while waitrequest holds it, rnd does not advance and out_next
                // cannot rise, so this condition stays true.
                m_read       <= (iss_next < count) && (out_next < maxout);
                m_address    <= {rnd_next[25:0] & mask[25:0], 6'b0};
                m_burstcount <= burst;
                if (m_readdatavalid) begin
                    beats <= beats + 32'd1;
                    xacc  <= xacc ^ fold(m_readdata);
                    beat  <= burst_end ? 7'd0 : beat + 7'd1;
                end
                // Latency (meaningful with MAXOUT=1): cycles from accept to burst end.
                if (accept) lat <= 32'd1; else if (outstanding != 9'd0) lat <= lat + 32'd1;
                if (burst_end && lat > maxlat) maxlat <= lat;
                if (bd_next == count) begin busy <= 1'b0; done <= 1'b1; m_read <= 1'b0; end
            end

            if (csr_read) case (csr_address)
                4'd0:  csr_readdata <= ID;
                4'd2:  csr_readdata <= {30'd0, done, busy};
                4'd3:  csr_readdata <= count;
                4'd4:  csr_readdata <= {25'd0, burst};
                4'd5:  csr_readdata <= mask;
                4'd6:  csr_readdata <= seed;
                4'd7:  csr_readdata <= {23'd0, maxout};
                4'd8:  csr_readdata <= cycles[31:0];
                4'd9:  csr_readdata <= cycles[63:32];
                4'd10: csr_readdata <= beats;
                4'd11: csr_readdata <= xacc;
                4'd12: csr_readdata <= maxlat;
                default: csr_readdata <= 32'd0;
            endcase
        end
    end
endmodule
