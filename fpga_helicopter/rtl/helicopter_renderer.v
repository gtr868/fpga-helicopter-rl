// ============================================================================
// Compact pixel-art renderer for the 360x240 helicopter game viewport.
// The HDMI top doubles each logical pixel to 720x480.
// ============================================================================
module helicopter_renderer (
    input  wire       active,
    input  wire [8:0] gx,
    input  wire [7:0] gy,
    input  wire [7:0] tunnel_center_y,
    input  wire [6:0] tunnel_half_height,
    input  wire [7:0] player_y,
    input  wire signed [8:0] player_vy_q4,
    input  wire [127:0] trail_history,
    input  wire [4:0] trail_count,
    input  wire [19:0] score,
    input  wire       game_over,
    input  wire       paused,
    input  wire       throttle,
    input  wire       debug_view,
    output reg  [7:0] rgb_r,
    output reg  [7:0] rgb_g,
    output reg  [7:0] rgb_b
);

    wire [8:0] tunnel_top = ({1'b0,tunnel_center_y} >= {2'b00,tunnel_half_height})
                          ? ({1'b0, tunnel_center_y} - {2'b00,tunnel_half_height}) : 9'd0;
    wire [8:0] tunnel_bottom = {1'b0, tunnel_center_y} + {2'b00,tunnel_half_height};
    wire in_wall = ({1'b0, gy} < tunnel_top) || ({1'b0, gy} > tunnel_bottom);
    wire [8:0] wall_depth = ({1'b0, gy} < tunnel_top)
                           ? (tunnel_top - {1'b0, gy})
                           : (({1'b0, gy} > tunnel_bottom)
                              ? ({1'b0, gy} - tunnel_bottom) : 9'd0);

    wire signed [9:0] dx = $signed({1'b0, gx}) - 10'sd90;
    wire signed [9:0] dy = $signed({1'b0, gy}) - $signed({1'b0, player_y});
    wire [9:0] abs_dx = dx[9] ? -dx : dx;
    wire [9:0] abs_dy = dy[9] ? -dy : dy;

    wire [9:0] abs_speed = player_vy_q4[8]
                         ? -$signed({player_vy_q4[8],player_vy_q4})
                         : $signed({1'b0,player_vy_q4});
    wire [7:0] arrow_length = (abs_speed[8:2] > 6'd22) ? 8'd22 : {2'b00,abs_speed[7:2]};
    wire signed [9:0] arrow_end_y = $signed({1'b0,player_y}) +
                                    (player_vy_q4[8] ? -$signed({2'b00,arrow_length}) :
                                                       $signed({2'b00,arrow_length}));
    wire signed [9:0] arrow_dy = $signed({1'b0,gy}) - arrow_end_y;
    wire [9:0] arrow_abs_dy = arrow_dy[9] ? -arrow_dy : arrow_dy;

    wire helicopter_body = (abs_dx <= 10'd10) && (abs_dy <= 10'd3);
    wire helicopter_nose = (dx >= 10'sd10) && (dx <= 10'sd16) && (abs_dy <= 10'd1);
    wire helicopter_tail = (dx >= -10'sd17) && (dx <= -10'sd11) && (abs_dy <= 10'd1);
    wire helicopter_rotor = (dx >= -10'sd5) && (dx <= 10'sd8) &&
                            (dy >= -10'sd9) && (dy <= -10'sd6);
    wire helicopter_gear = (abs_dx <= 10'd5) && (dy >= 10'sd4) && (dy <= 10'sd6);
    wire signed [9:0] gameover_dx = $signed({1'b0, gx}) - 10'sd180;
    wire signed [9:0] gameover_dy = $signed({1'b0, gy}) - 10'sd120;
    wire [9:0] gameover_abs_x = gameover_dx[9] ? -gameover_dx : gameover_dx;
    wire [9:0] gameover_abs_y = gameover_dy[9] ? -gameover_dy : gameover_dy;
    wire gameover_mark = (gameover_abs_x <= 10'd11) &&
                         ((gameover_abs_x == gameover_abs_y) ||
                          (gameover_abs_x + gameover_abs_y == 10'd1));

    wire [7:0] star_hash = {gx[3:0], gy[3:0]} ^ score[7:0] ^
                           {gy[4:0], gx[2:0]};
    wire star_pixel = (star_hash == 8'hA5) || (star_hash == 8'h5A);

    integer trail_i;
    reg trail_pixel;
    reg [7:0] trail_sample_y;
    always @(*) begin
        trail_pixel = 1'b0;
        trail_sample_y = 8'd0;
        for (trail_i=1; trail_i<16; trail_i=trail_i+1) begin
            trail_sample_y = trail_history[trail_i*8 +: 8];
            if ((trail_i < trail_count) && (gx == (9'd90 - trail_i*2)) &&
                ({1'b0,gy} >= (trail_sample_y >= 8'd2 ? {1'b0,trail_sample_y} - 9'd2 : 9'd0)) &&
                ({1'b0,gy} <= ({1'b0,trail_sample_y} + 9'd2)))
                trail_pixel = 1'b1;
        end
    end

    always @(*) begin
        rgb_r = 8'd0;
        rgb_g = 8'd0;
        rgb_b = 8'd0;

        if (active) begin
            // Gold tunnel walls with four shaded bands.
            if (in_wall) begin
                if (wall_depth < 9'd7) begin
                    rgb_r = 8'd148; rgb_g = 8'd115; rgb_b = 8'd24;
                end else if (wall_depth < 9'd17) begin
                    rgb_r = 8'd133; rgb_g = 8'd102; rgb_b = 8'd21;
                end else if (wall_depth < 9'd36) begin
                    rgb_r = 8'd118; rgb_g = 8'd89; rgb_b = 8'd18;
                end else begin
                    rgb_r = 8'd103; rgb_g = 8'd76; rgb_b = 8'd15;
                end
            end else begin
                rgb_r = 8'd58; rgb_g = 8'd0; rgb_b = 8'd109;
                if (star_pixel) begin
                    rgb_r = 8'd255; rgb_g = 8'd187; rgb_b = 8'd255;
                end
            end

            // Small HUD strip and optional position/speed bars.
            if (debug_view && gy < 8'd3) begin
                rgb_r = 8'd18; rgb_g = 8'd14; rgb_b = 8'd30;
                if (gx < 9'd90)
                    rgb_g = throttle ? 8'd220 : 8'd70;
                // Keep the comparison 9-bit wide; shifting the 8-bit input
                // directly would wrap for player_y values above 127.
                if ((gx >= 9'd92) && ((gx - 9'd92) < {player_y, 1'b0})) begin
                    rgb_r = 8'd45; rgb_g = 8'd170; rgb_b = 8'd235;
                end
            end

            if (debug_view && gy >= 8'd8 && gy < 8'd12 && gx >= 9'd280 && gx < 9'd340) begin
                if ((gx - 9'd280) < (player_y >> 2)) begin
                    rgb_r = 8'd40; rgb_g = 8'd220; rgb_b = 8'd120;
                end else begin
                    rgb_r = 8'd25; rgb_g = 8'd35; rgb_b = 8'd45;
                end
            end

            // Optional recent flight path and velocity vector, enabled by KEY2.
            if (debug_view && trail_pixel) begin
                rgb_r = 8'd245; rgb_g = 8'd35; rgb_b = 8'd45;
            end
            if (debug_view && (player_vy_q4 != 0) && gx >= 9'd88 && gx <= 9'd92 &&
                ((player_vy_q4[8] && gy <= player_y && gy >= arrow_end_y[7:0]) ||
                 (!player_vy_q4[8] && gy >= player_y && gy <= arrow_end_y[7:0]))) begin
                rgb_r = 8'd30; rgb_g = 8'd255; rgb_b = 8'd80;
            end
            if (debug_view && (player_vy_q4 != 0) && arrow_abs_dy <= 10'd2 &&
                ((player_vy_q4[8] && gx >= 9'd86 && gx <= 9'd94 && gy == arrow_end_y[7:0]) ||
                 (!player_vy_q4[8] && gx >= 9'd86 && gx <= 9'd94 && gy == arrow_end_y[7:0]))) begin
                rgb_r = 8'd30; rgb_g = 8'd255; rgb_b = 8'd80;
            end

            // Draw a bright, simple helicopter silhouette over the corridor.
            if (helicopter_body) begin
                rgb_r = 8'd0; rgb_g = 8'd235; rgb_b = 8'd90;
            end
            if (helicopter_nose || helicopter_tail || helicopter_gear) begin
                rgb_r = 8'd235; rgb_g = 8'd235; rgb_b = 8'd220;
            end
            if (helicopter_rotor) begin
                rgb_r = 8'd255; rgb_g = 8'd220; rgb_b = 8'd40;
            end

            if (paused && gy >= 8'd116 && gy <= 8'd124 && gx >= 9'd174 && gx <= 9'd186) begin
                rgb_r = 8'd255; rgb_g = 8'd180; rgb_b = 8'd0;
            end
            if (game_over && gameover_mark) begin
                rgb_r = 8'd255; rgb_g = 8'd25; rgb_b = 8'd25;
            end
        end
    end

endmodule
