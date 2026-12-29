# Quartus Prime 17.0 Step 4 project (helicopter tunnel game, HDMI 720x480)
# Run from fpga_helicopter with:
#   quartus_sh -t create_step4_project.tcl
package require ::quartus::project

project_new -overwrite fpga_helicopter

set_global_assignment -name FAMILY "Cyclone IV E"
set_global_assignment -name DEVICE EP4CE10F17C8
set_global_assignment -name TOP_LEVEL_ENTITY step4_helicopter_game
set_global_assignment -name PROJECT_OUTPUT_DIRECTORY output_files
set_global_assignment -name MIN_CORE_JUNCTION_TEMP 0
set_global_assignment -name MAX_CORE_JUNCTION_TEMP 85
set_global_assignment -name ERROR_CHECK_FREQUENCY_DIVISOR 1
set_global_assignment -name NOMINAL_CORE_SUPPLY_VOLTAGE 1.2V
set_global_assignment -name STRATIX_DEVICE_IO_STANDARD "3.3-V LVCMOS"
set_global_assignment -name RESERVE_ALL_UNUSED_PINS_WEAK_PULLUP "AS INPUT TRI-STATED"

# Shared board support, HDMI transmitter, and Step 4 game modules.
set_global_assignment -name VERILOG_FILE rtl/key_debounce.v
set_global_assignment -name VERILOG_FILE rtl/seg6_driver.v
set_global_assignment -name VERILOG_FILE rtl/bin_to_bcd6.v
set_global_assignment -name VERILOG_FILE rtl/hdmi_pll.v
set_global_assignment -name VERILOG_FILE rtl/tmds_encoder.v
set_global_assignment -name VERILOG_FILE rtl/hdmi_tx.v
set_global_assignment -name VERILOG_FILE rtl/helicopter_game_core.v
set_global_assignment -name VERILOG_FILE rtl/helicopter_renderer.v
set_global_assignment -name VERILOG_FILE rtl/ppo_actor_q214.v
set_global_assignment -name VERILOG_FILE rtl/uart_rx.v
set_global_assignment -name VERILOG_FILE rtl/uart_telemetry.v
set_global_assignment -name VERILOG_FILE rtl/beep_sfx.v
set_global_assignment -name VERILOG_FILE rtl/step4_helicopter_game.v
set_global_assignment -name HEX_FILE step6/weights/layer1_weight.hex
set_global_assignment -name HEX_FILE step6/weights/layer1_bias.hex
set_global_assignment -name HEX_FILE step6/weights/layer2_weight.hex
set_global_assignment -name HEX_FILE step6/weights/layer2_bias.hex
set_global_assignment -name HEX_FILE step6/weights/action_weight.hex
set_global_assignment -name HEX_FILE step6/weights/action_bias.hex
set_global_assignment -name HEX_FILE step6/weights/tanh_lut.hex
set_global_assignment -name SDC_FILE fpga_helicopter.sdc

# 50MHz clock and active-low reset.
set_location_assignment PIN_M2 -to sys_clk
set_location_assignment PIN_M1 -to sys_rst_n

# KEY0..KEY3 (active low).
set_location_assignment PIN_E16 -to key_n[0]
set_location_assignment PIN_E15 -to key_n[1]
set_location_assignment PIN_M15 -to key_n[2]
set_location_assignment PIN_M16 -to key_n[3]

# LED1..LED4.
set_location_assignment PIN_D11 -to led[0]
set_location_assignment PIN_C11 -to led[1]
set_location_assignment PIN_E10 -to led[2]
set_location_assignment PIN_F9  -to led[3]

# Six-digit common-anode display.
set_location_assignment PIN_T15 -to seg_sel[5]
set_location_assignment PIN_R16 -to seg_sel[4]
set_location_assignment PIN_P15 -to seg_sel[3]
set_location_assignment PIN_P16 -to seg_sel[2]
set_location_assignment PIN_N15 -to seg_sel[1]
set_location_assignment PIN_N16 -to seg_sel[0]
set_location_assignment PIN_M11 -to seg_led[0]
set_location_assignment PIN_N12 -to seg_led[1]
set_location_assignment PIN_C9  -to seg_led[2]
set_location_assignment PIN_N13 -to seg_led[3]
set_location_assignment PIN_M10 -to seg_led[4]
set_location_assignment PIN_N11 -to seg_led[5]
set_location_assignment PIN_P11 -to seg_led[6]
set_location_assignment PIN_D9  -to seg_led[7]

# HDMI differential output pairs.
set_location_assignment PIN_B12 -to hdmi_clk_p
set_location_assignment PIN_A12 -to hdmi_clk_n
set_location_assignment PIN_B11 -to hdmi_d_p[0]
set_location_assignment PIN_A11 -to hdmi_d_n[0]
set_location_assignment PIN_B10 -to hdmi_d_p[1]
set_location_assignment PIN_A10 -to hdmi_d_n[1]
set_location_assignment PIN_B9  -to hdmi_d_p[2]
set_location_assignment PIN_A9  -to hdmi_d_n[2]

# 板载 CH340C USB-UART 收发端 (UART1_RX <- CH340 TXD, UART1_TX -> CH340 RXD)
set_location_assignment PIN_N5  -to uart_rxd
set_location_assignment PIN_M7  -to uart_txd

# 板载有源蜂鸣器 (S8050 高电平鸣叫)
set_location_assignment PIN_D12 -to beep

project_close
