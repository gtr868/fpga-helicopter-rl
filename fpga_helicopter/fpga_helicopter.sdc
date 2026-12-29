# 50MHz 板载有源晶振时钟约束 (20.000 ns)
create_clock -name sys_clk -period 20.000 [get_ports {sys_clk}]

# 自动推导 PLL 时钟 (27MHz 像素时钟 & 135MHz 5x 串行时钟)
derive_pll_clocks
derive_clock_uncertainty

# 异步按键、复位、LED、数码管及 HDMI 输出端口约束
set_false_path -from [get_ports {sys_rst_n key_n[*] uart_rxd}]
set_false_path -to   [get_ports {led[*] seg_sel[*] seg_led[*] hdmi_clk_p hdmi_clk_n hdmi_d_p[*] hdmi_d_n[*] uart_txd beep}]

# These bus crossings intentionally pass through two-stage synchronizers.
# Do not constrain the asynchronous first-stage D paths as ordinary timed
# paths; the receiving second stages remain analyzed on their local clocks.
set_false_path -from [get_registers {*u_key_debounce|key_pressed[*]}] -to [get_registers {key_meta[*]}]
set_false_path -from [get_registers {*u_game_core|score[*]}] -to [get_registers {score_meta[*]}]
set_false_path -from [get_registers {*u_game_core|player_y_q4[*]}] -to [get_registers {player_y_meta_sys[*]}]
set_false_path -from [get_registers {debug_view}] -to [get_registers {debug_view_meta_sys}]
