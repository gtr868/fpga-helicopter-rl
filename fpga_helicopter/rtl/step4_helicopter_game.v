// ============================================================================
// Step 4 top level: 720x480 HDMI helicopter tunnel game for EP4CE10F17C8.
// KEY0 manual throttle / crash restart, KEY1 manual-AI mode toggle,
// KEY2 telemetry overlays / display view, KEY3 pause / difficulty.
// ============================================================================
module step4_helicopter_game (
    input  wire       sys_clk,
    input  wire       sys_rst_n,
    input  wire [3:0] key_n,
    output wire [3:0] led,
    output wire [5:0] seg_sel,
    output wire [7:0] seg_led,
    output wire       hdmi_clk_p,
    output wire       hdmi_clk_n,
    output wire [2:0] hdmi_d_p,
    output wire [2:0] hdmi_d_n,
    input  wire       uart_rxd,
    output wire       uart_txd,
    output wire       beep
);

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

    wire [3:0] key_pressed_sys;
    wire [3:0] key_down_unused;

    key_debounce #(
        .NUM_KEYS    (4),
        .CLK_FREQ_HZ (50_000_000),
        .DEBOUNCE_MS (20)
    ) u_key_debounce (
        .clk            (sys_clk),
        .rst_n          (sys_rst_n),
        .key_n          (key_n),
        .key_pressed    (key_pressed_sys),
        .key_down_pulse (key_down_unused)
    );

    // Synchronize debounced key levels into the HDMI pixel-clock domain, then
    // derive one-cycle press events there for pause/debug/restart controls.
    reg [3:0] key_meta;
    reg [3:0] key_sync;
    reg [3:0] key_sync_d;
    always @(posedge clk_pix or negedge rst_n) begin
        if (!rst_n) begin
            key_meta   <= 4'b0000;
            key_sync   <= 4'b0000;
            key_sync_d <= 4'b0000;
        end else begin
            key_meta   <= key_pressed_sys;
            key_sync   <= key_meta;
            key_sync_d <= key_sync;
        end
    end

    wire [3:0] key_press = key_sync & ~key_sync_d;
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

    wire frame_tick = (h_cnt == 10'd0) && (v_cnt == 10'd0);
    wire [7:0] player_y;
    wire [6:0] tunnel_half_height;
    wire [19:0] game_score;
    wire game_over;
    wire paused;

    // Sample one pixel clock after the game core's frame update so the actor
    // sees the resulting state and can select the action for the next frame.
    reg frame_tick_d;
    always @(posedge clk_pix or negedge rst_n) begin
        if (!rst_n) frame_tick_d <= 1'b0;
        else frame_tick_d <= frame_tick;
    end

    reg ai_mode;
    always @(posedge clk_pix or negedge rst_n) begin
        if (!rst_n) ai_mode <= 1'b0;
        else if (key_press[1]) ai_mode <= ~ai_mode;
    end

    wire manual_throttle = key_sync[0];

    // KEY3 short press pauses/resumes. A held press cycles difficulty after
    // one second; a short press while crashed also cycles difficulty.
    localparam [24:0] KEY3_LONG_TICKS = 25'd26_999_999;
    reg [24:0] key3_hold_count;
    reg key3_long_fired;
    reg pause_toggle_pulse;
    reg diff_change_pulse;
    reg [1:0] difficulty_level;
    wire key3_release = key_sync_d[3] && !key_sync[3];
    always @(posedge clk_pix or negedge rst_n) begin
        if (!rst_n) begin
            key3_hold_count <= 25'd0;
            key3_long_fired <= 1'b0;
            pause_toggle_pulse <= 1'b0;
            diff_change_pulse <= 1'b0;
            difficulty_level <= 2'd1;
        end else begin
            pause_toggle_pulse <= 1'b0;
            diff_change_pulse <= 1'b0;
            if (key_press[3]) begin
                key3_hold_count <= 25'd0;
                key3_long_fired <= 1'b0;
            end else if (key_sync[3] && !key3_long_fired) begin
                if (key3_hold_count >= KEY3_LONG_TICKS) begin
                    key3_hold_count <= 25'd0;
                    key3_long_fired <= 1'b1;
                    diff_change_pulse <= 1'b1;
                    difficulty_level <= (difficulty_level == 2'd2) ? 2'd0 : difficulty_level + 1'b1;
                end else begin
                    key3_hold_count <= key3_hold_count + 1'b1;
                end
            end
            if (key3_release) begin
                if (!key3_long_fired) begin
                    if (game_over) begin
                        diff_change_pulse <= 1'b1;
                        difficulty_level <= (difficulty_level == 2'd2) ? 2'd0 : difficulty_level + 1'b1;
                    end else begin
                        pause_toggle_pulse <= 1'b1;
                    end
                end
                key3_hold_count <= 25'd0;
                key3_long_fired <= 1'b0;
            end
        end
    end
    wire [159:0] ai_observation;
    wire ai_action;
    wire ai_valid;
    wire ai_busy;
    wire ai_start = frame_tick_d && ai_mode && !game_over && !paused;
    reg ai_action_ready;
    always @(posedge clk_pix or negedge rst_n) begin
        if (!rst_n)
            ai_action_ready <= 1'b0;
        else if (key_press[1] || (key_press[0] && game_over))
            ai_action_ready <= 1'b0;
        else if (ai_valid)
            ai_action_ready <= 1'b1;
    end
    wire ai_policy_throttle = ai_action_ready ? ai_action : 1'b0;
    wire ai_safety_override;
    wire ai_safety_action;
    // 纯片上神经网络直接决策（已拔掉安全监督拐杖）
    wire throttle = ai_mode ? ai_policy_throttle : manual_throttle;

    wire de = (h_cnt < H_ACTIVE) && (v_cnt < V_ACTIVE);
    wire hsync = ~((h_cnt >= H_ACTIVE + H_FP) &&
                   (h_cnt < H_ACTIVE + H_FP + H_SYNC));
    wire vsync = ~((v_cnt >= V_ACTIVE + V_FP) &&
                   (v_cnt < V_ACTIVE + V_FP + V_SYNC));

    wire [8:0] gx = h_cnt[9:1];
    wire [7:0] gy = v_cnt[8:1];

    reg debug_view;
    always @(posedge clk_pix or negedge rst_n) begin
        if (!rst_n)
            debug_view <= 1'b0;
        else if (key_press[2])
            debug_view <= ~debug_view;
    end

    reg [127:0] trail_history;
    reg [4:0] trail_count;
    always @(posedge clk_pix or negedge rst_n) begin
        if (!rst_n) begin
            trail_history <= 128'd0;
            trail_count <= 5'd0;
        end else if (key_press[0] && game_over) begin
            trail_history <= 128'd0;
            trail_count <= 5'd0;
        end else if (frame_tick && !paused && !game_over) begin
            trail_history <= {trail_history[119:0], player_y};
            if (trail_count < 5'd16) trail_count <= trail_count + 1'b1;
        end
    end

    wire [7:0] tunnel_center_y;
    wire signed [8:0] player_vy_q4;
    wire [7:0] collision_center_y;
    wire [3:0] tunnel_point_count;
    wire [119:0] tunnel_points_packed;

    helicopter_game_core u_game_core (
        .clk              (clk_pix),
        .rst_n            (rst_n),
        .frame_tick       (frame_tick),
        .throttle         (throttle),
        .pause_toggle     (pause_toggle_pulse),
        .restart          (key_press[0]),
        .difficulty_level (difficulty_level),
        .view_x           (gx),
        .tunnel_center_y  (tunnel_center_y),
        .tunnel_half_height (tunnel_half_height),
        .player_y         (player_y),
        .player_vy_q4     (player_vy_q4),
        .score            (game_score),
        .game_over        (game_over),
        .paused           (paused),
        .ai_observation   (ai_observation),
        .ai_safety_override (ai_safety_override),
        .ai_safety_action (ai_safety_action),
        .collision_center_y_out (collision_center_y),
        .tunnel_point_count_out (tunnel_point_count),
        .tunnel_points_packed   (tunnel_points_packed)
    );

    // 板载 CH340 USB-UART 接收上位机控制指令 ('B'=开蜂鸣器, 'M'=关蜂鸣器)
    wire [7:0] uart_rx_data;
    wire       uart_rx_valid;
    uart_rx #(
        .CLK_FREQ_HZ (27_000_000),
        .BAUD_RATE   (115_200)
    ) u_uart_rx (
        .clk      (clk_pix),
        .rst_n    (rst_n),
        .uart_rxd (uart_rxd),
        .rx_data  (uart_rx_data),
        .rx_valid (uart_rx_valid)
    );

    reg beep_enable;
    reg beep_enable_on_pulse;
    always @(posedge clk_pix or negedge rst_n) begin
        if (!rst_n) begin
            beep_enable          <= 1'b1; // 上电默认打开蜂鸣器
            beep_enable_on_pulse <= 1'b0;
        end else begin
            beep_enable_on_pulse <= 1'b0;
            if (uart_rx_valid) begin
                if (uart_rx_data == 8'h42 || uart_rx_data == 8'h62) begin // 'B' / 'b'
                    beep_enable          <= 1'b1;
                    beep_enable_on_pulse <= 1'b1;
                end else if (uart_rx_data == 8'h4D || uart_rx_data == 8'h6D) begin // 'M' / 'm'
                    beep_enable <= 1'b0;
                end
            end
        end
    end

    // 板载 CH340 USB-UART 60fps 实时遥测：免显示器在 PC 上 1:1 镜像显示 + 波形曲线
    wire [7:0] tele_flags = {
        ai_safety_override,
        ai_mode,
        debug_view,
        paused,
        game_over,
        throttle,
        difficulty_level
    };

    uart_telemetry #(
        .CLK_FREQ_HZ (27_000_000),
        .BAUD_RATE   (115_200)
    ) u_uart_telemetry (
        .clk                  (clk_pix),
        .rst_n                (rst_n),
        .send_trigger         (frame_tick_d),
        .flags                (tele_flags),
        .player_y             (player_y),
        .player_vy_q4         (player_vy_q4),
        .collision_center_y   (collision_center_y),
        .tunnel_half_height   (tunnel_half_height),
        .score                (game_score),
        .point_count          (tunnel_point_count),
        .beep_enable          (beep_enable),
        .tunnel_points_packed (tunnel_points_packed),
        .uart_txd             (uart_txd)
    );

    // 板载有源蜂鸣器 (PIN_D12) 游戏音效：坠机警报 / 切换难度双音 / 按键轻响
    reg game_over_d;
    always @(posedge clk_pix or negedge rst_n) begin
        if (!rst_n) game_over_d <= 1'b0;
        else        game_over_d <= game_over;
    end
    wire crash_sfx_pulse = game_over && !game_over_d;
    wire click_sfx_pulse = key_press[1] || key_press[2] || pause_toggle_pulse || (key_press[0] && game_over) || beep_enable_on_pulse;
    wire beep_raw;

    beep_sfx #(
        .CLK_FREQ_HZ (27_000_000)
    ) u_beep_sfx (
        .clk         (clk_pix),
        .rst_n       (rst_n),
        .crash_pulse (crash_sfx_pulse),
        .diff_pulse  (diff_change_pulse),
        .click_pulse (click_sfx_pulse),
        .beep        (beep_raw)
    );
    assign beep = beep_raw & beep_enable;

    ppo_actor_q214 u_ppo_actor (
        .clk              (clk_pix),
        .rst_n            (rst_n),
        .start             (ai_start),
        .observation_q15   (ai_observation),
        .action            (ai_action),
        .valid             (ai_valid),
        .busy              (ai_busy)
    );

    wire [7:0] rgb_r;
    wire [7:0] rgb_g;
    wire [7:0] rgb_b;

    helicopter_renderer u_renderer (
        .active          (de),
        .gx              (gx),
        .gy              (gy),
        .tunnel_center_y (tunnel_center_y),
        .player_y        (player_y),
        .score           (game_score),
        .game_over       (game_over),
        .paused          (paused),
        .throttle        (throttle),
        .debug_view      (debug_view),
        .player_vy_q4    (player_vy_q4),
        .tunnel_half_height (tunnel_half_height),
        .trail_history   (trail_history),
        .trail_count     (trail_count),
        .rgb_r           (rgb_r),
        .rgb_g           (rgb_g),
        .rgb_b           (rgb_b)
    );

    // Heartbeat remains in the board's 50MHz clock domain.
    reg [24:0] heartbeat_count;
    reg heartbeat_led;
    always @(posedge sys_clk or negedge sys_rst_n) begin
        if (!sys_rst_n) begin
            heartbeat_count <= 25'd0;
            heartbeat_led   <= 1'b0;
        end else if (heartbeat_count == 25'd24_999_999) begin
            heartbeat_count <= 25'd0;
            heartbeat_led   <= ~heartbeat_led;
        end else begin
            heartbeat_count <= heartbeat_count + 1'b1;
        end
    end

    assign led[0] = throttle;
    assign led[1] = ai_mode;
    assign led[2] = game_over;
    assign led[3] = heartbeat_led;

    // Score/Y and view selection cross to the board clock for the existing
    // double-dabble converter and six-digit common-anode display driver.
    reg [19:0] score_meta;
    reg [19:0] score_sync;
    reg [7:0] player_y_meta_sys;
    reg [7:0] player_y_sync_sys;
    reg debug_view_meta_sys;
    reg debug_view_sync_sys;
    reg [19:0] display_value_seen;
    reg score_bcd_start;
    wire [19:0] display_value = debug_view_sync_sys ? {12'd0,player_y_sync_sys} : score_sync;
    always @(posedge sys_clk or negedge sys_rst_n) begin
        if (!sys_rst_n) begin
            score_meta      <= 20'd0;
            score_sync      <= 20'd0;
            player_y_meta_sys <= 8'd0;
            player_y_sync_sys <= 8'd0;
            debug_view_meta_sys <= 1'b0;
            debug_view_sync_sys <= 1'b0;
            display_value_seen <= 20'd0;
            score_bcd_start <= 1'b0;
        end else begin
            score_meta      <= game_score;
            score_sync      <= score_meta;
            player_y_meta_sys <= player_y;
            player_y_sync_sys <= player_y_meta_sys;
            debug_view_meta_sys <= debug_view;
            debug_view_sync_sys <= debug_view_meta_sys;
            score_bcd_start <= 1'b0;
            if (display_value != display_value_seen) begin
                display_value_seen <= display_value;
                score_bcd_start <= 1'b1;
            end
        end
    end

    wire [23:0] score_bcd;
    wire bcd_done_unused;
    bin_to_bcd6 u_bin_to_bcd6 (
        .clk     (sys_clk),
        .rst_n   (sys_rst_n),
        .start   (score_bcd_start),
        .bin_in  (display_value),
        .bcd_out (score_bcd),
        .done    (bcd_done_unused)
    );

    reg [23:0] score_display;
    always @(*) begin
        score_display = score_bcd;
        if (score_bcd[23:20] == 4'd0) begin
            score_display[23:20] = 4'hF;
            if (score_bcd[19:16] == 4'd0) begin
                score_display[19:16] = 4'hF;
                if (score_bcd[15:12] == 4'd0) begin
                    score_display[15:12] = 4'hF;
                    if (score_bcd[11:8] == 4'd0) begin
                        score_display[11:8] = 4'hF;
                        if (score_bcd[7:4] == 4'd0)
                            score_display[7:4] = 4'hF;
                    end
                end
            end
        end
    end

    seg6_driver #(
        .CLK_FREQ_HZ (50_000_000),
        .SCAN_HZ     (6000)
    ) u_seg6_driver (
        .clk     (sys_clk),
        .rst_n   (sys_rst_n),
        .digits  (score_display),
        .dots    (6'b000000),
        .seg_sel (seg_sel),
        .seg_led (seg_led)
    );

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
