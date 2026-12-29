// ============================================================================
// 模块名称: tmds_encoder
// 功能说明: 标准 DVI/HDMI 8b/10b TMDS 编码器
//           - de = 1 时编码 8-bit 像素数据 d[7:0]（带直流平衡）
//           - de = 0 时输出 2-bit 控制信号 c[1:0]（用于 HSYNC/VSYNC）
// ============================================================================
module tmds_encoder (
    input  wire       clk,
    input  wire       rst_n,
    input  wire [7:0] d,
    input  wire [1:0] c,
    input  wire       de,
    output reg  [9:0] q_out
);

    // 统计输入 8-bit 数据中 1 的个数
    wire [3:0] n1_d = d[0] + d[1] + d[2] + d[3] + d[4] + d[5] + d[6] + d[7];
    wire       use_xnor = (n1_d > 4'd4) || (n1_d == 4'd4 && d[0] == 1'b0);

    wire [8:0] q_m;
    assign q_m[0] = d[0];
    assign q_m[1] = use_xnor ? ~(q_m[0] ^ d[1]) : (q_m[0] ^ d[1]);
    assign q_m[2] = use_xnor ? ~(q_m[1] ^ d[2]) : (q_m[1] ^ d[2]);
    assign q_m[3] = use_xnor ? ~(q_m[2] ^ d[3]) : (q_m[2] ^ d[3]);
    assign q_m[4] = use_xnor ? ~(q_m[3] ^ d[4]) : (q_m[3] ^ d[4]);
    assign q_m[5] = use_xnor ? ~(q_m[4] ^ d[5]) : (q_m[4] ^ d[5]);
    assign q_m[6] = use_xnor ? ~(q_m[5] ^ d[6]) : (q_m[5] ^ d[6]);
    assign q_m[7] = use_xnor ? ~(q_m[6] ^ d[7]) : (q_m[6] ^ d[7]);
    assign q_m[8] = use_xnor ? 1'b0 : 1'b1;

    wire [3:0] n1_qm = q_m[0] + q_m[1] + q_m[2] + q_m[3] + q_m[4] + q_m[5] + q_m[6] + q_m[7];
    wire [3:0] n0_qm = 4'd8 - n1_qm;

    reg signed [4:0] cnt; // 直流平衡计数器

    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            cnt   <= 5'sd0;
            q_out <= 10'b1101010100;
        end else if (!de) begin
            cnt <= 5'sd0;
            case (c)
                2'b00: q_out <= 10'b1101010100;
                2'b01: q_out <= 10'b0010101011;
                2'b10: q_out <= 10'b0101010100;
                2'b11: q_out <= 10'b1010101011;
            endcase
        end else begin
            if (cnt == 5'sd0 || n1_qm == 4'd4) begin
                q_out[9]   <= ~q_m[8];
                q_out[8]   <= q_m[8];
                q_out[7:0] <= q_m[8] ? q_m[7:0] : ~q_m[7:0];
                if (q_m[8] == 1'b0) begin
                    cnt <= cnt + $signed({1'b0, n0_qm}) - $signed({1'b0, n1_qm});
                end else begin
                    cnt <= cnt + $signed({1'b0, n1_qm}) - $signed({1'b0, n0_qm});
                end
            end else if ((cnt > 5'sd0 && n1_qm > 4'd4) || (cnt < 5'sd0 && n1_qm < 4'd4)) begin
                q_out[9]   <= 1'b1;
                q_out[8]   <= q_m[8];
                q_out[7:0] <= ~q_m[7:0];
                cnt <= cnt + (q_m[8] ? 5'sd2 : 5'sd0) + $signed({1'b0, n0_qm}) - $signed({1'b0, n1_qm});
            end else begin
                q_out[9]   <= 1'b0;
                q_out[8]   <= q_m[8];
                q_out[7:0] <= q_m[7:0];
                cnt <= cnt - (q_m[8] ? 5'sd0 : 5'sd2) + $signed({1'b0, n1_qm}) - $signed({1'b0, n0_qm});
            end
        end
    end

endmodule
