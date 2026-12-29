<div align="center">

# 🚁 FPGA Helicopter RL

**基于 Cyclone IV `EP4CE10` FPGA 的纯片上 Q2.14 定点强化学习直升机自主控制系统**  
*零杜邦线 · 零浮点单元 · 零安全规则拐杖 · 单帧推理仅 **54.6 μs***

<p>
  <a href="README.md">English</a> &nbsp;|&nbsp; <b>简体中文</b>
</p>

[![FPGA](https://img.shields.io/badge/FPGA-Altera%20Cyclone%20IV%20EP4CE10-0071C5?style=flat-square)](#硬件按键与引脚分配)
[![Inference](https://img.shields.io/badge/片上推理-54.6%20%CE%BCs%20(Q2.14)-brightgreen?style=flat-square)](#fpga-资源与静态时序)
[![HARD Pass Rate](https://img.shields.io/badge/HARD%2080px-94%25%20纯神经网络-red?style=flat-square)](#强化学习实测对比)
[![Release](https://img.shields.io/github/v/release/gtr868/fpga-helicopter-rl?style=flat-square&color=orange)](https://github.com/gtr868/fpga-helicopter-rl/releases/tag/v1.0.0)
[![License: MIT](https://img.shields.io/badge/License-MIT-blue?style=flat-square)](LICENSE)
[![Stars](https://img.shields.io/github/stars/gtr868/fpga-helicopter-rl?style=flat-square&color=yellow)](https://github.com/gtr868/fpga-helicopter-rl/stargazers)

<br/>

<img src="docs/assets/demo_hard_v4a.gif" width="92%" alt="EP4CE10 纯片上 Q2.14 困难档实测动图"/>

<sub><b>Q2.14 硬件逐位同构演示（HARD 80 px 窄道、5 px/帧、开机种子 <code>0x1ACE</code>）：</b>纯片上 PPO 神经网络（<code>SAFETY: OFF</code> 无安全护栏）丝滑切弯冲过原 981 帧双峰急转弯，右侧同步跳动 60 Hz 双路遥测曲线。</sub>

</div>

---

## ✨ 核心特性

基于 **正点原子新起点 V2（Altera Cyclone IV E `EP4CE10F17C8`）** 开发板，完整打通 **比特对齐强化学习训练 → Q2.14 定点量化真考 → FPGA 片上纯神经网络加速 → HDMI 720×480 视频与板载外设驱动 → 60 Hz 双向 USB-UART 遥测镜像上位机 → W25Q16 Flash 断电固化自启** 全栈工程闭环：

| 核心亮点 | 实测指标 |
| :--- | :--- |
| **零杜邦线全板载外设** | 仅用 35 引脚驱动 HDMI、KEY0~3、LED1~4、6 位数码管、有源蜂鸣器、CH340 串口、W25Q16 Flash |
| **片上纯神经网络耗时** | **1,474 周期 @ 27 MHz = `54.6 μs`**（仅占 60 Hz 帧周期 `0.33%`，实时余量 > 300×） |
| **纯神经网络 100 路线通关率** | **EASY `100%`** · **NORMAL `100%`** · **HARD `94%`**（超越加安全规则对照组 `88%`！） |
| **HARD 极限耐久（开机种子 `0x1ACE`）** | 连续稳定飞行 **`10,000 / 10,000` 帧**（旧版 `v3` 在 981 帧坠机） |
| **比特对齐云端采样速度** | 单核 **`8,300 FPS`**（Python 仿真与 Verilog 硬件 Sim-to-Real 误差为 0） |

---

## 🧠 系统架构

<p align="center">
  <img src="docs/report_figs/fig2_1_system_arch.png" width="95%" alt="系统总体硬件与信号处理架构图"/>
</p>

- **无除法定点隧道插值**：16 位最大周期 LFSR（$x^{16}+x^{14}+x^{13}+x^{11}+1$，初始种子 `0x1ACE`）配合 41 项 Q14 倒数查表，把昂贵的可变除法转化为单周期移位乘加。
- **片上 Q2.14 串行 MAC 推理核 (`ppo_actor_q214.v`)**：`10 → 32(tanh) → 32(tanh) → 2` 三层网络，7 个 `.hex` ROM + 40 位 Q3.29 累加器 + 257 点 Q1.15 `tanh` 查表 + 确定性 `argmax`，彻底拔除人工安全监督拐杖。

---

## 📊 强化学习实测对比

以下所有指标均在 **Q2.14 定点纯神经网络**、**关闭安全监督规则**、每档 **100 条 FPGA LFSR 路线（含硬件开机种子 `0x1ACE`）** 下测得：

| 模型版本 | 训练流派 | EASY (120px/3px) | NORMAL (100px/4px) | HARD (80px/5px) | HARD `0x1ACE` 得分 |
| :--- | :--- | :---: | :---: | :---: | :---: |
| 旧版 `v3` | 仅 NORMAL 档训练（纯 NN） | 99.0% (2970.3) | 95.0% (2851.0) | 14.0% (1229.5) | 981 / 3000 |
| **终版 `v4a`（已部署）** | **从零 + 多难度 + 前瞻居中（纯 NN 无拐杖）** | **100.0% (3000.0)** | **100.0% (3000.0)** | **94.0% (2890.7)** | **3000 / 3000 (极限 10,000!)** |
| `v4a` + 旧安全监督对照 | 叠加人工阈值护栏 | 100.0% (3000.0) | 100.0% (3000.0) | 88.0% (2784.5) | 991 / 3000 (反被规则破坏) |
| 对照 `v4b` | 从零 + 重罚 `-20` + 强居中 `1.0` | 100.0% (3000.0) | 99.0% (2970.2) | 81.0% (2565.9) | 3000 / 3000 |
| 对照 `v4c` | 从 `v3` 课程学习迁移微调 | 100.0% (3000.0) | 100.0% (3000.0) | 79.0% (2617.3) | 3000 / 3000 |

<p align="center">
  <img src="docs/report_figs/fig4_1_rl_training_curves.png" width="95%" alt="RL 训练曲线"/>
</p>

<p align="center">
  <img src="docs/report_figs/fig4_2_difficulty_comparison.png" width="88%" alt="三档通关率对比"/>
</p>

---

## 🛠️ FPGA 资源与静态时序

Quartus Prime 17.0 Lite 全编译 **0 errors**，Slow 1200mV 85°C 全时钟域建立/保持余量全正（`TNS = 0.000 ns`）：

| 指标项 | 实测结果 | 备注 |
| :--- | :--- | :--- |
| 总逻辑单元（LE） | `9,022 / 10,320` (**87.4%**) | 含游戏核 + 渲染 + HDMI + UART + 蜂鸣器 + Q2.14 神经网络 |
| 嵌入式 9-bit 乘法器 | `37 / 46` (**80.4%**) | 串行 MAC 复用 + 无除法线性插值与特征定标 |
| PLL / 用户引脚 | `1 / 2` PLL，**35** 引脚 | 27 MHz 像素时钟 + 135 MHz 5x 串行时钟 |
| Slow 85°C Setup Slack | `clk_pix +2.413 ns` / `clk_5x +3.427 ns` / `sys_clk +11.909 ns` | 所有温度角 `TNS = 0.000 ns` |

<p align="center">
  <img src="docs/report_figs/fig4_3_fpga_resource_timing.png" width="92%" alt="FPGA 资源与时序"/>
</p>

---

## 🔌 硬件按键与引脚分配

完整 35 引脚定义表见 [`docs/pinout_atk_xqd_v2.md`](docs/pinout_atk_xqd_v2.md)：

- **`KEY0` (`PIN_E16`)**：人工模式按住上升（油门）/ 坠机后一键重开
- **`KEY1` (`PIN_E15`)**：切换 **人工手玩 (`MANUAL`)** / **片上纯神经网络 (`FPGA AI`)**
- **`KEY2` (`PIN_M15`)**：切换调试轨迹叠加视图，同时切换 6 位数码管显示（当前得分 / 机身高度 Y）
- **`KEY3` (`PIN_M16`)**：短按暂停或继续；长按 1 秒（或坠机界面短按）循环切换 **`EASY / NORMAL / HARD`**
- **`LED1~LED4` (`D11, C11, E10, F9`)**：油门状态 · AI 模式 · 坠机报警 · 1 Hz 系统心跳
- **`BEEP` (`PIN_D12`)**：有源蜂鸣器三优先级事件音效，支持上位机发 `'B'`/`'M'` 远程开关静音
- **`CH340 UART` (`TX=PIN_M7, RX=PIN_N5`)**：115200 8N1 双向通信（60 Hz 32 字节二进制遥测帧，实测 0 校验错、0 丢帧）

---

## 🚀 快速上手

### 1. 免硬件 10 秒体验 PC 遥测镜像上位机（已全面开源）
上位机完整源码在 [`rl_lab/fpga_uart_mirror.py`](rl_lab/fpga_uart_mirror.py)，也可直接在 [**GitHub Releases v1.0.0**](https://github.com/gtr868/fpga-helicopter-rl/releases/tag/v1.0.0) 下载免安装 Windows 版 `FPGA-Helicopter-Mirror-v2-win64.exe`：

```bash
pip install -r requirements.txt

# 无开发板离线演示模式
python rl_lab/fpga_uart_mirror.py --demo

# 连接开发板 CH340 串口实时 60 Hz 镜像 + 双路波形
python rl_lab/fpga_uart_mirror.py
```

### 2. 直接烧录预编译固件到正点原子新起点 V2（EP4CE10）

```powershell
# 临时 JTAG 下载（约 3 秒）
quartus_pgm -m JTAG -o "p;fpga_helicopter\output_files\fpga_helicopter.sof"

# 固化至板载 W25Q16 Flash（约 15 秒，断电重启秒进游戏）
quartus_pgm -m JTAG -o "ipv;fpga_helicopter\output_files\fpga_helicopter.jic"
```

### 3. 自己复现比特对齐 PPO 训练与 Q2.14 导出

```bash
OMP_NUM_THREADS=1 MKL_NUM_THREADS=1 OPENBLAS_NUM_THREADS=1 \
python rl_lab/lesson03_train_pure_ai.py \
  --timesteps 8000000 --n-envs 16 --vec dummy --train-all-diff \
  --center-weight 0.8 --vel-penalty 0.03 --crash-penalty -15.0 \
  --max-steps 600 --ent-coef 0.015 --lr 5e-4 --eval-freq 250000 \
  --out-name ppo_pure_v4a

python rl_lab/eval_fpga_quantized.py --weights fpga_helicopter/step6/weights --routes 100 --difficulty 2
```

---

## 🙏 致谢
- 灵感与原版参考环境来自 [`rossning92/helicopter-rl`](https://github.com/rossning92/helicopter-rl)
- 强化学习框架：[Stable-Baselines3](https://github.com/DLR-RM/stable-baselines3) & [Gymnasium](https://github.com/Farama-Foundation/Gymnasium)

---

<div align="center">
  如果这个 FPGA + 强化学习开源项目对你有启发，欢迎点一颗 ⭐ Star 支持一下！
</div>
