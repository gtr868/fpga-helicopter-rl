# Quartus Prime 17.0 工程创建与引脚约束脚本 (正点原子新起点 V2 - EP4CE10F17C8)
package require ::quartus::project

project_new -overwrite fpga_helicopter

set_global_assignment -name FAMILY "Cyclone IV E"
set_global_assignment -name DEVICE EP4CE10F17C8
set_global_assignment -name TOP_LEVEL_ENTITY step2_board_test
set_global_assignment -name PROJECT_OUTPUT_DIRECTORY output_files
set_global_assignment -name MIN_CORE_JUNCTION_TEMP 0
set_global_assignment -name MAX_CORE_JUNCTION_TEMP 85
set_global_assignment -name ERROR_CHECK_FREQUENCY_DIVISOR 1
set_global_assignment -name NOMINAL_CORE_SUPPLY_VOLTAGE 1.2V
set_global_assignment -name STRATIX_DEVICE_IO_STANDARD "3.3-V LVCMOS"

# 避免未用引脚悬空引发干扰（新起点常用三态输入上拉）
set_global_assignment -name RESERVE_ALL_UNUSED_PINS_WEAK_PULLUP "AS INPUT TRI-STATED"

# 源文件与时序约束
set_global_assignment -name VERILOG_FILE rtl/key_debounce.v
set_global_assignment -name VERILOG_FILE rtl/bin_to_bcd6.v
set_global_assignment -name VERILOG_FILE rtl/seg6_driver.v
set_global_assignment -name VERILOG_FILE rtl/step2_board_test.v
set_global_assignment -name SDC_FILE fpga_helicopter.sdc

# ----------------------------------------------------------------------------
# 引脚约束 (严格对应用户提供的 新起点 V2 原理图)
# ----------------------------------------------------------------------------
# 时钟与复位
set_location_assignment PIN_M2 -to sys_clk
set_location_assignment PIN_M1 -to sys_rst_n

# 按键 KEY0 ~ KEY3 (低电平有效)
set_location_assignment PIN_E16 -to key_n[0]
set_location_assignment PIN_E15 -to key_n[1]
set_location_assignment PIN_M15 -to key_n[2]
set_location_assignment PIN_M16 -to key_n[3]

# LED1 ~ LED4 (高电平点亮)
set_location_assignment PIN_D11 -to led[0]
set_location_assignment PIN_C11 -to led[1]
set_location_assignment PIN_E10 -to led[2]
set_location_assignment PIN_F9  -to led[3]

# 6 位数码管位选 (S8550 PNP 低电平有效)
# 默认把 CH1 放到最高位 seg_sel[5]，按 KEY2 显示 "123456" 即可肉眼确认左右顺序
set_location_assignment PIN_T15 -to seg_sel[5]
set_location_assignment PIN_R16 -to seg_sel[4]
set_location_assignment PIN_P15 -to seg_sel[3]
set_location_assignment PIN_P16 -to seg_sel[2]
set_location_assignment PIN_N15 -to seg_sel[1]
set_location_assignment PIN_N16 -to seg_sel[0]

# 6 位数码管段选 {dp, g, f, e, d, c, b, a} (低电平有效)
set_location_assignment PIN_M11 -to seg_led[0]
set_location_assignment PIN_N12 -to seg_led[1]
set_location_assignment PIN_C9  -to seg_led[2]
set_location_assignment PIN_N13 -to seg_led[3]
set_location_assignment PIN_M10 -to seg_led[4]
set_location_assignment PIN_N11 -to seg_led[5]
set_location_assignment PIN_P11 -to seg_led[6]
set_location_assignment PIN_D9  -to seg_led[7]

project_close
