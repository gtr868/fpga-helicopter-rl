// Serial fixed-point PPO actor: 10 -> 32(tanh) -> 32(tanh) -> 2 logits.
// One MAC is reused across neurons; inference completes well before 60 Hz.
module ppo_actor_q214 (
    input  wire         clk,
    input  wire         rst_n,
    input  wire         start,
    input  wire [159:0] observation_q15,
    output reg          action,
    output reg          valid,
    output reg          busy
);
    localparam S_IDLE=3'd0, S_L1_MAC=3'd1, S_L1_TANH=3'd2,
               S_L2_MAC=3'd3, S_L2_TANH=3'd4, S_OUT_MAC=3'd5;
    reg [2:0] state;
    reg [159:0] obs_reg;
    reg signed [15:0] hidden1 [0:31];
    reg signed [15:0] hidden2 [0:31];

    reg [15:0] w1 [0:511];
    reg [15:0] b1 [0:31];
    reg [15:0] w2 [0:1023];
    reg [15:0] b2 [0:31];
    reg [15:0] wo [0:63];
    reg [15:0] bo [0:1];
    reg [15:0] tanh_lut [0:511];

    initial begin
        $readmemh("step6/weights/layer1_weight.hex", w1);
        $readmemh("step6/weights/layer1_bias.hex", b1);
        $readmemh("step6/weights/layer2_weight.hex", w2);
        $readmemh("step6/weights/layer2_bias.hex", b2);
        $readmemh("step6/weights/action_weight.hex", wo);
        $readmemh("step6/weights/action_bias.hex", bo);
        $readmemh("step6/weights/tanh_lut.hex", tanh_lut);
    end

    reg [5:0] neuron;
    reg [5:0] mac_index;
    reg [10:0] weight_addr;
    reg out_neuron;
    reg signed [39:0] accumulator;
    reg signed [39:0] first_logit;

    wire [15:0] obs_feature = obs_reg[mac_index*16 +:16];
    wire signed [16:0] obs_positive = $signed({1'b0,obs_feature});
    wire signed [32:0] l1_product = obs_positive * $signed(w1[weight_addr]);
    wire signed [31:0] l2_product = $signed(hidden1[mac_index]) * $signed(w2[weight_addr]);
    wire signed [31:0] out_product = $signed(hidden2[mac_index]) * $signed(wo[weight_addr]);
    wire signed [39:0] l1_acc_next = accumulator + {{7{l1_product[32]}},l1_product};
    wire signed [39:0] l2_acc_next = accumulator + {{8{l2_product[31]}},l2_product};
    wire signed [39:0] out_acc_next = accumulator + {{8{out_product[31]}},out_product};

    function [8:0] tanh_index;
        input signed [39:0] value_q29;
        reg signed [39:0] shifted;
        begin
            shifted = 40'sd0;
            if (value_q29 <= -40'sd4294967296) tanh_index = 9'd0;
            else if (value_q29 >= 40'sd4294967296) tanh_index = 9'd256;
            else begin
                // 257 entries span [-8,+8] in 1/16 increments.
                shifted = (value_q29 + 40'sd4294967296 + 40'sd16777216) >>> 25;
                tanh_index = shifted[8:0];
            end
        end
    endfunction

    function signed [39:0] bias_to_q29;
        input [15:0] bias_q214;
        begin
            bias_to_q29 = {{9{bias_q214[15]}},bias_q214,15'b0};
        end
    endfunction

    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            state <= S_IDLE;
            obs_reg <= 0;
            neuron <= 0;
            mac_index <= 0;
            weight_addr <= 0;
            out_neuron <= 0;
            accumulator <= 0;
            first_logit <= 0;
            action <= 0;
            valid <= 0;
            busy <= 0;
        end else begin
            valid <= 1'b0;
            case (state)
                S_IDLE: begin
                    busy <= 1'b0;
                    if (start) begin
                        obs_reg <= observation_q15;
                        neuron <= 0;
                        mac_index <= 0;
                        weight_addr <= 0;
                        accumulator <= bias_to_q29(b1[0]);
                        state <= S_L1_MAC;
                        busy <= 1'b1;
                    end
                end
                S_L1_MAC: begin
                    accumulator <= l1_acc_next;
                    if (mac_index == 6'd9) begin
                        mac_index <= 0;
                        state <= S_L1_TANH;
                    end else begin
                        mac_index <= mac_index + 1'b1;
                        weight_addr <= weight_addr + 1'b1;
                    end
                end
                S_L1_TANH: begin
                    hidden1[neuron[4:0]] <= $signed(tanh_lut[tanh_index(accumulator)]);
                    if (neuron == 6'd31) begin
                        neuron <= 0;
                        mac_index <= 0;
                        weight_addr <= 0;
                        accumulator <= bias_to_q29(b2[0]);
                        state <= S_L2_MAC;
                    end else begin
                        neuron <= neuron + 1'b1;
                        weight_addr <= weight_addr + 1'b1;
                        accumulator <= bias_to_q29(b1[neuron + 1'b1]);
                        state <= S_L1_MAC;
                    end
                end
                S_L2_MAC: begin
                    accumulator <= l2_acc_next;
                    if (mac_index == 6'd31) begin
                        mac_index <= 0;
                        state <= S_L2_TANH;
                    end else begin
                        mac_index <= mac_index + 1'b1;
                        weight_addr <= weight_addr + 1'b1;
                    end
                end
                S_L2_TANH: begin
                    hidden2[neuron[4:0]] <= $signed(tanh_lut[tanh_index(accumulator)]);
                    if (neuron == 6'd31) begin
                        neuron <= 0;
                        mac_index <= 0;
                        weight_addr <= 0;
                        out_neuron <= 1'b0;
                        accumulator <= bias_to_q29(bo[0]);
                        state <= S_OUT_MAC;
                    end else begin
                        neuron <= neuron + 1'b1;
                        weight_addr <= weight_addr + 1'b1;
                        accumulator <= bias_to_q29(b2[neuron + 1'b1]);
                        state <= S_L2_MAC;
                    end
                end
                S_OUT_MAC: begin
                    accumulator <= out_acc_next;
                    if (mac_index == 6'd31) begin
                        if (!out_neuron) begin
                            first_logit <= out_acc_next;
                            out_neuron <= 1'b1;
                            mac_index <= 0;
                            weight_addr <= 6'd32;
                            accumulator <= bias_to_q29(bo[1]);
                        end else begin
                            action <= (out_acc_next > first_logit);
                            valid <= 1'b1;
                            busy <= 1'b0;
                            state <= S_IDLE;
                        end
                    end else begin
                        mac_index <= mac_index + 1'b1;
                        weight_addr <= weight_addr + 1'b1;
                    end
                end
                default: begin
                    state <= S_IDLE;
                    busy <= 1'b0;
                end
            endcase
        end
    end
endmodule
