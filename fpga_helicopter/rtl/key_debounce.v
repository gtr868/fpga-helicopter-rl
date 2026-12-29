// ============================================================================
// 模块名称: key_debounce
// 功能说明: 多通道按键消抖模块（适配正点原子新起点 V2 低电平有效按键）
//           - 对异步机械按键做两级触发器同步 + 20ms 稳定计数消抖
//           - 输出高电平有效的实时按下状态 key_pressed
//           - 输出单时钟周期的“按下瞬间”脉冲 key_down_pulse
// ============================================================================
module key_debounce #(
    parameter integer NUM_KEYS     = 4,
    parameter integer CLK_FREQ_HZ  = 50_000_000,
    parameter integer DEBOUNCE_MS  = 20
)(
    input  wire                  clk,
    input  wire                  rst_n,
    input  wire [NUM_KEYS-1:0]   key_n,          // 硬件按键输入（低电平按下）
    output reg  [NUM_KEYS-1:0]   key_pressed,    // 消抖后按键状态（1 = 按下）
    output reg  [NUM_KEYS-1:0]   key_down_pulse  // 按下瞬间单周期高脉冲
);

    localparam integer CNT_MAX = (CLK_FREQ_HZ / 1000) * DEBOUNCE_MS - 1;
    localparam integer CNT_W   = $clog2(CNT_MAX + 1);

    // 两级同步器，消除亚稳态并转换为高有效（1 = 按下）
    reg [NUM_KEYS-1:0] key_sync_0;
    reg [NUM_KEYS-1:0] key_sync_1;

    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            key_sync_0 <= {NUM_KEYS{1'b0}};
            key_sync_1 <= {NUM_KEYS{1'b0}};
        end else begin
            key_sync_0 <= ~key_n;
            key_sync_1 <= key_sync_0;
        end
    end

    genvar i;
    generate
        for (i = 0; i < NUM_KEYS; i = i + 1) begin : gen_key_ch
            reg [CNT_W-1:0] cnt;

            always @(posedge clk or negedge rst_n) begin
                if (!rst_n) begin
                    cnt               <= {CNT_W{1'b0}};
                    key_pressed[i]    <= 1'b0;
                    key_down_pulse[i] <= 1'b0;
                end else begin
                    key_down_pulse[i] <= 1'b0;
                    if (key_sync_1[i] != key_pressed[i]) begin
                        if (cnt == CNT_MAX[CNT_W-1:0]) begin
                            cnt            <= {CNT_W{1'b0}};
                            key_pressed[i] <= key_sync_1[i];
                            if (key_sync_1[i] == 1'b1) begin
                                key_down_pulse[i] <= 1'b1;
                            end
                        end else begin
                            cnt <= cnt + 1'b1;
                        end
                    end else begin
                        cnt <= {CNT_W{1'b0}};
                    end
                end
            end
        end
    endgenerate

endmodule
