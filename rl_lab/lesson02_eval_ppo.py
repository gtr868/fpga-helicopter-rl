"""
强化学习第 2 课配套：观看你训练好的 PPO AI 实时开直升机！

运行示例（在项目根目录 bird 下）：
  .\.venv\Scripts\python.exe rl_lab\lesson02_eval_ppo.py --episodes 3
"""

import argparse
import sys
import time
from pathlib import Path

from stable_baselines3 import PPO

ROOT_DIR = Path(__file__).resolve().parent.parent
REF_DIR = ROOT_DIR / "ref_helicopter_rl"
if str(REF_DIR) not in sys.path:
    sys.path.insert(0, str(REF_DIR))

from helicopter_env import HelicopterEnv  # noqa: E402


def main() -> None:
    parser = argparse.ArgumentParser(description="观看 PPO AI 实时试飞")
    parser.add_argument(
        "--model",
        type=str,
        default=str(ROOT_DIR / "rl_lab" / "models" / "ppo_heli_32x32.zip"),
        help="模型路径",
    )
    parser.add_argument("--episodes", type=int, default=3, help="观看局数")
    args = parser.parse_args()

    model_path = Path(args.model)
    if not model_path.exists():
        raise FileNotFoundError(f"找不到模型文件 {model_path}，请先运行 lesson02_train_ppo.py！")

    env = HelicopterEnv(render_mode="human")
    model = PPO.load(str(model_path), env=env)

    for ep in range(1, args.episodes + 1):
        obs, _ = env.reset()
        total_rew = 0.0
        for _ in range(3000):
            action, _ = model.predict(obs, deterministic=True)
            obs, reward, terminated, truncated, _ = env.step(int(action))
            total_rew += reward
            env.render()
            time.sleep(1.0 / 60.0)
            if terminated or truncated:
                break
        print(f"第 {ep} 局结束 | 得分 = {total_rew:6.1f} | 飞行距离 = {env.game.distance:5d}")

    env.close()


if __name__ == "__main__":
    main()
