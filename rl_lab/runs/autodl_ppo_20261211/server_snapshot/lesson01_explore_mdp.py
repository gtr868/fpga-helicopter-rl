"""
强化学习第 1 课：亲手解剖《直升机隧道》的 State / Action / Reward

运行方式（在项目根目录 bird 下）：
  1. 解剖观测空间（推荐先跑这个，看懂 10 个数字的含义）：
     .\.venv\Scripts\python.exe rl_lab\lesson01_explore_mdp.py --mode inspect
  2. 随机瞎蒙 Agent（带画面，跑 3 局看看有多菜）：
     .\.venv\Scripts\python.exe rl_lab\lesson01_explore_mdp.py --mode random --episodes 3
  3. 规则控制 Agent（你的动手改代码区！先看基准表现，再试着改进它）：
     .\.venv\Scripts\python.exe rl_lab\lesson01_explore_mdp.py --mode rule --episodes 3
  4. 无画面快速测 20 局平均分（把 --no-render 加上，几毫秒出统计结果）：
     .\.venv\Scripts\python.exe rl_lab\lesson01_explore_mdp.py --mode rule --episodes 20 --no-render
"""

import argparse
import sys
import time
from pathlib import Path

import numpy as np

# 把参考项目 ref_helicopter_rl 加入导入路径
ROOT_DIR = Path(__file__).resolve().parent.parent
REF_DIR = ROOT_DIR / "ref_helicopter_rl"
if str(REF_DIR) not in sys.path:
    sys.path.insert(0, str(REF_DIR))

from helicopter_env import HelicopterEnv  # noqa: E402


def explain_observation(obs: np.ndarray) -> None:
    """把 10 维观测向量翻译成人类能看懂的物理意义。"""
    heli_y_norm = obs[0]
    heli_vy_norm = obs[1]
    # 还原回大致的像素/速度单位（对照 helicopter_env.py）
    heli_y_px = heli_y_norm * 240.0
    heli_vy = (heli_vy_norm - 0.5) * 2.0 * 10.0

    print("\n--- 当前观测值 (Observation, 共 10 个 0~1 的浮点数) ---")
    print(f"  obs[0] 机身高度 y   = {heli_y_norm:.3f}  (约 {heli_y_px:.1f} px, 0=最顶, 1=最底)")
    print(f"  obs[1] 竖直速度 vy  = {heli_vy_norm:.3f}  (约 {heli_vy:+.2f} px/帧, >0.5 表示往下掉)")
    for i in range(4):
        tx = obs[2 + i * 2]
        ty = obs[3 + i * 2]
        tx_px = tx * (360.0 * 3.0) - 360.0
        ty_px = ty * 240.0
        print(f"  隧道拐点 {i}: obs[{2 + i * 2}]={tx:.3f} (x≈{tx_px:5.1f}), obs[{3 + i * 2}]={ty:.3f} (y≈{ty_px:5.1f})")


def random_policy(env: HelicopterEnv, obs: np.ndarray) -> int:
    """瞎蒙策略：完全随机选 0（松开）或 1（踩油门）。"""
    return int(env.action_space.sample())


def _tunnel_center_at(obs: np.ndarray, query_x_norm: float) -> float:
    """根据 obs[2:10] 的 4 个隧道拐点，线性插值计算指定水平位置处的隧道中心高度 y。"""
    pts = [(obs[2 + i * 2], obs[3 + i * 2]) for i in range(4)]
    for i in range(len(pts) - 1):
        x0, y0 = pts[i]
        x1, y1 = pts[i + 1]
        if x0 <= query_x_norm <= x1 and x1 > x0:
            ratio = (query_x_norm - x0) / (x1 - x0)
            return float(y0 + (y1 - y0) * ratio)
    return float(pts[1][1])


