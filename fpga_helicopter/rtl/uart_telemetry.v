// ============================================================================
// 模块名称: uart_telemetry
// 功能说明: 板载 CH340 USB-UART (PIN_M7) 实时游戏遥测发送模块
//           - 在 27MHz 像素时钟下以 115200 bps (8N1) 每帧发送 32 字节二进制帧
//           - 供电脑端 Pygame 上位机实现“免显示器实时镜像渲染 + 实时波形曲线”
//
// 32 字节帧格式 (大端序):
//   [0]      0xAA 帧头1
//   [1]      0x55 帧头2
//   [2]      flags = {safety_override, ai_mode, debug_view, paused,
//                     game_over, throttle, difficulty[1:0]}
//   [3]      player_y (uint8, 0..240)
//   [4..5]   player_vy_q4 (int16, Q4 竖直速度)
//   [6]      collision_center_y (uint8, 机身处隧道中心 y)
//   [7]      tunnel_half_height (uint8, 40/50/60)
//   [8..10]  score (uint24, 低 20 位有效)
//   [11]     point_count (uint8, 当前隧道拐点数)
//   [12..29] 6 个隧道拐点 (每个 3 字节: x int16 + y uint8)
//   [30]     frame_seq (uint8 帧序号 0..255)
//   [31]     checksum (字节 [2..30] 异或校验)
// ============================================================================
module uart_telemetry #(
    parameter integer CLK_FREQ_HZ = 27_000_000,
    parameter integer BAUD_RATE   = 115_200
)(
    input  wire              clk,
    input  wire              rst_n,
    input  wire              send_trigger,
    input  wire [7:0]        flags,
    input  wire [7:0]        player_y,
    input  wire signed [8:0] player_vy_q4,
    input  wire [7:0]        collision_center_y,
    input  wire [6:0]        tunnel_half_height,
    input  wire [19:0]       score,
    input  wire [3:0]        point_count,
    input  wire              beep_enable,
    input  wire [119:0]      tunnel_points_packed, // 6 x {tx[10:0], 1'b0, ty[7:0]}
    output reg               uart_txd
);

    localparam integer BAUD_DIV = (CLK_FREQ_HZ + (BAUD_RATE / 2)) / BAUD_RATE; // 234 @ 27MHz
    localparam integer DIV_W    = $clog2(BAUD_DIV);

    // 帧快照寄存器，保证同一帧数据原子一致
    reg [7:0]   snap_flags;
    reg [7:0]   snap_y;
    reg [8:0]   snap_vy;
    reg [7:0]   snap_center_y;
    reg [6:0]   snap_half_h;
    reg [19:0]  snap_score;
    reg [3:0]   snap_pt_cnt;
    reg         snap_beep_en;
    reg [119:0] snap_pts;
    reg [7:0]   frame_seq;

    reg         sending;
    reg [4:0]   byte_idx;      // 0..31
    reg [3:0]   bit_idx;       // 0(start), 1..8(data), 9(stop)
    reg [DIV_W-1:0] baud_cnt;
    reg [7:0]   tx_byte_reg;
    reg [7:0]   xor_acc;

    // 从打包总线提取第 k 个隧道点 (k = 0..5)
    wire [10:0] pt0_x = snap_pts[19:9];   wire [7:0] pt0_y = snap_pts[7:0];
    wire [10:0] pt1_x = snap_pts[39:29];  wire [7:0] pt1_y = snap_pts[27:20];
    wire [10:0] pt2_x = snap_pts[59:49];  wire [7:0] pt2_y = snap_pts[47:40];
    wire [10:0] pt3_x = snap_pts[79:69];  wire [7:0] pt3_y = snap_pts[67:60];
    wire [10:0] pt4_x = snap_pts[99:89];  wire [7:0] pt4_y = snap_pts[87:80];
    wire [10:0] pt5_x = snap_pts[119:109];wire [7:0] pt5_y = snap_pts[107:100];

    reg [7:0] next_byte;
    always @(*) begin
        case (byte_idx)
            5'd0:  next_byte = 8'hAA;
            5'd1:  next_byte = 8'h55;
            5'd2:  next_byte = snap_flags;
            5'd3:  next_byte = snap_y;
            5'd4:  next_byte = {8{snap_vy[8]}};
            5'd5:  next_byte = snap_vy[7:0];
            5'd6:  next_byte = snap_center_y;
            5'd7:  next_byte = {1'b0, snap_half_h};
            5'd8:  next_byte = {4'd0, snap_score[19:16]};
            5'd9:  next_byte = snap_score[15:8];
            5'd10: next_byte = snap_score[7:0];
            5'd11: next_byte = {snap_beep_en, 3'd0, snap_pt_cnt};
            5'd12: next_byte = {{5{pt0_x[10]}}, pt0_x[10:8]};
            5'd13: next_byte = pt0_x[7:0];
            5'd14: next_byte = pt0_y;
            5'd15: next_byte = {{5{pt1_x[10]}}, pt1_x[10:8]};
            5'd16: next_byte = pt1_x[7:0];
            5'd17: next_byte = pt1_y;
            5'd18: next_byte = {{5{pt2_x[10]}}, pt2_x[10:8]};
            5'd19: next_byte = pt2_x[7:0];
            5'd20: next_byte = pt2_y;
            5'd21: next_byte = {{5{pt3_x[10]}}, pt3_x[10:8]};
            5'd22: next_byte = pt3_x[7:0];
            5'd23: next_byte = pt3_y;
            5'd24: next_byte = {{5{pt4_x[10]}}, pt4_x[10:8]};
            5'd25: next_byte = pt4_x[7:0];
            5'd26: next_byte = pt4_y;
            5'd27: next_byte = {{5{pt5_x[10]}}, pt5_x[10:8]};
            5'd28: next_byte = pt5_x[7:0];
            5'd29: next_byte = pt5_y;
            5'd30: next_byte = frame_seq;
            5'd31: next_byte = xor_acc;
            default: next_byte = 8'h00;
        endcase
    end

    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            uart_txd      <= 1'b1;
            sending       <= 1'b0;
            byte_idx      <= 5'd0;
            bit_idx       <= 4'd0;
            baud_cnt      <= {DIV_W{1'b0}};
            tx_byte_reg   <= 8'd0;
            xor_acc       <= 8'd0;
            frame_seq     <= 8'd0;
            snap_flags    <= 8'd0;
            snap_y        <= 8'd120;
            snap_vy       <= 9'd0;
            snap_center_y <= 8'd120;
            snap_half_h   <= 7'd50;
            snap_score    <= 20'd0;
            snap_pt_cnt   <= 4'd0;
            snap_beep_en  <= 1'b1;
            snap_pts      <= 120'd0;
        end else if (!sending) begin
            uart_txd <= 1'b1;
            if (send_trigger) begin
                snap_flags    <= flags;
                snap_y        <= player_y;
                snap_vy       <= player_vy_q4;
                snap_center_y <= collision_center_y;
                snap_half_h   <= tunnel_half_height;
                snap_score    <= score;
                snap_pt_cnt   <= point_count;
                snap_beep_en  <= beep_enable;
                snap_pts      <= tunnel_points_packed;
                frame_seq     <= frame_seq + 1'b1;

                sending       <= 1'b1;
                byte_idx      <= 5'd0;
                bit_idx       <= 4'd0;
                baud_cnt      <= {DIV_W{1'b0}};
                tx_byte_reg   <= 8'hAA;
                xor_acc       <= 8'd0;
                uart_txd      <= 1'b0; // Start bit
            end
        end else begin
            if (baud_cnt == BAUD_DIV - 1) begin
                baud_cnt <= {DIV_W{1'b0}};
                if (bit_idx == 4'd9) begin
                    // 当前字节停止位发送完毕
                    if (byte_idx == 5'd31) begin
                        sending  <= 1'b0;
                        uart_txd <= 1'b1;
                    end else begin
                        byte_idx <= byte_idx + 1'b1;
                        bit_idx  <= 4'd0;
                        uart_txd <= 1'b0; // 下一个字节的 Start bit
                    end
                end else begin
                    bit_idx <= bit_idx + 1'b1;
                    if (bit_idx < 4'd8) begin
                        uart_txd <= tx_byte_reg[bit_idx[2:0]];
                    end else begin
                        uart_txd <= 1'b1; // Stop bit
                    end
                end
            end else begin
                baud_cnt <= baud_cnt + 1'b1;
                // 在每个字节 Start bit 的第 1 个周期装入该字节并更新校验和
                if (bit_idx == 4'd0 && baud_cnt == {DIV_W{1'b0}} && byte_idx != 5'd0) begin
                    tx_byte_reg <= next_byte;
                    if (byte_idx >= 5'd2 && byte_idx <= 5'd30) begin
                        xor_acc <= xor_acc ^ next_byte;
                    end
                end
            end
        end
    end

endmodule
