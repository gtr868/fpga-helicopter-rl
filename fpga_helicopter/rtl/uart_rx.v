// ============================================================================
// 模块名称: uart_rx
// 功能说明: 轻量级 UART 接收模块 (115200 bps, 8N1 @ 27MHz)
//           适配正点原子新起点 V2 板载 CH340C (UART1_RX = PIN_N5)
//           两级同步 + 起始位中点验证 + 数据位中点采样，抗干扰强
// ============================================================================
module uart_rx #(
    parameter integer CLK_FREQ_HZ = 27_000_000,
    parameter integer BAUD_RATE   = 115_200
)(
    input  wire       clk,
    input  wire       rst_n,
    input  wire       uart_rxd,
    output reg  [7:0] rx_data,
    output reg        rx_valid
);

    localparam integer BAUD_DIV  = (CLK_FREQ_HZ + (BAUD_RATE / 2)) / BAUD_RATE; // 234 @ 27MHz
    localparam integer HALF_DIV  = BAUD_DIV / 2;                                // 117
    localparam integer DIV_W     = $clog2(BAUD_DIV);

    // 两级同步器消除异步串口亚稳态
    reg rx_s0, rx_s1, rx_s2;
    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            rx_s0 <= 1'b1;
            rx_s1 <= 1'b1;
            rx_s2 <= 1'b1;
        end else begin
            rx_s0 <= uart_rxd;
            rx_s1 <= rx_s0;
            rx_s2 <= rx_s1;
        end
    end

    wire start_edge = rx_s2 && !rx_s1; // 下降沿触发起始位

    localparam [1:0] S_IDLE  = 2'd0;
    localparam [1:0] S_START = 2'd1;
    localparam [1:0] S_DATA  = 2'd2;
    localparam [1:0] S_STOP  = 2'd3;

    reg [1:0]       state;
    reg [DIV_W-1:0] baud_cnt;
    reg [2:0]       bit_idx;
    reg [7:0]       shift_reg;

    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            state     <= S_IDLE;
            baud_cnt  <= {DIV_W{1'b0}};
            bit_idx   <= 3'd0;
            shift_reg <= 8'd0;
            rx_data   <= 8'd0;
            rx_valid  <= 1'b0;
        end else begin
            rx_valid <= 1'b0;
            case (state)
                S_IDLE: begin
                    if (start_edge) begin
                        state    <= S_START;
                        baud_cnt <= {DIV_W{1'b0}};
                    end
                end
                S_START: begin
                    if (baud_cnt == HALF_DIV - 1) begin
                        if (!rx_s1) begin
                            baud_cnt <= {DIV_W{1'b0}};
                            bit_idx  <= 3'd0;
                            state    <= S_DATA;
                        end else begin
                            state <= S_IDLE; // 毛刺干扰，放弃
                        end
                    end else begin
                        baud_cnt <= baud_cnt + 1'b1;
                    end
                end
                S_DATA: begin
                    if (baud_cnt == BAUD_DIV - 1) begin
                        baud_cnt <= {DIV_W{1'b0}};
                        shift_reg[bit_idx] <= rx_s1;
                        if (bit_idx == 3'd7) begin
                            state <= S_STOP;
                        end else begin
                            bit_idx <= bit_idx + 1'b1;
                        end
                    end else begin
                        baud_cnt <= baud_cnt + 1'b1;
                    end
                end
                S_STOP: begin
                    if (baud_cnt == BAUD_DIV - 1) begin
                        state <= S_IDLE;
                        if (rx_s1) begin
                            rx_data  <= shift_reg;
                            rx_valid <= 1'b1;
                        end
                    end else begin
                        baud_cnt <= baud_cnt + 1'b1;
                    end
                end
                default: state <= S_IDLE;
            endcase
        end
    end

endmodule
