// ============================================================================
// 模块名称: seg6_driver
// 功能说明: 6位共阳极数码管动态扫描驱动（适配新起点 V2）
//           - 位选 seg_sel[5:0]：经 S8550 PNP 三极管驱动，低电平有效（0 选中）
//           - 段选 seg_led[7:0] = {dp, g, f, e, d, c, b, a}，低电平有效（0 点亮）
//           - 编码约定：0~9 显示数字；4'hA='H'；4'hB='-'；4'hF=熄灭
// ============================================================================
module seg6_driver #(
    parameter integer CLK_FREQ_HZ = 50_000_000,
    parameter integer SCAN_HZ     = 6000        // 总扫描频率 6kHz -> 每位 1kHz 刷新，无闪烁
)(
    input  wire        clk,
    input  wire        rst_n,
    input  wire [23:0] digits,   // {dig5, dig4, dig3, dig2, dig1, dig0}，高位在左
    input  wire [5:0]  dots,     // 小数点（1 = 点亮对应位的小数点）
    output reg  [5:0]  seg_sel,  // 低电平有效位选
    output reg  [7:0]  seg_led   // {dp, g, f, e, d, c, b, a}，低电平有效
);

    localparam integer DIV_MAX = (CLK_FREQ_HZ / SCAN_HZ) - 1;
    localparam integer DIV_W   = $clog2(DIV_MAX + 1);

    reg [DIV_W-1:0] div_cnt;
    reg [2:0]       scan_idx;  // 0 ~ 5

    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            div_cnt  <= {DIV_W{1'b0}};
            scan_idx <= 3'd0;
        end else if (div_cnt == DIV_MAX[DIV_W-1:0]) begin
            div_cnt  <= {DIV_W{1'b0}};
            scan_idx <= (scan_idx == 3'd5) ? 3'd0 : (scan_idx + 1'b1);
        end else begin
            div_cnt <= div_cnt + 1'b1;
        end
    end

    reg [3:0] cur_digit;
    reg       cur_dot;

    always @(*) begin
        case (scan_idx)
            3'd0: begin cur_digit = digits[3:0];   cur_dot = dots[0]; end
            3'd1: begin cur_digit = digits[7:4];   cur_dot = dots[1]; end
            3'd2: begin cur_digit = digits[11:8];  cur_dot = dots[2]; end
            3'd3: begin cur_digit = digits[15:12]; cur_dot = dots[3]; end
            3'd4: begin cur_digit = digits[19:16]; cur_dot = dots[4]; end
            3'd5: begin cur_digit = digits[23:20]; cur_dot = dots[5]; end
            default: begin cur_digit = 4'hF; cur_dot = 1'b0; end
        endcase
    end

    // 共阳极 7 段译码（0 = 点亮）
    reg [6:0] seg7;
    always @(*) begin
        case (cur_digit)
            4'h0: seg7 = 7'b100_0000;
            4'h1: seg7 = 7'b111_1001;
            4'h2: seg7 = 7'b010_0100;
            4'h3: seg7 = 7'b011_0000;
            4'h4: seg7 = 7'b001_1001;
            4'h5: seg7 = 7'b001_0010;
            4'h6: seg7 = 7'b000_0010;
            4'h7: seg7 = 7'b111_1000;
            4'h8: seg7 = 7'b000_0000;
            4'h9: seg7 = 7'b001_0000;
            4'hA: seg7 = 7'b000_1001; // 'H'
            4'hB: seg7 = 7'b011_1111; // '-'
            default: seg7 = 7'b111_1111; // 全灭
        endcase
    end

    // 寄存器输出，消除切换瞬间的鬼影（Ghosting）
    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            seg_sel <= 6'b111_111;
            seg_led <= 8'hFF;
        end else begin
            seg_sel <= ~(6'b000_001 << scan_idx);
            seg_led <= {~cur_dot, seg7};
        end
    end

endmodule
