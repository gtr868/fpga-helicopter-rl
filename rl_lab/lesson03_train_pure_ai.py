r"""
强化学习第 3 课（服务器全速版）：100% 对齐 FPGA 物理 + Reward Shaping，彻底拔掉“安全监督拐杖”！

核心升级（对照第 2 课）：
  1. 环境升级：使用 fpga_exact_env.FpgaHelicopterEnv，逐位复现 FPGA 推力(5/16)、碰撞点(x=94)、
     LFSR 随机隧道(80~120px) 与 Q0.15 定点观测，消除 Sim-to-Real 误差，且采样速度提升 5~10 倍！
  2. 奖励塑形（Reward Shaping）：
       reward = 1.0 (存活) + center_weight * (居中奖惩) - vel_penalty * (超速惩罚)
       撞墙给 -10.0 惩罚，逼着 AI 自己学会“稳居隧道中线、不贴墙、不画龙”。
  3. 硬件真考回调（Pure-NN Q2.14 Eval）：训练中定期把当前神经网络量化成 Q2.14，
     在【关闭安全监督】的条件下实测 20 条 FPGA 路线（含硬件开机种子 0x1ACE），自动保存最强模型！

本地快速体验（1 分钟看效果）：
  .\.venv\Scripts\python.exe rl_lab\lesson03_train_pure_ai.py --timesteps 300000 --n-envs 8

云服务器全速训练（推荐 500 万 ~ 1000 万步，普通档+困难档通吃）：
  python rl_lab/lesson03_train_pure_ai.py --timesteps 8000000 --n-envs 16 --train-all-diff
"""

from __future__ import annotations

import argparse
import os
import subprocess
import sys
import time
from pathlib import Path
from typing import Callable

import numpy as np
from stable_baselines3 import PPO
from stable_baselines3.common.callbacks import BaseCallback
from stable_baselines3.common.vec_env import DummyVecEnv, SubprocVecEnv, VecMonitor

ROOT_DIR = Path(__file__).resolve().parent.parent
RL_DIR = Path(__file__).resolve().parent
if str(RL_DIR) not in sys.path:
    sys.path.insert(0, str(RL_DIR))

from eval_fpga_quantized import Q214ActorSim, evaluate_actor_on_fpga, make_benchmark_seeds  # noqa: E402
from fpga_exact_env import FpgaHelicopterEnv  # noqa: E402


def make_env_fn(
    seed: int,
    center_weight: float,
    vel_penalty: float,
    crash_penalty: float,
    max_steps: int,
    train_all_diff: bool,
) -> Callable[[], FpgaHelicopterEnv]:
    def _init() -> FpgaHelicopterEnv:
        env = FpgaHelicopterEnv(
            center_weight=center_weight,
            vel_penalty=vel_penalty,
            crash_penalty=crash_penalty,
            max_steps=max_steps,
            train_all_difficulties=train_all_diff,
        )
        env.reset(seed=seed)
        return env

    return _init


