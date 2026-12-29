# 正点原子新起点 V2（EP4CE10F17C8）引脚与电路速查表

> 来源：用户提供的官方原理图 PDF（2021/7/1，芯片 `EP4CE10F17C8`）。

## 1. 时钟与复位

| 信号名 | FPGA 引脚 | 有效电平 / 说明 |
| :--- | :--- | :--- |
| `FPGA_CLK` | `PIN_M2` | 50MHz 有源晶振输入（`CLK2`） |
| `RESET` | `PIN_M1` | **低电平有效**（10K 上拉，按下接地） |

## 2. 机械按键（`KEY0 ~ KEY3`）

| 信号名 | FPGA 引脚 | 有效电平 / 分配用途 |
| :--- | :--- | :--- |
| `KEY0` | `PIN_E16` | **低电平有效** — 油门上升（按住上升，松开下落；坠机后重开） |
| `KEY1` | `PIN_E15` | **低电平有效** — 模式切换（手动驾驶 ↔ FPGA 内置 AI 自动驾驶） |
| `KEY2` | `PIN_M15` | **低电平有效** — HUD 调试视图 / 6 位数码管显示视图切换 |
| `KEY3` | `PIN_M16` | **低电平有效** — 暂停/继续 或 难度切换 |

## 3. 用户 LED（`LED1 ~ LED4`）

| 原理图元件 / 丝印 | 原理图网络名 | FPGA 引脚 | 驱动方式 / 分配用途 |
| :--- | :--- | :--- | :--- |
| `LED1` / `DS0` | `LED0` | `PIN_D11` | **高电平点亮** — 油门状态灯（`action == 1` 时亮） |
| `LED2` / `DS1` | `LED1` | `PIN_C11` | **高电平点亮** — AI 托管指示灯（亮 = AI 模式） |
| `LED3` / `DS2` | `LED2` | `PIN_E10` | **高电平点亮** — 碰撞预警 / 坠机指示 |
| `LED4` / `DS3` | `LED3` | `PIN_F9` | **高电平点亮** — 系统 1Hz 心跳灯 |

## 4. 6 位数码管（`LEDSEG030-6`，共阳极）

- **位选信号**：通过 `S8550` PNP 三极管驱动，**低电平有效**（`0` 选中对应位）。
- **段选信号**：串接 `100Ω` 限流电阻接共阳极数码管阴极，**低电平有效**（`0` 点亮对应笔段）。

| 信号名 | FPGA 引脚 | 说明 |
| :--- | :--- | :--- |
| `LEDSEG_CH1` | `PIN_T15` | 位选 1（`DIG1`） |
| `LEDSEG_CH2` | `PIN_R16` | 位选 2（`DIG2`） |
| `LEDSEG_CH3` | `PIN_P15` | 位选 3（`DIG3`） |
| `LEDSEG_CH4` | `PIN_P16` | 位选 4（`DIG4`） |
| `LEDSEG_CH5` | `PIN_N15` | 位选 5（`DIG5`） |
| `LEDSEG_CH6` | `PIN_N16` | 位选 6（`DIG6`） |
| `LEDSEG_A` | `PIN_M11` | 段 a |
| `LEDSEG_B` | `PIN_N12` | 段 b |
| `LEDSEG_C` | `PIN_C9` | 段 c |
| `LEDSEG_D` | `PIN_N13` | 段 d |
| `LEDSEG_E` | `PIN_M10` | 段 e |
| `LEDSEG_F` | `PIN_N11` | 段 f |
| `LEDSEG_G` | `PIN_P11` | 段 g |
| `LEDSEG_DOT` | `PIN_D9` | 小数点 dp |

## 5. HDMI 接口（仅支持输出）

| 信号名 | FPGA 引脚 | 说明 |
| :--- | :--- | :--- |
| `HDMI_FCLK_P` / `HDMI_FCLK_N` | `PIN_B12` / `PIN_A12` | TMDS 时钟通道 |
| `HDMI_FD0_P` / `HDMI_FD0_N` | `PIN_B11` / `PIN_A11` | TMDS 数据通道 0（蓝色 + 同步） |
| `HDMI_FD1_P` / `HDMI_FD1_N` | `PIN_B10` / `PIN_A10` | TMDS 数据通道 1（绿色） |
| `HDMI_FD2_P` / `HDMI_FD2_N` | `PIN_B9` / `PIN_A9` | TMDS 数据通道 2（红色） |
| `HDMI_HPD` | `PIN_D4` | 热插拔检测 |
| `HDMI_SCL` / `HDMI_SDA` | `PIN_E9` / `PIN_E8` | DDC I2C 接口 |

## 6. 其他板载可用资源（免杜邦线）

| 信号名 | FPGA 引脚 | 说明 |
| :--- | :--- | :--- |
| `UART1_RX` | `PIN_N5` | 板载 CH340C TXD → FPGA 接收 |
| `UART1_TX` | `PIN_M7` | FPGA 发送 → 板载 CH340C RXD |
| `BEEP` | `PIN_D12` | 有源/无源蜂鸣器（S8050 高电平驱动） |
