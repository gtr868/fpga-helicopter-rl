// ============================================================================
// 模块名称: bin_to_bcd6
// 功能说明: 20位无符号二进制数 (0 ~ 999,999) 转 6位 BCD 码
//           采用时序 Double-Dabble（移位加三）算法，无需除法器，仅占用极少 LE
// ============================================================================
module bin_to_bcd6 (
    input  wire        clk,
    input  wire        rst_n,
    input  wire        start,
    input  wire [19:0] bin_in,
    output reg  [23:0] bcd_out, // {d5, d4, d3, d2, d1, d0}，每 4 位表示 1 个十进制数字
    output reg         done
);

    localparam S_IDLE = 1'b0;
    localparam S_CALC = 1'b1;

    reg        state;
    reg [4:0]  bit_idx;
    reg [19:0] bin_shift;
    reg [23:0] bcd_work;

    // Double-Dabble 单步组合：若某一位 >= 5 则 +3，然后整体左移 1 位
    function [23:0] dabble_step;
        input [23:0] cur_bcd;
        input        next_bit;
        reg   [23:0] adj;
        begin
            adj[3:0]   = (cur_bcd[3:0]   >= 4'd5) ? (cur_bcd[3:0]   + 4'd3) : cur_bcd[3:0];
            adj[7:4]   = (cur_bcd[7:4]   >= 4'd5) ? (cur_bcd[7:4]   + 4'd3) : cur_bcd[7:4];
            adj[11:8]  = (cur_bcd[11:8]  >= 4'd5) ? (cur_bcd[11:8]  + 4'd3) : cur_bcd[11:8];
            adj[15:12] = (cur_bcd[15:12] >= 4'd5) ? (cur_bcd[15:12] + 4'd3) : cur_bcd[15:12];
            adj[19:16] = (cur_bcd[19:16] >= 4'd5) ? (cur_bcd[19:16] + 4'd3) : cur_bcd[19:16];
            adj[23:20] = (cur_bcd[23:20] >= 4'd5) ? (cur_bcd[23:20] + 4'd3) : cur_bcd[23:20];
            dabble_step = {adj[22:0], next_bit};
        end
    endfunction

    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            state     <= S_IDLE;
            bit_idx   <= 5'd0;
            bin_shift <= 20'd0;
            bcd_work  <= 24'd0;
            bcd_out   <= 24'd0;
            done      <= 1'b0;
        end else begin
            done <= 1'b0;
            case (state)
                S_IDLE: begin
                    if (start) begin
                        bin_shift <= bin_in;
                        bcd_work  <= 24'd0;
                        bit_idx   <= 5'd0;
                        state     <= S_CALC;
                    end
                end
                S_CALC: begin
                    bcd_work  <= dabble_step(bcd_work, bin_shift[19]);
                    bin_shift <= {bin_shift[18:0], 1'b0};
                    if (bit_idx == 5'd19) begin
                        bcd_out <= dabble_step(bcd_work, bin_shift[19]);
                        done    <= 1'b1;
                        state   <= S_IDLE;
                    end else begin
                        bit_idx <= bit_idx + 1'b1;
                    end
                end
                default: state <= S_IDLE;
            endcase
        end
    end

endmodule
