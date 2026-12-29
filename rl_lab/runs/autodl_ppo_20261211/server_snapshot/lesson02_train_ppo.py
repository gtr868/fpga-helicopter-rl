"""
强化学习第 2 课：用 PPO 算法亲手训练一个 AI 直升机飞行员！

特点：
  1. 使用 8 个并行环境同时试错（n_envs=8），在普通电脑 CPU 上几十秒就能看到效果。
  2. 故意把神经网络设成轻量级 [32, 32]（两层各 32 个神经元），
     方便后面 Step 6 直接量化塞进你的 EP4CE10 FPGA 片内 RAM！
  3. 自动记录 TensorBoard 日志，方便你观察学习曲线。

运行示例（在项目根目录 bird 下）：
  .\.venv\Scripts\python.exe rl_lab\lesson02_train_ppo.py --timesteps 100000
"""

import argparse
import sys
import time
from pathlib import Path

import numpy as np
from stable_baselines3 import PPO
from stable_baselines3.common.env_util import make_vec_env
from stable_baselines3.common.vec_env import VecMonitor

ROOT_DIR = Path(__file__).resolve().parent.parent
REF_DIR = ROOT_DIR / "ref_helicopter_rl"
if str(REF_DIR) not in sys.path:
    sys.path.insert(0, str(REF_DIR))

from helicopter_env import HelicopterEnv  # noqa: E402


def evaluate_model(model: PPO, episodes: int = 10, max_steps: int = 3000) -> None:
    """用无画面模式快速评估训练好的 AI 平均能飞多少分。"""
    env = HelicopterEnv(render_mode="rgb_array")
    rewards = []
    for ep in range(1, episodes + 1):
        obs, _ = env.reset()
        ep_rew = 0.0
        for _ in range(max_steps):
            action, _ = model.predict(obs, deterministic=True)
            obs, reward, terminated, truncated, _ = env.step(int(action))
            ep_rew += reward
            if terminated or truncated:
                break
        rewards.append(ep_rew)
        print(f"  [评估第 {ep:2d} 局] 得分 = {ep_rew:6.1f} | 飞行距离 = {env.game.distance:5d}")
    env.close()
    print(f"==> 评估汇总 ({episodes} 局): 平均得分 = {np.mean(rewards):.2f} (最高 {np.max(rewards):.1f})")


def main() -> None:
    parser = argparse.ArgumentParser(description="强化学习第 2 课：PPO 训练脚本")
    parser.add_argument("--timesteps", type=int, default=100_000, help="总训练步数（默认 10 万步）")
    parser.add_argument("--n-envs", type=int, default=8, help="并行环境数量（默认 8）")
    parser.add_argument("--lr", type=float, default=3e-4, help="学习率（默认 0.0003）")
    args = parser.parse_args()

    log_dir = ROOT_DIR / "rl_lab" / "logs"
    model_dir = ROOT_DIR / "rl_lab" / "models"
    log_dir.mkdir(parents=True, exist_ok=True)
    model_dir.mkdir(parents=True, exist_ok=True)

    print(f"正在创建 {args.n_envs} 个并行直升机环境...")
    vec_env = make_vec_env(
        HelicopterEnv,
        n_envs=args.n_envs,
        env_kwargs={"render_mode": "rgb_array"},
    )
    vec_env = VecMonitor(vec_env, str(log_dir))

    # 轻量级 32x32 MLP：输入10维 -> 32 -> 32 -> 输出2个动作，总参数量约 1,474 个
    model = PPO(
        policy="MlpPolicy",
        env=vec_env,
        learning_rate=args.lr,
        n_steps=1024,
        batch_size=256,
        n_epochs=10,
        gamma=0.99,
        policy_kwargs={"net_arch": [32, 32]},
        tensorboard_log=str(log_dir / "tensorboard"),
        device="cpu",
        verbose=1,
    )

    print(f"\n开始训练 PPO！总步数: {args.timesteps:,} ...")
    t0 = time.time()
    model.learn(total_timesteps=args.timesteps, tb_log_name=f"ppo_32x32_{args.timesteps}")
    elapsed = time.time() - t0

    save_path = model_dir / "ppo_heli_32x32.zip"
    model.save(str(save_path))
    vec_env.close()

    print(f"\n训练完成！耗时 {elapsed:.1f} 秒，模型已保存到: {save_path}")
    print("\n开始对刚训练好的 AI 进行 5 局实战评估：")
    evaluate_model(model, episodes=5)


if __name__ == "__main__":
    main()