def rule_policy(obs: np.ndarray) -> int:
    """
    【已升级：前瞻插值 + 速度阻尼规则飞行员（类似简化版 PD 控制器）】
    原理拆解：
      1. 找准目标（前瞻）：直升机水平固定在 x=90px（归一化为 0.417），
         只看脚下容易撞上下一个陡坡，所以我们提前看机身前方 ~35px（归一化 0.45）的隧道中心高度。
      2. 速度预判（阻尼）：不能等撞线才踩油门。如果速度 vy 正在快速下坠，要提前踩；
         如果已经高速往上冲了，即使当前位置还偏低，也要提前松手免得冲过头撞顶。
      3. 机身偏置补偿：原版游戏顶部碰撞判据 -16px、底部 +8px（上宽下窄），瞄准中心偏下 ~4px 更安全。
    """
    heli_y = obs[0]
    heli_vy = obs[1] - 0.5  # > 0 正在下落，< 0 正在上升

    # 1. 计算机身当前处与前方 35px 处的隧道中心高度（越靠前越要提前准备）
    curr_center_y = _tunnel_center_at(obs, 0.417)
    ahead_center_y = _tunnel_center_at(obs, 0.455)
    target_y = 0.4 * curr_center_y + 0.6 * ahead_center_y + 0.017

    # 2. 预测下一小段时间的等效高度：当前位置 + 速度前瞻系数 * 速度
    predicted_y = heli_y + 0.35 * heli_vy

    # 3. 预测位置掉到目标线以下（数值更大）就踩油门(1)，否则松开(0)
    return 1 if predicted_y > target_y else 0


def run_episodes(mode: str, episodes: int, render: bool) -> None:
    render_mode = "human" if render else "rgb_array"
    env = HelicopterEnv(render_mode=render_mode)

    if mode == "inspect":
        obs, _ = env.reset()
        print("===== 解剖模式：观察单步 MDP 交互 (State -> Action -> Reward -> Next State) =====")
        explain_observation(obs)
        for step in range(5):
            action = 1 if step % 2 == 0 else 0
            next_obs, reward, terminated, truncated, _ = env.step(action)
            print(
                f"\n[Step {step + 1}] 执行动作 Action={action} ({'踩油门' if action == 1 else '松开'}) "
                f"-> 获得奖励 Reward={reward:.1f}, 结束标志 terminated={terminated}"
            )
            explain_observation(next_obs)
            if render:
                env.render()
                time.sleep(0.25)
            if terminated or truncated:
                break
        env.close()
        return

    rewards_history = []
    distances_history = []

    max_steps = 3000  # 单局最多测试 3000 帧（50 秒游戏时长），防止极强策略一直不结束
    for ep in range(1, episodes + 1):
        obs, _ = env.reset()
        total_reward = 0.0
        steps = 0

        while steps < max_steps:
            if mode == "random":
                action = random_policy(env, obs)
            elif mode == "rule":
                action = rule_policy(obs)
            else:
                raise ValueError(f"未知模式: {mode}")

            obs, reward, terminated, truncated, _ = env.step(action)
            total_reward += reward
            steps += 1

            if render:
                env.render()
                time.sleep(1.0 / 60.0)

            if terminated or truncated:
                break

        dist = env.game.distance
        rewards_history.append(total_reward)
        distances_history.append(dist)
        print(f"第 {ep:2d} 局结束 | 存活帧数 = {steps:4d} | 累计奖励 = {total_reward:6.1f} | 飞行距离 = {dist:5d}")

    env.close()
    print("\n===== 实验统计汇总 =====")
    print(f"策略类型   : {mode}")
    print(f"测试局数   : {episodes}")
    print(f"平均奖励   : {np.mean(rewards_history):.2f} (标准差 {np.std(rewards_history):.2f})")
    print(f"平均距离   : {np.mean(distances_history):.1f} | 最高距离: {np.max(distances_history)}")


def main() -> None:
    parser = argparse.ArgumentParser(description="强化学习第 1 课：探索 HelicopterEnv")
    parser.add_argument(
        "--mode",
        choices=["inspect", "random", "rule"],
        default="inspect",
        help="实验模式: inspect(看数据结构) / random(瞎蒙) / rule(规则手写)",
    )
    parser.add_argument("--episodes", type=int, default=3, help="运行局数")
    parser.add_argument("--no-render", action="store_true", help="关闭画面，极速跑统计")
    args = parser.parse_args()

    run_episodes(mode=args.mode, episodes=args.episodes, render=not args.no_render)


if __name__ == "__main__":
    main()
