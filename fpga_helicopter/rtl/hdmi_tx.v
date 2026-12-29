// ============================================================================
// 模块名称: hdmi_tx
// 功能说明: HDMI TMDS 编码 + 5x DDR 串行输出（适配 Cyclone IV E 3.3V 伪差分）
//           - clk_pix: 像素时钟 (27 MHz)
//           - clk_5x : 5 倍串行时钟 (135 MHz)，配合 altddio_out 实现 10:1 发送
// ============================================================================
module hdmi_tx (
    input  wire       clk_pix,
    input  wire       clk_5x,
    input  wire       rst_n,
    input  wire [7:0] rgb_r,
    input  wire [7:0] rgb_g,
    input  wire [7:0] rgb_b,
    input  wire       hsync,
    input  wire       vsync,
    input  wire       de,
    output wire       hdmi_clk_p,
    output wire       hdmi_clk_n,
    output wire [2:0] hdmi_d_p,
    output wire [2:0] hdmi_d_n
);

    wire [9:0] tmds_b;
    wire [9:0] tmds_g;
    wire [9:0] tmds_r;

    tmds_encoder u_enc_b (
        .clk   (clk_pix),
        .rst_n (rst_n),
        .d     (rgb_b),
        .c     ({vsync, hsync}),
        .de    (de),
        .q_out (tmds_b)
    );

    tmds_encoder u_enc_g (
        .clk   (clk_pix),
        .rst_n (rst_n),
        .d     (rgb_g),
        .c     (2'b00),
        .de    (de),
        .q_out (tmds_g)
    );

    tmds_encoder u_enc_r (
        .clk   (clk_pix),
        .rst_n (rst_n),
        .d     (rgb_r),
        .c     (2'b00),
        .de    (de),
        .q_out (tmds_r)
    );

    // ------------------------------------------------------------------------
    // 5x DDR 并串转换（每 5 个 clk_5x 周期发送 10 bit）
    // ------------------------------------------------------------------------
    reg [2:0] mod5;
    reg [9:0] sh_b, sh_g, sh_r, sh_c;

    always @(posedge clk_5x or negedge rst_n) begin
        if (!rst_n) begin
            mod5 <= 3'd0;
            sh_b <= 10'd0;
            sh_g <= 10'd0;
            sh_r <= 10'd0;
            sh_c <= 10'b11111_00000;
        end else begin
            if (mod5 == 3'd4) begin
                mod5 <= 3'd0;
                sh_b <= tmds_b;
                sh_g <= tmds_g;
                sh_r <= tmds_r;
                sh_c <= 10'b11111_00000;
            end else begin
                mod5 <= mod5 + 1'b1;
                sh_b <= {2'b00, sh_b[9:2]};
                sh_g <= {2'b00, sh_g[9:2]};
                sh_r <= {2'b00, sh_r[9:2]};
                sh_c <= {2'b00, sh_c[9:2]};
            end
        end
    end

    // 使用 Cyclone IV 原语 altddio_out 输出伪差分对（p 与 ~n）
    wire [3:0] ddr_h = {sh_r[0], sh_g[0], sh_b[0], sh_c[0]};
    wire [3:0] ddr_l = {sh_r[1], sh_g[1], sh_b[1], sh_c[1]};

    altddio_out #(
        .extend_oe_disable      ("OFF"),
        .intended_device_family ("Cyclone IV E"),
        .invert_output          ("OFF"),
        .lpm_hint               ("UNUSED"),
        .lpm_type               ("altddio_out"),
        .oe_reg                 ("UNREGISTERED"),
        .power_up_high          ("OFF"),
        .width                  (4)
    ) u_ddio_p (
        .aclr     (1'b0),
        .aset     (1'b0),
        .datain_h (ddr_h),
        .datain_l (ddr_l),
        .dataout  ({hdmi_d_p[2], hdmi_d_p[1], hdmi_d_p[0], hdmi_clk_p}),
        .oe       (1'b1),
        .outclock (clk_5x),
        .outclocken (1'b1)
    );

    altddio_out #(
        .extend_oe_disable      ("OFF"),
        .intended_device_family ("Cyclone IV E"),
        .invert_output          ("OFF"),
        .lpm_hint               ("UNUSED"),
        .lpm_type               ("altddio_out"),
        .oe_reg                 ("UNREGISTERED"),
        .power_up_high          ("OFF"),
        .width                  (4)
    ) u_ddio_n (
        .aclr     (1'b0),
        .aset     (1'b0),
        .datain_h (~ddr_h),
        .datain_l (~ddr_l),
        .dataout  ({hdmi_d_n[2], hdmi_d_n[1], hdmi_d_n[0], hdmi_clk_n}),
        .oe       (1'b1),
        .outclock (clk_5x),
        .outclocken (1'b1)
    );

endmodule
