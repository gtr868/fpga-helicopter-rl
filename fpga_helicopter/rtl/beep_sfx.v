// ============================================================================
// 模块名称: beep_sfx
// 功能说明: 新起点 V2 板载有源蜂鸣器 (BEEP = PIN_D12, S8050 高电平鸣叫) 游戏音效驱动
//           利用不同节奏的清晰脉冲包络区分游戏事件（避免油门连续尖叫吵耳）：
//             - 坠机报警 (crash_pulse) : 两声警报 "嘀(120ms) - 停(60ms) - 嘀(220ms)"
//             - 难度切换 (diff_pulse)  : 清脆双短音 "嘀(45ms) - 停(45ms) - 嘀(45ms)"
//             - 界面提示 (click_pulse) : 清脆单短音 "嘀(35ms)"（重开/切AI/切HUD/暂停）
// ============================================================================
module beep_sfx #(
    parameter integer CLK_FREQ_HZ = 27_000_000
)(
    input  wire clk,
    input  wire rst_n,
    input  wire crash_pulse,
    input  wire diff_pulse,
    input  wire click_pulse,
    output reg  beep
);

    localparam integer TICKS_PER_MS = CLK_FREQ_HZ / 1000; // 27,000 @ 27MHz
    localparam integer MS_CNT_W     = $clog2(TICKS_PER_MS);

    localparam [1:0] MODE_IDLE  = 2'd0;
    localparam [1:0] MODE_CLICK = 2'd1;
    localparam [1:0] MODE_DIFF  = 2'd2;
    localparam [1:0] MODE_CRASH = 2'd3;

    reg [1:0]          mode;
    reg [MS_CNT_W-1:0] ms_div;
    reg [8:0]          elapsed_ms; // 0..511 ms

    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            mode       <= MODE_IDLE;
            ms_div     <= {MS_CNT_W{1'b0}};
            elapsed_ms <= 9'd0;
            beep       <= 1'b0;
        end else begin
            // 高优先级事件可立即抢占当前音效
            if (crash_pulse) begin
                mode       <= MODE_CRASH;
                ms_div     <= {MS_CNT_W{1'b0}};
                elapsed_ms <= 9'd0;
                beep       <= 1'b1;
            end else if (diff_pulse) begin
                mode       <= MODE_DIFF;
                ms_div     <= {MS_CNT_W{1'b0}};
                elapsed_ms <= 9'd0;
                beep       <= 1'b1;
            end else if (click_pulse && mode != MODE_CRASH) begin
                mode       <= MODE_CLICK;
                ms_div     <= {MS_CNT_W{1'b0}};
                elapsed_ms <= 9'd0;
                beep       <= 1'b1;
            end else if (mode != MODE_IDLE) begin
                if (ms_div == TICKS_PER_MS - 1) begin
                    ms_div <= {MS_CNT_W{1'b0}};
                    elapsed_ms <= elapsed_ms + 1'b1;
                    case (mode)
                        MODE_CLICK: begin
                            if (elapsed_ms >= 9'd34) begin
                                mode <= MODE_IDLE;
                                beep <= 1'b0;
                            end else begin
                                beep <= 1'b1;
                            end
                        end
                        MODE_DIFF: begin
                            if (elapsed_ms < 9'd44) begin
                                beep <= 1'b1;
                            end else if (elapsed_ms < 9'd89) begin
                                beep <= 1'b0;
                            end else if (elapsed_ms < 9'd134) begin
                                beep <= 1'b1;
                            end else begin
                                mode <= MODE_IDLE;
                                beep <= 1'b0;
                            end
                        end
                        MODE_CRASH: begin
                            if (elapsed_ms < 9'd119) begin
                                beep <= 1'b1;
                            end else if (elapsed_ms < 9'd179) begin
                                beep <= 1'b0;
                            end else if (elapsed_ms < 9'd399) begin
                                beep <= 1'b1;
                            end else begin
                                mode <= MODE_IDLE;
                                beep <= 1'b0;
                            end
                        end
                        default: begin
                            mode <= MODE_IDLE;
                            beep <= 1'b0;
                        end
                    endcase
                end else begin
                    ms_div <= ms_div + 1'b1;
                end
            end else begin
                beep <= 1'b0;
            end
        end
    end

endmodule
