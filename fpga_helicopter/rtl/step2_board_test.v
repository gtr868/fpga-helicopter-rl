// ============================================================================
// 模块名称: step2_board_test
// 功能说明: Step 2 开发板最小系统与外设联调顶层模块
//           验证：50MHz 时钟、复位、KEY0~KEY3 消抖、LED1~LED4、6位数码管
//
// 交互说明：
//   - KEY0：按住时 LED1 点亮（模拟油门），计数器以 4 倍速递增
//   - KEY1：短按切换 LED2 亮灭（模拟手动 <-> AI 模式）
//   - KEY2：短按切换数码管视图（十进制计分 <-> "123456" 对齐检查）
//   - KEY3：短按暂停/继续计数（暂停时 LED3 点亮）
//   - LED4：1Hz 系统心跳闪烁
// ============================================================================
module step2_board_test (
    input  wire       sys_clk,    // 50MHz (PIN_M2)
    input  wire       sys_rst_n,  // 低有效复位 (PIN_M1)
    input  wire [3:0] key_n,      // {KEY3, KEY2, KEY1, KEY0}，低有效
    output wire [3:0] led,        // {LED4, LED3, LED2, LED1}，高有效
    output wire [5:0] seg_sel,    // 数码管位选（低有效）
    output wire [7:0] seg_led     // 数码管段选 {dp,g,f,e,d,c,b,a}（低有效）
);

    // ------------------------------------------------------------------------
    // 1. 按键消抖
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

    // ------------------------------------------------------------------------
    // 2. 状态标志与 1Hz 心跳
    // ------------------------------------------------------------------------
    reg        ai_mode;
    reg        align_view;
    reg        paused;
    reg [24:0] hb_cnt;
    reg        hb_led;

    always @(posedge sys_clk or negedge sys_rst_n) begin
        if (!sys_rst_n) begin
            ai_mode    <= 1'b0;
            align_view <= 1'b0;
            paused     <= 1'b0;
            hb_cnt     <= 25'd0;
            hb_led     <= 1'b0;
        end else begin
            if (key_down[1]) ai_mode    <= ~ai_mode;
            if (key_down[2]) align_view <= ~align_view;
            if (key_down[3]) paused     <= ~paused;

            if (hb_cnt == 25'd24_999_999) begin
                hb_cnt <= 25'd0;
                hb_led <= ~hb_led;
            end else begin
                hb_cnt <= hb_cnt + 1'b1;
            end
        end
    end

    // LED1: 油门按下状态; LED2: AI模式; LED3: 暂停指示; LED4: 心跳灯
    assign led[0] = key_pressed[0];
    assign led[1] = ai_mode;
    assign led[2] = paused;
    assign led[3] = hb_led;

    // ------------------------------------------------------------------------
    // 3. 模拟飞行距离计数器 (0 ~ 999,999) + BCD 转换
    // ------------------------------------------------------------------------
    reg [22:0] tick_cnt;
    reg [19:0] score;
    reg        bcd_start;

    wire [22:0] tick_limit = key_pressed[0] ? 23'd1_249_999 : 23'd4_999_999; // 0.025s vs 0.1s

    always @(posedge sys_clk or negedge sys_rst_n) begin
        if (!sys_rst_n) begin
            tick_cnt  <= 23'd0;
            score     <= 20'd0;
            bcd_start <= 1'b0;
        end else begin
            bcd_start <= 1'b0;
            if (!paused) begin
                if (tick_cnt >= tick_limit) begin
                    tick_cnt  <= 23'd0;
                    score     <= (score == 20'd999_999) ? 20'd0 : (score + 1'b1);
                    bcd_start <= 1'b1;
                end else begin
                    tick_cnt <= tick_cnt + 1'b1;
                end
            end
        end
    end

    wire [23:0] score_bcd;
    wire        bcd_done;

    bin_to_bcd6 u_bin_to_bcd6 (
        .clk     (sys_clk),
        .rst_n   (sys_rst_n),
        .start   (bcd_start),
        .bin_in  (score),
        .bcd_out (score_bcd),
        .done    (bcd_done)
    );

    // 前置零消隐（最低位始终保留显示 0）
    reg [23:0] score_disp;
    always @(*) begin
        score_disp = score_bcd;
        if (score_bcd[23:20] == 4'd0) begin
            score_disp[23:20] = 4'hF;
            if (score_bcd[19:16] == 4'd0) begin
                score_disp[19:16] = 4'hF;
                if (score_bcd[15:12] == 4'd0) begin
                    score_disp[15:12] = 4'hF;
                    if (score_bcd[11:8] == 4'd0) begin
                        score_disp[11:8] = 4'hF;
                        if (score_bcd[7:4] == 4'd0) begin
                            score_disp[7:4] = 4'hF;
                        end
                    end
                end
            end
        end
    end

    // 视图选择：默认十进制计数，按 KEY2 切换为 "123456" 用于核对位选物理顺序
    wire [23:0] seg_digits = align_view ? 24'h123456 : score_disp;
    wire [5:0]  seg_dots   = {5'b00000, ai_mode};

    // ------------------------------------------------------------------------
    // 4. 6 位数码管动态扫描
    // ------------------------------------------------------------------------
    seg6_driver #(
        .CLK_FREQ_HZ (50_000_000),
        .SCAN_HZ     (6000)
    ) u_seg6_driver (
        .clk     (sys_clk),
        .rst_n   (sys_rst_n),
        .digits  (seg_digits),
        .dots    (seg_dots),
        .seg_sel (seg_sel),
        .seg_led (seg_led)
    );

endmodule