class FpgaPureEvalCallback(BaseCallback):
    """训练期间定期在【无安全监督 + Q2.14 定点量化】条件下真考并保存最强模型。"""

    def __init__(
        self,
        eval_freq: int,
        save_path: Path,
        n_routes: int = 20,
        eval_hard: bool = False,
        verbose: int = 1,
    ) -> None:
        super().__init__(verbose=verbose)
        self.eval_freq = max(1, int(eval_freq))
        self.save_path = save_path
        self.seeds = make_benchmark_seeds(n_routes)
        self.eval_hard = bool(eval_hard)
        self.best_score = -1.0
        self.last_eval_step = 0

    def _on_step(self) -> bool:
        if self.num_timesteps - self.last_eval_step < self.eval_freq:
            return True
        self.last_eval_step = self.num_timesteps

        actor = Q214ActorSim.from_sb3_model(self.model)
        res_n = evaluate_actor_on_fpga(actor, self.seeds, difficulty=1, max_steps=3000, use_safety=False)
        self.logger.record("fpga_pure_normal/mean_score", res_n["mean"])
        self.logger.record("fpga_pure_normal/pass_3000_pct", res_n["pass_3000_pct"])
        self.logger.record("fpga_pure_normal/seed_1ace", res_n["seed_1ace"])

        if self.eval_hard:
            res_h = evaluate_actor_on_fpga(actor, self.seeds, difficulty=2, max_steps=3000, use_safety=False)
            self.logger.record("fpga_pure_hard/mean_score", res_h["mean"])
            self.logger.record("fpga_pure_hard/pass_3000_pct", res_h["pass_3000_pct"])
            self.logger.record("fpga_pure_hard/seed_1ace", res_h["seed_1ace"])
            # 综合分：既要守住 NORMAL 稳飞，又要重点拉高 HARD 通关率
            metric = 0.40 * res_n["mean"] + 0.60 * res_h["mean"]
        else:
            res_h = None
            metric = res_n["mean"]

        is_best = metric > self.best_score
        if is_best:
            self.best_score = metric
            self.save_path.parent.mkdir(parents=True, exist_ok=True)
            self.model.save(str(self.save_path))

        if self.verbose:
            tag = " ★ NEW BEST!" if is_best else ""
            if res_h is not None:
                print(
                    f"\n[FPGA纯NN双榜真考 @ {self.num_timesteps:,}步] "
                    f"NORMAL(1ACE={res_n['seed_1ace']:.0f}, 均分={res_n['mean']:.0f}, 满分={res_n['pass_3000_pct']:.0f}%) | "
                    f"HARD(1ACE={res_h['seed_1ace']:.0f}, 均分={res_h['mean']:.0f}, 满分={res_h['pass_3000_pct']:.0f}%){tag}",
                    flush=True,
                )
            else:
                print(
                    f"\n[FPGA纯NN真考 @ {self.num_timesteps:,}步] "
                    f"0x1ACE={res_n['seed_1ace']:.0f} | 20路线均分={res_n['mean']:.1f} "
                    f"(最低{res_n['min']:.0f}) | 满分率={res_n['pass_3000_pct']:.0f}%{tag}",
                    flush=True,
                )
        return True


def linear_schedule(initial_value: float, final_value: float = 1e-5) -> Callable[[float], float]:
    """学习率随训练进度线性衰减，后期微调更稳。"""

    def func(progress_remaining: float) -> float:
        return final_value + progress_remaining * (initial_value - final_value)

    return func


