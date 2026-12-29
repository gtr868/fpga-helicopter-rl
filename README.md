# 🚁 FPGA Helicopter RL — Pure On-Chip Q2.14 PPO on Cyclone IV EP4CE10

[![FPGA](https://img.shields.io/badge/FPGA-Altera%20Cyclone%20IV%20EP4CE10-blue)](#hardware-architecture--pinout)
[![Toolchain](https://img.shields.io/badge/Quartus%20Prime-17.0%20Lite-informational)](#quickstart)
[![RL](https://img.shields.io/badge/RL-PPO%20Q2.14%20Pure%20NN-red)](#reinforcement-learning-benchmarks)
[![Release](https://img.shields.io/github/v/release/gtr868/fpga-helicopter-rl?label=Release&color=orange)](https://github.com/gtr868/fpga-helicopter-rl/releases/tag/v1.0.0)
[![License: MIT](https://img.shields.io/badge/License-MIT-green.svg)](LICENSE)

基于 **正点原子新起点 V2（Altera Cyclone IV E `EP4CE10F17C8`）** 开发板实现的**零杜邦线、纯硬件片上强化学习直升机穿洞自主控制系统**。

项目完整打通了 **比特对齐强化学习离线训练（Python + SB3 PPO）→ Q2.14 定点权重导出与离线硬件真考 → FPGA 片上纯神经网络推理加速（无任何人工安全监督规则兜底）→ HDMI 720×480 视频与多板载外设驱动 → 60 Hz CH340 USB-UART 双向遥测镜像上位机 → W25Q16 Flash 断电固化自启** 全栈工程闭环。

<p align="center">
  <img src="docs/report_figs/fig2_1_system_arch.png" width="95%" alt="System Architecture"/>
</p>

---

## ✨ 核心特性 (Highlights)

- **零杜邦线全板载外设（35 引脚）**：HDMI 720×480@59.94 Hz 视频直出、`KEY0~KEY3` 20 ms 消抖控制、`LED1~LED4` 状态与心跳指示、6 位数码管动态扫描（得分/高度切换）、`PIN_D12` 有源蜂鸣器三优先级音效、`CH340` 双向 USB-UART、以及 `Winbond W25Q16` Flash 断电固化开机直启。
- **纯片上定点神经网络推理（零安全监督拐杖）**：`[10 → 32(tanh) → 32(tanh) → 2]` 串行 MAC 状态机 + 40-bit Q3.29 累加器 + 257 点 Q1.15 `tanh` LUT，单帧推理仅耗时 **1,474 周期 ≈ 54.6 μs**（仅占 60 Hz 帧周期的 **0.33%**），全程零浮点运算单元开销。
- **100% Sim-to-Real 比特级对齐**：Python 训练环境 [`rl_lab/fpga_exact_env.py`](rl_lab/fpga_exact_env.py) 与量化评估器 [`rl_lab/eval_fpga_quantized.py`](rl_lab/eval_fpga_quantized.py) 逐位复现 Verilog 的 Q4 物理、16 位 LFSR 隧道序列、Q14 倒数表无除法插值及 Q0.15 观测归一化（单核采样速率高达 **8,300 FPS**）。
- **全难度纯神经网络高胜率（`v4a`）**：引入 `55% HARD / 35% NORMAL / 10% EASY` 多难度抽题 + `65% 当前 + 35% 前方 24px` 前瞻安全中心奖励塑形，在 100 条 FPGA 标准路线下达成 **`EASY 100%` / `NORMAL 100%` / `HARD 94%`**，硬件开机种子 `0x1ACE` 在 HARD 极限测试中跑满 **10,000 / 10,000 帧**，全面超越附加人工安全规则的对照组（88% / 991 帧）。
- **免显示器 PC 串口镜像与实时遥测上位机**：[`rl_lab/fpga_uart_mirror.py`](rl_lab/fpga_uart_mirror.py) 通过板载 CH340（115200 8N1）以 60 Hz 接收 32 字节二进制遥测帧，实现 1:1 画面镜像、高度/安全走廊与速度/油门双路实时波形绘制，并支持向 FPGA 下行发送 `'B'`/`'M'` 动态遥控板载蜂鸣器开关。

---

## 📊 强化学习实测对比 (Reinforcement Learning Benchmarks)

以下所有指标均在 **Q2.14 定点纯神经网络**、**关闭安全监督规则**、每档 **100 条 FPGA LFSR 路线（含硬件开机种子 `0x1ACE`）**、单局上限 `3000` 帧下测得：

| 模型版本 | 训练配置 | EASY (120px/3px) | NORMAL (100px/4px) | HARD (80px/5px) | HARD `0x1ACE` 得分 |
| :--- | :--- | :---: | :---: | :---: | :---: |
| 旧版 `v3` | 仅 NORMAL 档训练（纯 NN） | 99.0% (2970.3) | 95.0% (2851.0) | 14.0% (1229.5) | 981 / 3000 |
| **终版 `v4a`（已部署）** | **从零 + 多难度 + 前瞻居中（纯 NN 无拐杖）** | **100.0% (3000.0)** | **100.0% (3000.0)** | **94.0% (2890.7)** | **3000 / 3000 (极限 10,000!)** |
| `v4a` + 旧安全监督对照 | 叠加人工阈值护栏 | 100.0% (3000.0) | 100.0% (3000.0) | 88.0% (2784.5) | 991 / 3000 (反被规则破坏) |
| 对照 `v4b` | 从零 + 重罚 `-20` + 强居中 `1.0` | 100.0% (3000.0) | 99.0% (2970.2) | 81.0% (2565.9) | 3000 / 3000 |
| 对照 `v4c` | 从 `v3` 课程学习迁移微调 | 100.0% (3000.0) | 100.0% (3000.0) | 79.0% (2617.3) | 3000 / 3000 |

<p align="center">
  <img src="docs/report_figs/fig4_1_rl_training_curves.png" width="95%" alt="RL Training Curves"/>
</p>

<p align="center">
  <img src="docs/report_figs/fig4_2_difficulty_comparison.png" width="88%" alt="Difficulty Benchmark Comparison"/>
</p>

### 上位机实时画面镜像与双路遥测波形（`HARD` 档 `0x1ACE` 丝滑越过原 981 帧急弯 & 突破 3000 帧）

<p align="center">
  <img src="docs/report_figs/fig4_5_ui_v4a_hard_pass981.png" width="49%" alt="HARD Pass 981"/>
  <img src="docs/report_figs/fig4_6_ui_v4a_hard_3000.png" width="49%" alt="HARD 3000"/>
</p>

---

## 🛠️ FPGA 资源与静态时序 (Quartus Prime 17.0 Lite)

目标器件：`EP4CE10F17C8`（全编译 **0 errors**，Slow 1200mV 85°C 全时钟域建立/保持余量全正，`TNS = 0.000 ns`）：

| 指标项 | 实测结果 | 备注 |
| :--- | :--- | :--- |
| 总逻辑单元（LE） | `9,022 / 10,320` (**87.4%**) | 含游戏核 + 渲染 + HDMI + UART + 蜂鸣器 + Q2.14 神经网络 |
| 嵌入式 9-bit 乘法器 | `37 / 46` (**80.4%**) | 串行 MAC 复用 + 无除法线性插值与特征定标 |
| PLL / 用户引脚 | `1 / 2` PLL，**35** 引脚 | 27 MHz 像素时钟 + 135 MHz 5x 串行时钟 |
| Slow 85°C Setup Slack | `clk_pix +2.413 ns` / `clk_5x +3.427 ns` / `sys_clk +11.909 ns` | 所有温度角 `TNS = 0.000 ns` |

<p align="center">
  <img src="docs/report_figs/fig4_3_fpga_resource_timing.png" width="92%" alt="FPGA Resources and Timing"/>
</p>

---

## 🔌 硬件按键与引脚分配 (Hardware Architecture & Pinout)

完整 35 引脚说明见 [`docs/pinout_atk_xqd_v2.md`](docs/pinout_atk_xqd_v2.md)，核心交互如下：

- **`KEY0` (`PIN_E16`)**：人工模式按住上升（油门）/ 坠机后一键重开
- **`KEY1` (`PIN_E15`)**：切换 **人工手玩 (`MANUAL`)** / **片上纯神经网络 (`FPGA AI`)**
- **`KEY2` (`PIN_M15`)**：切换调试轨迹叠加视图，同时切换 6 位数码管显示（当前得分 / 机身高度 Y）
- **`KEY3` (`PIN_M16`)**：短按暂停或继续；长按 1 秒（或坠机界面短按）循环切换 **`EASY / NORMAL / HARD`**
- **`LED1~LED4` (`D11, C11, E10, F9`)**：依次指示油门状态、AI 模式、坠机报警、1 Hz 系统心跳
- **`BEEP` (`PIN_D12`)**：有源蜂鸣器事件音效（坠机双警报 / 换挡双短音 / 按键轻响，支持上位机远程静音）
- **`CH340 UART` (`TX=PIN_M7, RX=PIN_N5`)**：115200 8N1 双向通信（60 Hz 上行遥测 + `'B'/'M'` 下行蜂鸣器控制）

---

## 🚀 快速上手 (Quickstart)

### 1. 直接烧录预编译固件到正点原子新起点 V2（EP4CE10）

```powershell
# 方式 A：JTAG 临时下载（约 3 秒，断电即丢）
quartus_pgm -m JTAG -o "p;fpga_helicopter\output_files\fpga_helicopter.sof"

# 方式 B：固化进板载 W25Q16 Flash（约 15 秒，断电重启秒进游戏）
quartus_pgm -m JTAG -o "ipv;fpga_helicopter\output_files\fpga_helicopter.jic"
```

> 若自行在 Quartus `Convert Programming Files` 重新生成 `.jic`，请务必选择 `EPCS16`、`Active Serial`，并在 `Advanced...` 中勾选 **`Disable EPCS/EPCQ ID check`** 以适配板载华邦 `W25Q16`。

### 2. 启动 PC 端 USB 串口实时镜像与遥测波形上位机（已全面开源）

上位机完整源码位于 [`rl_lab/fpga_uart_mirror.py`](rl_lab/fpga_uart_mirror.py)（基于 Pygame + PySerial），支持串口下拉热扫描、60 Hz 画面 1:1 实时镜像、高度/通道安全边界与速度/油门双路波形、虚拟 LED1~4 以及双向遥控开发板蜂鸣器开关（`'B'`/`'M'`）。

- **方式 A：直接下载免安装 Windows 版 EXE（无需配置 Python）**
  前往 [**GitHub Releases v1.0.0**](https://github.com/gtr868/fpga-helicopter-rl/releases/tag/v1.0.0) 下载 `FPGA-Helicopter-Mirror-v2-win64.exe`，插上开发板 Type-C（CH340 串口）双击即用！
- **方式 B：从源码运行**

```bash
pip install -r requirements.txt

# 连接开发板 CH340 串口实时镜像
python rl_lab/fpga_uart_mirror.py

# 无硬件离线演示模式
python rl_lab/fpga_uart_mirror.py --demo
```

- **方式 C：自行用 PyInstaller 打包独立 EXE**

```powershell
pip install pyinstaller
pyinstaller --noconfirm --onefile --windowed --name "FPGA-Helicopter-Mirror-v2" `
  --add-data "ref_helicopter_rl/assets;ref_helicopter_rl/assets" `
  rl_lab/fpga_uart_mirror.py
```

### 3. 自己复现比特对齐 PPO 强化学习训练与量化导出

```bash
# 训练全难度纯神经网络（建议单线程 DummyVecEnv 跑满 8000+ FPS）
OMP_NUM_THREADS=1 MKL_NUM_THREADS=1 OPENBLAS_NUM_THREADS=1 \
python rl_lab/lesson03_train_pure_ai.py \
  --timesteps 8000000 --n-envs 16 --vec dummy --train-all-diff \
  --center-weight 0.8 --vel-penalty 0.03 --crash-penalty -15.0 \
  --max-steps 600 --ent-coef 0.015 --lr 5e-4 --eval-freq 250000 \
  --out-name ppo_pure_v4a

# 离线硬件逐位同构体检（100 路线，无安全监督）
python rl_lab/eval_fpga_quantized.py --weights fpga_helicopter/step6/weights --routes 100 --difficulty 2
```

---

## 📂 目录结构 (Repository Structure)

```text
fpga-helicopter-rl/
├── fpga_helicopter/             # Quartus Prime 17.0 FPGA 完整工程
│   ├── rtl/                     # 13 个核心 Verilog RTL 模块（游戏核、Q2.14 神经网络、HDMI、UART、蜂鸣器等）
│   ├── step6/weights/           # 终版 v4a 导出的 7 个 Q2.14 .hex 权重 ROM 与 manifest.json
│   ├── output_files/            # 预编译好的 fpga_helicopter.sof 与 W25Q16 固化文件 fpga_helicopter.jic
│   ├── fpga_helicopter.qpf/.qsf/.sdc
│   └── burn_flash_jic.ps1       # 一键转 .jic 并烧录 Flash 脚本
├── rl_lab/                      # 强化学习实验与 PC 上位机套件
│   ├── fpga_exact_env.py        # 与 Verilog 逐位一致的定点物理与前瞻奖励仿真环境
│   ├── lesson03_train_pure_ai.py# 多难度 PPO 训练与双榜 Q2.14 回调真考脚本
│   ├── export_ppo_fpga.py       # SB3 Actor 权重 Q2.14 量化导出脚本
│   ├── eval_fpga_quantized.py   # 片上 Q2.14 推理逐位仿真与百路线评测器
│   ├── fpga_uart_mirror.py      # PC 端 60 Hz 串口实时镜像与双路遥测波形上位机
│   └── runs/                    # 云端 v3 / v4a / v4b / v4c 训练日志与模型归档
├── ref_helicopter_rl/           # 原版参考环境与上位机复用像素字体/精灵资源
├── docs/                        # 新起点 V2 引脚定义表与高清架构/实测图表
├── requirements.txt
└── LICENSE
```

---

## 🙏 致谢与参考 (Acknowledgements)

- 原版强化学习直升机环境与教程灵感来自 [`rossning92/helicopter-rl`](https://github.com/rossning92/helicopter-rl)
- 强化学习训练框架：[Stable-Baselines3](https://github.com/DLR-RM/stable-baselines3) & [Gymnasium](https://github.com/Farama-Foundation/Gymnasium)
- 硬件开发平台：正点原子新起点 V2 FPGA 开发板（Altera Cyclone IV `EP4CE10F17C8`）
