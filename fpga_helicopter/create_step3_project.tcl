# Quartus Prime 17.0 Step 3 工程脚本 (HDMI 720x480@60Hz 彩色测试)
package require ::quartus::project

project_new -overwrite fpga_helicopter

set_global_assignment -name FAMILY "Cyclone IV E"
set_global_assignment -name DEVICE EP4CE10F17C8
set_global_assignment -name TOP_LEVEL_ENTITY step3_hdmi_test
set_global_assignment -name PROJECT_OUTPUT_DIRECTORY output_files
set_global_assignment -name MIN_CORE_JUNCTION_TEMP 0
set_global_assignment -name MAX_CORE_JUNCTION_TEMP 85
set_global_assignment -name ERROR_CHECK_FREQUENCY_DIVISOR 1
set_global_assignment -name NOMINAL_CORE_SUPPLY_VOLTAGE 1.2V
set_global_assignment -name STRATIX_DEVICE_IO_STANDARD "3.3-V LVCMOS"
set_global_assignment -name RESERVE_ALL_UNUSED_PINS_WEAK_PULLUP "AS INPUT TRI-STATED"

# 源文件
set_global_assignment -name VERILOG_FILE rtl/key_debounce.v
set_global_assignment -name VERILOG_FILE rtl/seg6_driver.v
set_global_assignment -name VERILOG_FILE rtl/hdmi_pll.v
set_global_assignment -name VERILOG_FILE rtl/tmds_encoder.v
set_global_assignment -name VERILOG_FILE rtl/hdmi_tx.v
set_global_assignment -name VERILOG_FILE rtl/step3_hdmi_test.v
set_global_assignment -name SDC_FILE fpga_helicopter.sdc

# 时钟与复位
set_location_assignment PIN_M2 -to sys_clk
set_location_assignment PIN_M1 -to sys_rst_n

# 按键 KEY0 ~ KEY3
set_location_assignment PIN_E16 -to key_n[0]
set_location_assignment PIN_E15 -to key_n[1]
set_location_assignment PIN_M15 -to key_n[2]
set_location_assignment PIN_M16 -to key_n[3]

# LED1 ~ LED4
set_location_assignment PIN_D11 -to led[0]
set_location_assignment PIN_C11 -to led[1]
set_location_assignment PIN_E10 -to led[2]
set_location_assignment PIN_F9  -to led[3]

# 6 位数码管 (已实测 "123456" 顺序完全正确)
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

# HDMI 输出接口 (新起点 V2 原理图)
set_location_assignment PIN_B12 -to hdmi_clk_p
set_location_assignment PIN_A12 -to hdmi_clk_n
set_location_assignment PIN_B11 -to hdmi_d_p[0]
set_location_assignment PIN_A11 -to hdmi_d_n[0]
set_location_assignment PIN_B10 -to hdmi_d_p[1]
set_location_assignment PIN_A10 -to hdmi_d_n[1]
set_location_assignment PIN_B9  -to hdmi_d_p[2]
set_location_assignment PIN_A9  -to hdmi_d_n[2]

project_close
