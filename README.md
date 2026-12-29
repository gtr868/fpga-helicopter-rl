<div align="center">

# 🚁 FPGA Helicopter RL

**Pure On-Chip Q2.14 PPO Reinforcement Learning on a Cyclone IV `EP4CE10` FPGA**  
*Zero DuPont Wires · Zero Floating-Point Units · Zero Safety Guardrails · **54.6 μs** Inference*

<p>
  <b>English</b> &nbsp;|&nbsp; <a href="README_CN.md">简体中文</a>
</p>

[![FPGA](https://img.shields.io/badge/FPGA-Altera%20Cyclone%20IV%20EP4CE10-0071C5?style=flat-square)](#hardware-architecture--pinout)
[![Inference](https://img.shields.io/badge/Inference-54.6%20%CE%BCs%20(Q2.14)-brightgreen?style=flat-square)](#on-chip-neural-network--fpga-resources)
[![HARD Pass Rate](https://img.shields.io/badge/HARD%2080px-94%25%20Pure--NN-red?style=flat-square)](#reinforcement-learning-benchmarks)
[![Release](https://img.shields.io/github/v/release/gtr868/fpga-helicopter-rl?style=flat-square&color=orange)](https://github.com/gtr868/fpga-helicopter-rl/releases/tag/v1.0.0)
[![License: MIT](https://img.shields.io/badge/License-MIT-blue?style=flat-square)](LICENSE)
[![Stars](https://img.shields.io/github/stars/gtr868/fpga-helicopter-rl?style=flat-square&color=yellow)](https://github.com/gtr868/fpga-helicopter-rl/stargazers)

<br/>

<img src="docs/assets/demo_hard_v4a.gif" width="92%" alt="EP4CE10 Pure-NN Q2.14 HARD Mode Demo"/>

<sub><b>Live Q2.14 Bit-Exact Demo (HARD 80 px corridor, 5 px/frame, seed <code>0x1ACE</code>):</b> Pure on-chip PPO neural network (<code>SAFETY: OFF</code>) cutting cleanly through the sharp frame-981 double-peak V-turn while streaming 60 Hz real-time telemetry curves.</sub>

</div>

---

## 🔥 Why This Project?

Most FPGA + RL demos either run inference on a host PC or rely on hardcoded safety rules to avoid crashing. **FPGA Helicopter RL** fits the **entire game engine, 720×480 HDMI pipeline, 60 Hz bidirectional USB-UART telemetry, active buzzer SFX, AND a 3-layer PPO neural network** onto a tiny, low-cost **Altera Cyclone IV `EP4CE10F17C8`** (10,320 LEs) with **zero external jumper wires** and **zero safety guardrails**:

| Highlight | Measured Metric |
| :--- | :--- |
| **On-Chip NN Inference Latency** | **1,474 cycles @ 27 MHz = `54.6 μs`** (`0.33%` of a 60 Hz frame — **300×** real-time margin) |
| **Pure-NN 100-Route Pass Rate (`v4a`)** | **EASY `100%`** · **NORMAL `100%`** · **HARD `94%`** (surpasses safety-governed baseline `88%`!) |
| **HARD Endurance (Reset Seed `0x1ACE`)** | **`10,000 / 10,000` frames** nonstop (previous `v3` crashed at frame `981`) |
| **Bit-Exact Sim-to-Real Training Speed** | **`8,300 FPS / CPU core`** (`0`-frame Sim-to-Real gap between Python & Verilog) |
| **Standalone Persistence** | Boots directly from onboard **Winbond `W25Q16` Flash** (`.jic`) — power on & play without a PC |

---

## 🧠 System Architecture

Everything runs natively inside `EP4CE10F17C8` across 3 synchronized clock domains (`50 MHz` system/debounce/7-seg, `27 MHz` game physics + on-chip PPO actor + UART + buzzer, `135 MHz` HDMI TMDS/DDIO):

<p align="center">
  <img src="docs/report_figs/fig2_1_system_arch.png" width="95%" alt="System Architecture"/>
</p>

### Key Hardware Signal Processing Tricks
- **Division-Free Fixed-Point Tunnel Interpolation**: 16-bit maximal-length LFSR ($x^{16}+x^{14}+x^{13}+x^{11}+1$, seed `0x1ACE`) + 41-entry Q14 reciprocal LUT replaces costly hardware dividers with single-cycle multiply-shifts.
- **Bit-Exact Q0.15 Feature Extraction**: 10-dim state vector `(y, vy, 4× upcoming tunnel vertices)` normalized purely via shift-and-multiply constants.
- **Serial MAC Fixed-Point Actor (`ppo_actor_q214.v`)**: `10 → 32(tanh) → 32(tanh) → 2` using signed `Q2.14` ROM weights, 40-bit `Q3.29` accumulator, 257-entry `Q1.15` `tanh` LUT (`[-8, +8]`), and deterministic `argmax`.

---

## 📊 Reinforcement Learning Benchmarks

Evaluated over **100 deterministic FPGA LFSR routes** per difficulty (route #0 = hardware reset seed `0x1ACE`, `3000`-frame horizon) using bit-exact `Q2.14` fixed-point inference with **all safety guardrails disabled**:

| Policy Version | Training Recipe | EASY (120px/3px) | NORMAL (100px/4px) | HARD (80px/5px) | HARD `0x1ACE` |
| :--- | :--- | :---: | :---: | :---: | :---: |
| `v3` (Baseline) | NORMAL-only, pure NN | 99.0% (2970.3) | 95.0% (2851.0) | 14.0% (1229.5) | 981 / 3000 |
| **`v4a` (Deployed)** | **From-scratch + 55/35/10 multi-diff + lookahead shaping** | **100.0% (3000.0)** | **100.0% (3000.0)** | **94.0% (2890.7)** | **3000 (10,000 extended)** |
| `v4a` + Safety Rule | Legacy threshold governor enabled | 100.0% (3000.0) | 100.0% (3000.0) | 88.0% (2784.5) | 991 (broken by rule!) |
| `v4b` (Ablation) | Heavy crash `-20` + `max_steps=800` | 100.0% (3000.0) | 99.0% (2970.2) | 81.0% (2565.9) | 3000 / 3000 |
| `v4c` (Ablation) | Curriculum warm-start from `v3` | 100.0% (3000.0) | 100.0% (3000.0) | 79.0% (2617.3) | 3000 / 3000 |

> **RL Takeaway**: Lookahead reward shaping (`0.65 × center(x=94) + 0.35 × center(x=118)`, clamped inside the safe corridor) + short episodes (`max_steps=600`) trained from scratch avoids warm-start policy inertia and teaches the 32×32 MLP to cut sharp corners ~5 frames early — **beating hardcoded safety rules by +6% on HARD**.

<p align="center">
  <img src="docs/report_figs/fig4_1_rl_training_curves.png" width="95%" alt="RL Training Curves"/>
</p>

<p align="center">
  <img src="docs/report_figs/fig4_2_difficulty_comparison.png" width="88%" alt="100-Route Pass Rate Comparison"/>
</p>

---

## 🛠️ On-Chip Neural Network & FPGA Resources

Compiled with **Quartus Prime 17.0 Lite** for `EP4CE10F17C8` (**0 errors**, all timing corners met with `TNS = 0.000 ns`):

| Metric | Usage / Result | Notes |
| :--- | :--- | :--- |
| Logic Elements (LE) | `9,022 / 10,320` (**87.4%**) | Full game + HDMI + UART + BEEP + Q2.14 MLP |
| Embedded 9-bit Multipliers | `37 / 46` (**80.4%**) | Serial MAC reuse + fixed-point interpolation |
| PLL / User I/O Pins | `1 / 2` PLL, **35** pins | `27 MHz` pixel & `135 MHz` 5× TMDS clocks |
| Slow 85°C Setup Slack | `clk_pix +2.413 ns` · `clk_5x +3.427 ns` · `sys_clk +11.909 ns` | Worst-case sign-off `TNS = 0.000 ns` |

<p align="center">
  <img src="docs/report_figs/fig4_3_fpga_resource_timing.png" width="92%" alt="FPGA Resources and TimeQuest Timing"/>
</p>

---

## 🔌 Hardware Controls & Zero-Wire Pinout

Target Board: **Alientek New-Start V2 (`EP4CE10F17C8` + `W25Q16` + `CH340C`)** — full 35-pin table in [`docs/pinout_atk_xqd_v2.md`](docs/pinout_atk_xqd_v2.md).

- **`KEY0` (`PIN_E16`)**: Manual throttle (hold to ascend) / Restart after crash
- **`KEY1` (`PIN_E15`)**: Toggle **Manual (`MANUAL`)** ↔ **On-Chip Pure NN (`FPGA AI`)**
- **`KEY2` (`PIN_M15`)**: Toggle telemetry trail HUD + switch 6-digit 7-seg display (`Score` / `Altitude Y`)
- **`KEY3` (`PIN_M16`)**: Short press to Pause/Resume · Hold 1s (or short press on crash) to cycle **`EASY / NORMAL / HARD`**
- **`LED1~LED4` (`D11, C11, E10, F9`)**: Throttle · AI Active · Crash · 1 Hz Heartbeat
- **`BEEP` (`PIN_D12`)**: 3-priority event SFX (crash alarm / difficulty chime / UI click), remotely muteable via PC app (`'B'`/`'M'`)
- **`CH340 UART` (`TX=PIN_M7, RX=PIN_N5`)**: `115200 8N1` — 32-byte binary telemetry @ 60 Hz (0 CRC/XOR errors, 0 dropped frames)

---

## 🚀 Quickstart

### 1. Try Immediately (No FPGA Needed!)
Clone and launch the **open-source PC mirror & telemetry app** in offline demo mode — or download the standalone Windows `.exe` from [**Releases v1.0.0**](https://github.com/gtr868/fpga-helicopter-rl/releases/tag/v1.0.0):

```bash
git clone https://github.com/gtr868/fpga-helicopter-rl.git
cd fpga-helicopter-rl
pip install -r requirements.txt

# Offline simulation preview (no hardware required)
python rl_lab/fpga_uart_mirror.py --demo

# Live 60 Hz mirror + real-time waveforms from FPGA CH340 serial port
python rl_lab/fpga_uart_mirror.py
```

<details>
<summary><b>Build your own standalone Windows EXE (PyInstaller)</b></summary>

```powershell
pip install pyinstaller
pyinstaller --noconfirm --onefile --windowed --name "FPGA-Helicopter-Mirror-v2" `
  --add-data "ref_helicopter_rl/assets;ref_helicopter_rl/assets" `
  rl_lab/fpga_uart_mirror.py
```

</details>

### 2. Flash Prebuilt Firmware to EP4CE10 (New-Start V2)
Download `fpga_helicopter.sof` / `fpga_helicopter.jic` from [**Releases v1.0.0**](https://github.com/gtr868/fpga-helicopter-rl/releases/tag/v1.0.0) or use `fpga_helicopter/output_files/`:

```powershell
# Temporary JTAG load (~3s)
quartus_pgm -m JTAG -o "p;fpga_helicopter\output_files\fpga_helicopter.sof"

# Permanent Flash burn to onboard W25Q16 (~15s, boots automatically on power-up)
quartus_pgm -m JTAG -o "ipv;fpga_helicopter\output_files\fpga_helicopter.jic"
```

> **W25Q16 Tip**: When regenerating `.jic` in Quartus `Convert Programming Files`, select `EPCS16` + `Active Serial` and check **`Disable EPCS/EPCQ ID check`** under `Advanced...`.

### 3. Train & Quantize Your Own Pure-NN Weights (~18 min on 10 CPU cores)

```bash
# Bit-exact multi-difficulty PPO training (~8,300 FPS on 1 CPU core!)
OMP_NUM_THREADS=1 MKL_NUM_THREADS=1 OPENBLAS_NUM_THREADS=1 \
python rl_lab/lesson03_train_pure_ai.py \
  --timesteps 8000000 --n-envs 16 --vec dummy --train-all-diff \
  --center-weight 0.8 --vel-penalty 0.03 --crash-penalty -15.0 \
  --max-steps 600 --ent-coef 0.015 --lr 5e-4 --eval-freq 250000 \
  --out-name ppo_pure_v4a

# Bit-exact Q2.14 hardware evaluation (100 routes, zero safety guardrails)
python rl_lab/eval_fpga_quantized.py --weights fpga_helicopter/step6/weights --routes 100 --difficulty 2
```

---

## 📂 Repository Structure

```text
fpga-helicopter-rl/
├── fpga_helicopter/             # Quartus Prime 17.0 project (13 Verilog RTL modules)
│   ├── rtl/                     # Game core, Q2.14 PPO actor, HDMI TMDS/DDIO, UART, BEEP, 7-seg
│   ├── step6/weights/           # Deployed v4a Q2.14 .hex ROMs + tanh LUT + manifest.json
│   └── output_files/            # Prebuilt fpga_helicopter.sof & W25Q16 fpga_helicopter.jic
├── rl_lab/                      # Bit-exact RL training, quantization & open-source PC host app
│   ├── fpga_exact_env.py        # Bit-exact Verilog physics mirror + lookahead reward shaping
│   ├── lesson03_train_pure_ai.py# PPO trainer with periodic Q2.14 dual-difficulty evaluation
│   ├── export_ppo_fpga.py       # SB3 Actor -> 7 Q2.14 .hex ROM exporter
│   ├── eval_fpga_quantized.py   # Bit-exact Q2.14 hardware actor benchmark suite
│   ├── fpga_uart_mirror.py      # Open-source 60 Hz USB-UART mirror & telemetry GUI
│   └── runs/                    # Archived v3 & v4a/v4b/v4c training logs & checkpoints
├── docs/                        # Pinout spec, 300-DPI architecture/benchmark charts & Hero GIF
└── ref_helicopter_rl/           # Upstream reference environment & pixel font/sprite assets
```

---

## 🗺️ Roadmap & Ideas
- [ ] Encode current scroll speed / difficulty level into the observation vector to push `HARD` from `94%` → `99%+`
- [ ] Add dynamic moving obstacles inside the tunnel for an `EXTREME` difficulty tier
- [ ] Port RTL to Tang Nano 9K / 20K (Gowin) and Zynq-7000 boards

## 🙏 Acknowledgements
- Inspired by [`rossning92/helicopter-rl`](https://github.com/rossning92/helicopter-rl)
- Built with [Stable-Baselines3](https://github.com/DLR-RM/stable-baselines3) & [Gymnasium](https://github.com/Farama-Foundation/Gymnasium)

---

<div align="center">
  If this FPGA + Reinforcement Learning project inspired or helped you, please consider giving it a ⭐!
</div>
