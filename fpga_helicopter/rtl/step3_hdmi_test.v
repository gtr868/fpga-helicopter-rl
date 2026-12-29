// ============================================================================
// 模块名称: step3_hdmi_test
// 功能说明: Step 3 HDMI 720x480@60Hz 彩色测试画面顶层模块
//           - 720x480 刚好是原版游戏 360x240 的整数 2 倍放大！
//           - KEY0 按住切换为“360x240 游戏网格 + 移动方块”预览，默认显示 8 色竖彩条
//           - 6 位数码管显示 "720480"
// ============================================================================
module step3_hdmi_test (
    input  wire       sys_clk,      // 50MHz (PIN_M2)
    input  wire       sys_rst_n,    // 低有效复位 (PIN_M1)
    input  wire [3:0] key_n,        // {KEY3, KEY2, KEY1, KEY0}
    output wire [3:0] led,          // {LED4, LED3, LED2, LED1}
    output wire [5:0] seg_sel,
    output wire [7:0] seg_led,
    output wire       hdmi_clk_p,
    output wire       hdmi_clk_n,
    output wire [2:0] hdmi_d_p,
    output wire [2:0] hdmi_d_n
);

    // ------------------------------------------------------------------------
    // 1. PLL 生成 27MHz 像素时钟与 135MHz 串行时钟
    // ------------------------------------------------------------------------
    wire clk_pix;
    wire clk_5x;
    wire pll_locked;

    hdmi_pll u_hdmi_pll (
        .areset (~sys_rst_n),
        .inclk0 (sys_clk),
        .c0     (clk_pix),
        .c1     (clk_5x),
        .locked (pll_locked)
    );

    wire rst_n = sys_rst_n & pll_locked;

    // ------------------------------------------------------------------------
    // 2. 按键消抖与板载 LED / 数码管状态指示
    // ------------------------------------------------------------------------
    wire [3:0] key_pressed;
    wire [3:0] key_down;

    key_debounce #(
        .NUM_KEYS    (4),
        .CLK_FREQ_HZ (50_000_000),
        .DEBOUNCE_MS (20)
    ) u_key_debounce (
        .clk            (sys_clk),
        .rst_n          (sys_rst_n),
        .key_n          (key_n),
        .key_pressed    (key_pressed),
        .key_down_pulse (key_down)
    );

    reg [24:0] hb_cnt;
    reg        hb_led;
    always @(posedge sys_clk or negedge sys_rst_n) begin
        if (!sys_rst_n) begin
            hb_cnt <= 25'd0;
            hb_led <= 1'b0;
        end else if (hb_cnt == 25'd24_999_999) begin
            hb_cnt <= 25'd0;
            hb_led <= ~hb_led;
        end else begin
            hb_cnt <= hb_cnt + 1'b1;
        end
    end

    assign led[0] = key_pressed[0];
    assign led[1] = pll_locked;     // LED2 常亮表示 HDMI PLL 锁定成功
    assign led[2] = 1'b0;
    assign led[3] = hb_led;         // LED4 1Hz 心跳

    seg6_driver #(
        .CLK_FREQ_HZ (50_000_000),
        .SCAN_HZ     (6000)
    ) u_seg6_driver (
        .clk     (sys_clk),
        .rst_n   (sys_rst_n),
        .digits  (24'h720480),      // 显示 720480 代表当前分辨率
        .dots    (6'b001000),       // 中间小数点分隔 720.480
        .seg_sel (seg_sel),
        .seg_led (seg_led)
    );

    // ------------------------------------------------------------------------
    // 3. 720x480@60Hz (CEA-861 480p60) 时序发生器
    //    H: Active=720, FP=16, Sync=62, BP=60 -> Total=858
    //    V: Active=480, FP=9,  Sync=6,  BP=30 -> Total=525
    // ------------------------------------------------------------------------
    localparam H_ACTIVE = 720;
    localparam H_FP     = 16;
    localparam H_SYNC   = 62;
    localparam H_BP     = 60;
    localparam H_TOTAL  = 858;

    localparam V_ACTIVE = 480;
    localparam V_FP     = 9;
    localparam V_SYNC   = 6;
    localparam V_BP     = 30;
    localparam V_TOTAL  = 525;

    reg [9:0] h_cnt;
    reg [9:0] v_cnt;

    always @(posedge clk_pix or negedge rst_n) begin
        if (!rst_n) begin
            h_cnt <= 10'd0;
            v_cnt <= 10'd0;
        end else if (h_cnt == H_TOTAL - 1) begin
            h_cnt <= 10'd0;
            v_cnt <= (v_cnt == V_TOTAL - 1) ? 10'd0 : (v_cnt + 1'b1);
        end else begin
            h_cnt <= h_cnt + 1'b1;
        end
    end

    wire de    = (h_cnt < H_ACTIVE) && (v_cnt < V_ACTIVE);
    wire hsync = ~((h_cnt >= H_ACTIVE + H_FP) && (h_cnt < H_ACTIVE + H_FP + H_SYNC));
    wire vsync = ~((v_cnt >= V_ACTIVE + V_FP) && (v_cnt < V_ACTIVE + V_FP + V_SYNC));

    // 映射到 360x240 游戏逻辑坐标
    wire [8:0] gx = h_cnt[9:1]; // 0 ~ 359
    wire [7:0] gy = v_cnt[8:1]; // 0 ~ 239

    // 每帧移动的测试方块（验证 60fps 流畅动画）
    reg [8:0] box_x;
    always @(posedge clk_pix or negedge rst_n) begin
        if (!rst_n) begin
            box_x <= 9'd0;
        end else if (h_cnt == 10'd0 && v_cnt == 10'd0) begin
            box_x <= (box_x >= 9'd359) ? 9'd0 : (box_x + 9'd2);
        end
    end

    // ------------------------------------------------------------------------
    // 4. 测试图像生成：8 色标准彩条 + 边框，按住 KEY0 切为游戏紫色背景+网格
    // ------------------------------------------------------------------------
    reg [7:0] rgb_r, rgb_g, rgb_b;

    always @(*) begin
        if (!de) begin
            rgb_r = 8'd0; rgb_g = 8'd0; rgb_b = 8'd0;
        end else if (key_pressed[0]) begin
            // 预览原版游戏底色 (58, 0, 109) + 网格 + 移动绿色方块
            if (gx == 9'd0 || gx == 9'd359 || gy == 8'd0 || gy == 8'd239) begin
                rgb_r = 8'd255; rgb_g = 8'd255; rgb_b = 8'd255;
            end else if ((gx >= box_x && gx < box_x + 9'd16) && (gy >= 8'd112 && gy < 8'd128)) begin
                rgb_r = 8'd0; rgb_g = 8'd255; rgb_b = 8'd128;
            end else if (gx[3:0] == 4'd0 || gy[3:0] == 4'd0) begin
                rgb_r = 8'd85; rgb_g = 8'd20; rgb_b = 8'd140;
            end else begin
                rgb_r = 8'd58; rgb_g = 8'd0; rgb_b = 8'd109;
            end
        end else begin
            // 8 色标准彩条（每条宽 90 像素）
            if      (h_cnt < 10'd90)  begin rgb_r = 8'd255; rgb_g = 8'd255; rgb_b = 8'd255; end // 白
            else if (h_cnt < 10'd180) begin rgb_r = 8'd255; rgb_g = 8'd255; rgb_b = 8'd0;   end // 黄
            else if (h_cnt < 10'd270) begin rgb_r = 8'd0;   rgb_g = 8'd255; rgb_b = 8'd255; end // 青
            else if (h_cnt < 10'd360) begin rgb_r = 8'd0;   rgb_g = 8'd255; rgb_b = 8'd0;   end // 绿
            else if (h_cnt < 10'd450) begin rgb_r = 8'd255; rgb_g = 8'd0;   rgb_b = 8'd255; end // 品红
            else if (h_cnt < 10'd540) begin rgb_r = 8'd255; rgb_g = 8'd0;   rgb_b = 8'd0;   end // 红
            else if (h_cnt < 10'd630) begin rgb_r = 8'd0;   rgb_g = 8'd0;   rgb_b = 8'd255; end // 蓝
            else                      begin rgb_r = 8'd0;   rgb_g = 8'd0;   rgb_b = 8'd0;   end // 黑
        end
    end

    // ------------------------------------------------------------------------
    // 5. HDMI 发送器
    // ------------------------------------------------------------------------
    hdmi_tx u_hdmi_tx (
        .clk_pix    (clk_pix),
        .clk_5x     (clk_5x),
        .rst_n      (rst_n),
        .rgb_r      (rgb_r),
        .rgb_g      (rgb_g),
        .rgb_b      (rgb_b),
        .hsync      (hsync),
        .vsync      (vsync),
        .de         (de),
        .hdmi_clk_p (hdmi_clk_p),
        .hdmi_clk_n (hdmi_clk_n),
        .hdmi_d_p   (hdmi_d_p),
        .hdmi_d_n   (hdmi_d_n)
    );

endmodule
