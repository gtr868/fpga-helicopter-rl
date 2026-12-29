// 360x240 helicopter game, frame-stepped at 60 Hz.
// Dynamics and observation conventions mirror ref_helicopter_rl/HelicopterGame
// and HelicopterEnv: 4px scroll, 80..120px tunnel lengths, 50..190px centers.
module helicopter_game_core (
    input  wire              clk,
    input  wire              rst_n,
    input  wire              frame_tick,
    input  wire              throttle,
    input  wire              pause_toggle,
    input  wire              restart,
    input  wire [1:0]        difficulty_level,
    input  wire [8:0]        view_x,
    output reg  [7:0]        tunnel_center_y,
    output wire [7:0]        player_y,
    output wire [6:0]        tunnel_half_height,
    output wire signed [8:0] player_vy_q4,
    output reg  [19:0]       score,
    output reg               game_over,
    output reg               paused,
    output wire [159:0]      ai_observation,
    output wire              ai_safety_override,
    output wire              ai_safety_action,
    output wire [7:0]        collision_center_y_out,
    output wire [3:0]        tunnel_point_count_out,
    output wire [119:0]      tunnel_points_packed
);
    localparam signed [12:0] START_Y_Q4 = 13'sd1920;
    localparam signed [8:0] MAX_VY_Q4 = 9'sd160;
    localparam [19:0] MAX_SCORE = 20'd999999;
    localparam integer MAX_POINTS = 8;

    reg signed [10:0] tunnel_x [0:MAX_POINTS-1];
    reg [7:0] tunnel_y [0:MAX_POINTS-1];
    reg signed [10:0] slope_q8 [0:MAX_POINTS-1];
    reg [3:0] point_count;
    reg [15:0] lfsr;
    reg signed [12:0] player_y_q4;
    reg signed [8:0] player_vy;

    assign player_y = player_y_q4[11:4];
    assign player_vy_q4 = player_vy;

    wire [2:0] scroll_speed = (difficulty_level == 2'd0) ? 3'd3 :
                              (difficulty_level == 2'd2) ? 3'd5 : 3'd4;
    assign tunnel_half_height = (difficulty_level == 2'd0) ? 7'd60 :
                                (difficulty_level == 2'd2) ? 7'd40 : 7'd50;

    // Python random.randint(80,120) is represented by a uniform 41-way LFSR
    // mapping. A reciprocal table keeps interpolation off a variable divider.

    function [6:0] width_from_lfsr;
        input [15:0] value;
        reg [11:0] scaled;
        begin
            scaled = value[5:0] * 12'd41;
            width_from_lfsr = 7'd80 + scaled[11:6];
        end
    endfunction
    function [7:0] center_from_lfsr;
        input [15:0] value;
        reg [15:0] scaled;
        begin
            scaled = value[15:8] * 16'd141;
            center_from_lfsr = 8'd50 + scaled[15:8];
        end
    endfunction
    function [15:0] advance_lfsr;
        input [15:0] value;
        begin
            advance_lfsr = {value[14:0],value[15]^value[13]^value[12]^value[10]};
        end
    endfunction

    function [7:0] reciprocal_q14;
        input [6:0] width_px;
        begin
            case (width_px)
                7'd80: reciprocal_q14=8'd205; 7'd81: reciprocal_q14=8'd202;
                7'd82: reciprocal_q14=8'd200; 7'd83: reciprocal_q14=8'd197;
                7'd84: reciprocal_q14=8'd195; 7'd85: reciprocal_q14=8'd193;
                7'd86: reciprocal_q14=8'd191; 7'd87: reciprocal_q14=8'd188;
                7'd88: reciprocal_q14=8'd186; 7'd89: reciprocal_q14=8'd184;
                7'd90: reciprocal_q14=8'd182; 7'd91: reciprocal_q14=8'd180;
                7'd92: reciprocal_q14=8'd178; 7'd93: reciprocal_q14=8'd176;
                7'd94: reciprocal_q14=8'd174; 7'd95: reciprocal_q14=8'd172;
                7'd96: reciprocal_q14=8'd171; 7'd97: reciprocal_q14=8'd169;
                7'd98: reciprocal_q14=8'd167; 7'd99: reciprocal_q14=8'd166;
                7'd100: reciprocal_q14=8'd164; 7'd101: reciprocal_q14=8'd162;
                7'd102: reciprocal_q14=8'd161; 7'd103: reciprocal_q14=8'd159;
                7'd104: reciprocal_q14=8'd158; 7'd105: reciprocal_q14=8'd156;
                7'd106: reciprocal_q14=8'd154; 7'd107: reciprocal_q14=8'd153;
                7'd108: reciprocal_q14=8'd152; 7'd109: reciprocal_q14=8'd150;
                7'd110: reciprocal_q14=8'd149; 7'd111: reciprocal_q14=8'd148;
                7'd112: reciprocal_q14=8'd146; 7'd113: reciprocal_q14=8'd145;
                7'd114: reciprocal_q14=8'd144; 7'd115: reciprocal_q14=8'd142;
                7'd116: reciprocal_q14=8'd141; 7'd117: reciprocal_q14=8'd140;
                7'd118: reciprocal_q14=8'd139; 7'd119: reciprocal_q14=8'd138;
                7'd120: reciprocal_q14=8'd137;
                default: reciprocal_q14=8'd137;
            endcase
        end
    endfunction

    // Signed Q8 slope for each segment. reciprocal is round(16384/width).
    function signed [10:0] make_slope;
        input signed [8:0] dy;
        input [6:0] width_px;
        reg signed [16:0] product;
        begin
            product = $signed({{8{dy[8]}},dy}) *
                      $signed({9'd0,reciprocal_q14(width_px)});
            make_slope = product[16:6];
        end
    endfunction

    function [7:0] center_at_x;
        input [8:0] x_pos;
        integer i;
        reg found;
        reg signed [10:0] dx;
        reg signed [21:0] product;
        reg signed [12:0] interpolated;
        reg signed [12:0] offset_y;
        begin
            center_at_x = 8'd120;
            found = 1'b0;
            dx = 11'sd0;
            product = 22'sd0;
            interpolated = 13'sd120;
            offset_y = 13'sd0;
            for (i=0; i<MAX_POINTS-1; i=i+1) begin
                if (!found && i < point_count-1 &&
                    $signed({2'b00,x_pos}) >= tunnel_x[i] &&
                    $signed({2'b00,x_pos}) <= tunnel_x[i+1]) begin
                    dx = $signed({2'b00,x_pos}) - tunnel_x[i];
                    product = $signed({{11{dx[10]}},dx}) *
                              $signed({{11{slope_q8[i][10]}},slope_q8[i]});
                    offset_y = product[20:8];
                    interpolated = $signed({1'b0,tunnel_y[i]}) + offset_y;
                    center_at_x = interpolated[7:0];
                    found = 1'b1;
                end
            end
            if (!found) begin
                if ($signed({2'b00,x_pos}) < tunnel_x[0])
                    center_at_x = tunnel_y[0];
                else
                    center_at_x = tunnel_y[point_count-1'b1];
            end
        end
    endfunction

    always @(*) tunnel_center_y = center_at_x(view_x);
    wire [7:0] collision_center_y = center_at_x(9'd94);
    assign collision_center_y_out = collision_center_y;
    assign tunnel_point_count_out = point_count;

    genvar tele_i;
    generate
        for (tele_i = 0; tele_i < 6; tele_i = tele_i + 1) begin : gen_tele_pts
            assign tunnel_points_packed[tele_i*20 +: 20] = {tunnel_x[tele_i], 1'b0, tunnel_y[tele_i]};
        end
    endgenerate

    // 已彻底移除旧版“安全监督拐杖”，由纯片上 Q2.14 神经网络自主决策，同时省下乘法器与 LE
    assign ai_safety_override = 1'b0;
    assign ai_safety_action   = 1'b0;

    function [15:0] normalize_y;
        input [7:0] y_px;
        reg [23:0] scaled;
        begin
            scaled = y_px * 24'd8738 + 24'd32;
            scaled = scaled >> 6;
            if (scaled > 24'd32767) normalize_y = 16'd32767;
            else normalize_y = scaled[15:0];
        end
    endfunction

    function [15:0] normalize_x;
        input signed [10:0] x_px;
        reg signed [11:0] shifted_x;
        reg signed [31:0] scaled;
        begin
            scaled = 0;
            shifted_x = x_px + 11'sd360;
            if (shifted_x <= 0) normalize_x = 16'd0;
            else begin
                scaled = shifted_x * 32'sd1942 + 32'd32;
                scaled = scaled >> 6;
                if (scaled > 32'sd32767) normalize_x = 16'd32767;
                else normalize_x = scaled[15:0];
            end
        end
    endfunction

    function [15:0] normalize_speed;
        input signed [8:0] vy_q4;
        reg signed [23:0] delta;
        reg signed [23:0] result;
        begin
            // SB3 observation: vy/10*0.5 + 0.5; vy_q4 is Q4.
            delta = (vy_q4 * 24'sd1638 + (vy_q4 >= 0 ? 24'sd8 : -24'sd8)) >>> 4;
            result = 24'sd16384 + delta;
            if (result < 0) normalize_speed = 16'd0;
            else if (result > 32767) normalize_speed = 16'd32767;
            else normalize_speed = result[15:0];
        end
    endfunction

    genvar obs_i;
    generate
        for (obs_i=0; obs_i<4; obs_i=obs_i+1) begin : gen_obs_tunnel
            wire [15:0] ox = (obs_i < point_count) ? normalize_x(tunnel_x[obs_i]) : 16'd32767;
            wire [15:0] oy = (obs_i < point_count) ? normalize_y(tunnel_y[obs_i]) : 16'd16384;
            assign ai_observation[(2+obs_i*2)*16 +:16] = ox;
            assign ai_observation[(3+obs_i*2)*16 +:16] = oy;
        end
    endgenerate
    assign ai_observation[0 +:16] = normalize_y(player_y);
    assign ai_observation[16 +:16] = normalize_speed(player_vy);

    reg signed [9:0] vy_candidate;
    reg signed [8:0] vy_next;
    reg signed [12:0] y_next_q4;
    reg signed [12:0] heli_top_q4, heli_bottom_q4, corridor_top_q4, corridor_bottom_q4;
    reg collision_next;
    always @(*) begin
        if (throttle) begin
            if (player_vy > 0) vy_candidate = -10'sd5;
            else vy_candidate = $signed(player_vy) - 10'sd5;
        end else vy_candidate = $signed(player_vy) + 10'sd8;

        if (vy_candidate > MAX_VY_Q4) vy_next = MAX_VY_Q4;
        else if (vy_candidate < -MAX_VY_Q4) vy_next = -MAX_VY_Q4;
        else vy_next = vy_candidate[8:0];

        y_next_q4 = player_y_q4 + {{4{vy_next[8]}},vy_next};
        heli_top_q4 = y_next_q4 - 13'sd256;
        heli_bottom_q4 = y_next_q4 + 13'sd128;
        corridor_top_q4 = ($signed({1'b0,collision_center_y}) - $signed({6'd0,tunnel_half_height})) <<< 4;
        corridor_bottom_q4 = ($signed({1'b0,collision_center_y}) + $signed({6'd0,tunnel_half_height})) <<< 4;
        collision_next = (y_next_q4 < 0) || (y_next_q4 > 13'sd3840) ||
                         (heli_top_q4 < corridor_top_q4) || (heli_bottom_q4 > corridor_bottom_q4);
    end

    wire drop_front = (point_count > 2) && ((tunnel_x[1] - $signed({8'd0,scroll_speed})) < 0);
    wire [3:0] count_after_drop = point_count - (drop_front ? 1'b1 : 1'b0);
    reg [3:0] append_count;
    reg [3:0] count_after_append;
    reg [15:0] lfsr_after_append;
    reg signed [10:0] append_x [0:2];
    reg [7:0] append_y [0:2];
    reg signed [10:0] append_slope [0:2];
    reg signed [10:0] append_work_x;
    reg [7:0] append_work_y;
    reg [15:0] append_work_lfsr;
    reg [6:0] append_work_width;
    reg [7:0] append_work_center;
    integer append_i;
    always @(*) begin
        append_count = 0;
        count_after_append = count_after_drop;
        append_work_x = tunnel_x[point_count-1'b1] - $signed({8'd0,scroll_speed});
        append_work_y = tunnel_y[point_count-1'b1];
        append_work_lfsr = lfsr;
        append_work_width = 0;
        append_work_center = 0;
        lfsr_after_append = lfsr;
        for (append_i=0;append_i<3;append_i=append_i+1) begin
            append_x[append_i] = 11'sd1000;
            append_y[append_i] = 8'd120;
            append_slope[append_i] = 0;
            if ((append_work_x < 11'sd360) && (count_after_append < MAX_POINTS)) begin
                append_work_width = width_from_lfsr(append_work_lfsr);
                append_work_center = center_from_lfsr(append_work_lfsr);
                append_x[append_i] = append_work_x + append_work_width;
                append_y[append_i] = append_work_center;
                append_slope[append_i] = make_slope(
                    $signed({1'b0,append_work_center}) - $signed({1'b0,append_work_y}),
                    append_work_width
                );
                append_work_x = append_x[append_i];
                append_work_y = append_work_center;
                append_work_lfsr = advance_lfsr(append_work_lfsr);
                append_count = append_count + 1'b1;
                count_after_append = count_after_append + 1'b1;
            end
        end
        lfsr_after_append = append_work_lfsr;
    end
    integer i;
    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            player_y_q4 <= START_Y_Q4;
            player_vy <= 0;
            score <= 0;
            game_over <= 0;
            paused <= 0;
            lfsr <= 16'h1ACE;
            point_count <= 4'd2;
            tunnel_x[0] <= 0;   tunnel_y[0] <= 8'd120; slope_q8[0] <= 0;
            tunnel_x[1] <= 180; tunnel_y[1] <= 8'd120; slope_q8[1] <= 0;
            for (i=2;i<MAX_POINTS;i=i+1) begin
                tunnel_x[i] <= 11'sd1000;
                tunnel_y[i] <= 8'd120;
                slope_q8[i] <= 0;
            end
        end else begin
            if (pause_toggle) paused <= ~paused;
            if (restart && game_over) begin
                player_y_q4 <= START_Y_Q4;
                player_vy <= 0;
                score <= 0;
                game_over <= 0;
                paused <= 0;
                lfsr <= 16'h1ACE;
                point_count <= 4'd2;
                tunnel_x[0] <= 0;   tunnel_y[0] <= 8'd120; slope_q8[0] <= 0;
                tunnel_x[1] <= 180; tunnel_y[1] <= 8'd120; slope_q8[1] <= 0;
                for (i=2;i<MAX_POINTS;i=i+1) begin
                    tunnel_x[i] <= 11'sd1000;
                    tunnel_y[i] <= 8'd120;
                    slope_q8[i] <= 0;
                end
            end else if (frame_tick && !paused && !game_over) begin
                player_vy <= vy_next;
                player_y_q4 <= y_next_q4;
                if (score < MAX_SCORE) score <= score + 1'b1;
                if (collision_next) game_over <= 1'b1;

                if (drop_front) begin
                    for (i=0;i<MAX_POINTS-1;i=i+1) begin
                        tunnel_x[i] <= tunnel_x[i+1] - $signed({8'd0,scroll_speed});
                        tunnel_y[i] <= tunnel_y[i+1];
                        slope_q8[i] <= slope_q8[i+1];
                    end
                    point_count <= count_after_drop;
                end else begin
                    for (i=0;i<MAX_POINTS;i=i+1)
                        if (i < point_count) tunnel_x[i] <= tunnel_x[i] - $signed({8'd0,scroll_speed});
                end

                for (i=0;i<3;i=i+1) begin
                    if (i < append_count) begin
                        tunnel_x[count_after_drop+i] <= append_x[i];
                        tunnel_y[count_after_drop+i] <= append_y[i];
                        slope_q8[count_after_drop+i-1'b1] <= append_slope[i];
                    end
                end
                point_count <= count_after_append;
                lfsr <= lfsr_after_append;
            end
        end
    end
endmodule
