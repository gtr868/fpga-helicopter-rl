# Step 6：策略量化和 FPGA 推理

## 当前实现

- Checkpoint：`rl_lab/models/ppo_heli_32x32.zip`，SHA-256 `8be5405ef865658460104dd22a9402a41f1d65affc67df828b2ec7bda3445d81`。
- Actor：10 → 32(tanh) → 32(tanh) → 2；critic 不导出。确定性策略直接比较 logits。
- 导出器：`rl_lab/export_ppo_fpga.py`；权重和偏置为 signed int16 Q2.14，隐藏激活和 tanh ROM 为 signed Q1.15。HEX ROM 深度统一填充到 2 的幂，长度、布局和源 checkpoint 哈希见 `weights/manifest.json`。
- 推理 RTL：`../rtl/ppo_actor_q214.v`。单 MAC 串行处理神经元，每帧取一次观测并更新动作。
- 游戏连接：KEY1 切换 AI，LED1 表示 AI 模式，LED0 显示送入游戏的动作；KEY0 手动油门/坠毁重开，KEY2 切换遥测 HUD 与数码管的分数/Y 显示，KEY3 短按暂停、长按约 1 秒循环难度。
- 安全监督：`../rtl/helicopter_game_core.v` 根据当前隧道安全边界和竖直制动距离覆盖危险动作，避免网络持续上升/下降时直接撞墙；手动模式保留原控制。

## 观测与分布匹配

硬件提供与训练环境相同顺序的 10 项观测，见上级目录 `STEP4.md`。归一化输入以无符号 Q0.15 表示；打包顺序为玩家 y、玩家速度、四个隧道点各自的 x/y。硬件常数乘法实现与训练公式近似等价的缩放。

原 Step4 固定 64 像素点距已取消。现在 FPGA 隧道点距映射为 80–120 像素、中心范围为 50–190，走廊宽 100 像素；训练五局的得分仍不能保证实机效果，因为 Python random 与硬件 LFSR 的序列不同、定点量化会带来小误差，且游戏显示和碰撞实现并非像素级复刻。

训练环境 reset 会先滚动一次隧道；FPGA 在首个帧更新后生成/滚动隧道，再延后一拍采样，因此送给 actor 的首个观测与训练环境第一步后的状态在点数、位置顺序上对齐。上电复位、切换到 AI 或坠毁重开后，首轮推理完成前油门被门控为 0，避免误用上一次推理结果；之后动作按“更新状态、推理、下一帧应用”闭环运行。

## 重导出

在项目根目录执行：

```powershell
.\.venv\Scripts\python.exe rl_lab\export_ppo_fpga.py
```

生成的权重文件已放在 `weights/`，Quartus 的 QSF 已将它们纳入工程。换模型时应重新导出并重新完整编译。

## 验收状态

10 维适配、80–120 点距生成、定点 MLP RTL、安全监督器和 KEY0–KEY3 功能均已实现。2026-12-11 当前源代码已用 Quartus Prime Lite 17.0 全流程编译成功：0 errors；资源 8,580/10,320 LE、1,246 registers、39 DSP，slow-85°C setup slack 为像素时钟 +2.460 ns、5×像素时钟 +3.145 ns、50 MHz 系统时钟 +12.370 ns。仍有 29 条一般 warning，详情见 `../output_files/fpga_helicopter.map.rpt` 和 fit 报告。

安全监督版本此前已于 22:44 通过 USB-Blaster 配置进 EP4CE10。软件复现中，原模型在硬件 LFSR 初始路线约 130 帧撞毁，量化 actor 加安全监督后该路线达到 3000 帧评估上限；12 个固定种子的路线中仍有低分路线，仍需补训。最新 KEY0–KEY3 SOF 已于 23:54 通过 USB-Blaster 配置进板，Quartus 报告 `Configuration succeeded`，checksum `0x0056B9A0`。新按键和 HDMI 表现待实机观察；当前桌面无法采集 FPGA HDMI 输出。
