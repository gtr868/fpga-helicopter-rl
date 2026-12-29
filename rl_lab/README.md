# 强化学习实操实验室（`rl_lab`）

这里是我们边学边改的强化学习实验区，参考环境来自 `../ref_helicopter_rl/`。

## 第 1 课：建立“智能体（Agent）与环境（Environment）交互”的直觉

在强化学习（RL）中，每一帧都在重复一个循环（MDP，马尔可夫决策过程）：

1. **状态 / 观测（Observation / State）**：环境告诉 AI“现在飞机在哪、速度多少、前方隧道长什么样”（共 10 个 `0~1` 的数字）。
2. **动作（Action）**：AI 决定踩油门（`1`）还是松开（`0`）。
3. **奖励（Reward）**：环境反馈结果——活着飞过 1 帧就给 `+1.0` 分，撞墙 `Game Over` 给 `0.0` 分并结束本局。

### 动手步骤

1. **自己上手玩原版游戏**（空格键上升，松开下落，撞墙按 R 重开，ESC 退出）：
   ```powershell
   .\.venv\Scripts\python.exe ref_helicopter_rl\helicopter_game.py
   ```
2. **解剖 10 维观测向量**（看看 AI “眼里”看到的世界长什么样）：
   ```powershell
   .\.venv\Scripts\python.exe rl_lab\lesson01_explore_mdp.py --mode inspect --no-render
   ```
3. **随机瞎蒙 Agent vs 你的规则 Agent**：
   ```powershell
   .\.venv\Scripts\python.exe rl_lab\lesson01_explore_mdp.py --mode random --episodes 10 --no-render
   .\.venv\Scripts\python.exe rl_lab\lesson01_explore_mdp.py --mode rule --episodes 10 --no-render
   ```
4. **挑战任务**：打开 `rl_lab/lesson01_explore_mdp.py`，修改 `rule_policy(obs)`，尝试只用规则让平均得分超过 `150` 分（记得去掉 `--no-render` 看动画验证你的控制效果）！