def main() -> None:
    parser = argparse.ArgumentParser(description="强化学习第 3 课：FPGA 比特对齐 + Reward Shaping 去拐杖训练")
    parser.add_argument("--timesteps", type=int, default=5_000_000, help="总训练步数（服务器推荐 500万~1000万）")
    parser.add_argument("--n-envs", type=int, default=16, help="并行环境数（建议等于服务器 CPU 核数）")
    parser.add_argument("--center-weight", type=float, default=0.6, help="居中奖励权重（0=无居中奖励，默认 0.6）")
    parser.add_argument("--vel-penalty", type=float, default=0.03, help="速度平滑惩罚系数（默认 0.03）")
    parser.add_argument("--crash-penalty", type=float, default=-15.0, help="坠机惩罚（默认 -15.0）")
    parser.add_argument("--max-steps", type=int, default=500, help="训练单局步数上限（缩短上限可大幅提高开局与急转弯采样密度）")
    parser.add_argument("--ent-coef", type=float, default=0.015, help="探索熵系数（防止过早锁死在局部最优）")
    parser.add_argument("--lr", type=float, default=3e-4, help="初始学习率（默认 3e-4，线性衰减）")
    parser.add_argument("--eval-freq", type=int, default=200_000, help="每隔多少步做一次 Q2.14 纯NN真考")
    parser.add_argument("--train-all-diff", action="store_true", help="同时训练简单/普通/困难三档，让 AI 全难度通吃")
    parser.add_argument("--resume", type=Path, default=None, help="从已有 .zip 模型继续训练")
    parser.add_argument("--vec", choices=["auto", "dummy", "subproc"], default="auto", help="向量化后端")
    parser.add_argument("--out-name", type=str, default="ppo_pure_fpga", help="保存模型前缀名")
    args = parser.parse_args()

    log_dir = RL_DIR / "logs" / "lesson03" / args.out_name
    tb_dir = RL_DIR / "logs" / "lesson03" / "tensorboard"
    model_dir = RL_DIR / "models"
    log_dir.mkdir(parents=True, exist_ok=True)
    tb_dir.mkdir(parents=True, exist_ok=True)
    model_dir.mkdir(parents=True, exist_ok=True)

    env_fns = [
        make_env_fn(
            seed=1000 + i,
            center_weight=args.center_weight,
            vel_penalty=args.vel_penalty,
            crash_penalty=args.crash_penalty,
            max_steps=args.max_steps,
            train_all_diff=args.train_all_diff,
        )
        for i in range(args.n_envs)
    ]

    use_subproc = (args.vec == "subproc") or (args.vec == "auto" and os.name != "nt" and args.n_envs >= 8)
    vec_cls = SubprocVecEnv if use_subproc else DummyVecEnv
    print(f"启动 {args.n_envs} 个 FPGA 比特对齐并行环境 ({vec_cls.__name__})...")
    print(
        f"Reward Shaping: center_weight={args.center_weight}, vel_penalty={args.vel_penalty}, "
        f"crash_penalty={args.crash_penalty}, train_all_diff={args.train_all_diff}"
    )

    vec_env = VecMonitor(vec_cls(env_fns), str(log_dir))

    if args.resume is not None and args.resume.is_file():
        print(f"从已有模型微调/断点续训: {args.resume}")
        model = PPO.load(
            str(args.resume),
            env=vec_env,
            device="cpu",
            custom_objects={
                "learning_rate": linear_schedule(args.lr, 2e-5),
            },
        )
        model.ent_coef = args.ent_coef
        model.tensorboard_log = str(tb_dir)
    else:
        # 严格保持与 FPGA ppo_actor_q214.v 一致的 [32, 32] tanh 网络结构！
        model = PPO(
            policy="MlpPolicy",
            env=vec_env,
            learning_rate=linear_schedule(args.lr, 2e-5),
            n_steps=1024,
            batch_size=512,
            n_epochs=10,
            gamma=0.995,
            gae_lambda=0.95,
            clip_range=0.2,
            ent_coef=args.ent_coef,
            policy_kwargs={"net_arch": [32, 32]},
            tensorboard_log=str(tb_dir),
            device="cpu",
            verbose=1,
        )

    best_path = model_dir / f"{args.out_name}_best.zip"
    final_path = model_dir / f"{args.out_name}_final.zip"
    eval_cb = FpgaPureEvalCallback(
        eval_freq=args.eval_freq,
        save_path=best_path,
        n_routes=20,
        eval_hard=args.train_all_diff,
    )

    t0 = time.time()
    model.learn(
        total_timesteps=args.timesteps,
        callback=eval_cb,
        tb_log_name=f"{args.out_name}_cw{args.center_weight}",
    )
    elapsed = time.time() - t0
    model.save(str(final_path))
    vec_env.close()

    winner = best_path if best_path.is_file() else final_path
    print(f"\n训练完成！耗时 {elapsed:.1f} 秒 ({args.timesteps / max(1e-6, elapsed):.0f} FPS)", flush=True)
    print(f"最优模型: {winner}", flush=True)

    # 自动跑最终 100 路线纯 NN 体检，并导出候选 .hex 权重
    export_dir = model_dir / f"{args.out_name}_hex"
    subprocess.run(
        [sys.executable, str(RL_DIR / "export_ppo_fpga.py"), "--model", str(winner), "--out", str(export_dir)],
        check=True,
    )
    eval_diffs = ["0", "1", "2"] if args.train_all_diff else ["1"]
    for d in eval_diffs:
        print(f"\n正在运行最终 100 路线【纯神经网络无拐杖】Q2.14 体检 (difficulty={d}, {export_dir})...", flush=True)
        subprocess.run(
            [sys.executable, str(RL_DIR / "eval_fpga_quantized.py"), "--weights", str(export_dir), "--routes", "100", "--difficulty", d],
            check=True,
        )


if __name__ == "__main__":
    main()
