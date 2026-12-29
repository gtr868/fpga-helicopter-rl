r"""
FPGA Q2.14 定点神经网络（ppo_actor_q214.v）离线体检与对比脚本

特点：
  1. 逐位复现 FPGA 里的 ppo_actor_q214.v（Q0.15 输入、Q2.14 权重、40-bit Q3.29 累加器、
     Q1.15 tanh 查表、确定性 argmax）以及 helicopter_game_core.v 的精确物理！
  2. 支持直接读取 7 个 .hex 权重目录，或任意 SB3 .zip 模型（自动按 export_ppo_fpga.py 量化）。
  3. 在【关闭安全监督拐杖】与【开启安全监督】下分别测试 100 条 FPGA LFSR 路线（第 1 条永远是硬件开机种子 0x1ACE），
     用来量化验证“纯神经网络到底强了多少”！

运行示例：
  # 体检当前烧录在 FPGA 里的旧模型（7 个 .hex 文件）：
  .\.venv\Scripts\python.exe rl_lab\eval_fpga_quantized.py --weights fpga_helicopter\step6\weights

  # 体检新训出来的 .zip 模型：
  .\.venv\Scripts\python.exe rl_lab\eval_fpga_quantized.py --model rl_lab\models\ppo_pure_fpga_best.zip
"""

from __future__ import annotations

import argparse
import sys
from pathlib import Path
from typing import Dict, List, Optional, Tuple

import numpy as np

ROOT_DIR = Path(__file__).resolve().parent.parent
RL_DIR = Path(__file__).resolve().parent
if str(RL_DIR) not in sys.path:
    sys.path.insert(0, str(RL_DIR))

from fpga_exact_env import FpgaHelicopterCore  # noqa: E402


# 100 条固定测试路线：第 0 条永远是 FPGA 硬件复位种子 0x1ACE
def make_benchmark_seeds(n_routes: int = 100) -> List[int]:
    seeds = [0x1ACE]
    val = 0xBEEF
    while len(seeds) < n_routes:
        val = ((val * 1103515245 + 12345) >> 16) & 0xFFFF
        if val != 0 and val not in seeds:
            seeds.append(val)
    return seeds


def _read_hex_i16(path: Path, count: int) -> np.ndarray:
    vals = []
    for line in path.read_text(encoding="ascii").splitlines():
        s = line.strip()
        if not s:
            continue
        u = int(s, 16)
        if u >= 0x8000:
            u -= 0x10000
        vals.append(u)
        if len(vals) >= count:
            break
    return np.array(vals, dtype=np.int64)


class Q214ActorSim:
    """与 fpga_helicopter/rtl/ppo_actor_q214.v 逐位一致的定点推理器。"""

    def __init__(
        self,
        w1: np.ndarray,
        b1: np.ndarray,
        w2: np.ndarray,
        b2: np.ndarray,
        wo: np.ndarray,
        bo: np.ndarray,
        tanh_lut: np.ndarray,
    ) -> None:
        self.w1 = w1.reshape(32, 10).astype(np.int64)
        self.b1 = b1.reshape(32).astype(np.int64)
        self.w2 = w2.reshape(32, 32).astype(np.int64)
        self.b2 = b2.reshape(32).astype(np.int64)
        self.wo = wo.reshape(2, 32).astype(np.int64)
        self.bo = bo.reshape(2).astype(np.int64)
        self.tanh_lut = tanh_lut.astype(np.int64)

    @classmethod
    def from_hex_dir(cls, weights_dir: Path) -> "Q214ActorSim":
        return cls(
            w1=_read_hex_i16(weights_dir / "layer1_weight.hex", 320),
            b1=_read_hex_i16(weights_dir / "layer1_bias.hex", 32),
            w2=_read_hex_i16(weights_dir / "layer2_weight.hex", 1024),
            b2=_read_hex_i16(weights_dir / "layer2_bias.hex", 32),
            wo=_read_hex_i16(weights_dir / "action_weight.hex", 64),
            bo=_read_hex_i16(weights_dir / "action_bias.hex", 2),
            tanh_lut=_read_hex_i16(weights_dir / "tanh_lut.hex", 257),
        )

    @classmethod
    def from_sb3_model(cls, model) -> "Q214ActorSim":
        state = model.policy.state_dict()
        scale = 1 << 14

        def q(key: str) -> np.ndarray:
            arr = state[key].detach().cpu().numpy().astype(np.float64)
            return np.clip(np.rint(arr * scale), -32768, 32767).astype(np.int64)

        tanh_x = np.linspace(-8.0, 8.0, 257, dtype=np.float64)
        tanh_lut = np.clip(np.rint(np.tanh(tanh_x) * (1 << 15)), -32768, 32767).astype(np.int64)
        return cls(
            w1=q("mlp_extractor.policy_net.0.weight"),
            b1=q("mlp_extractor.policy_net.0.bias"),
            w2=q("mlp_extractor.policy_net.2.weight"),
            b2=q("mlp_extractor.policy_net.2.bias"),
            wo=q("action_net.weight"),
            bo=q("action_net.bias"),
            tanh_lut=tanh_lut,
        )

    def _tanh_vec(self, acc_q29: np.ndarray) -> np.ndarray:
        idx = np.where(
            acc_q29 <= -4294967296,
            0,
            np.where(
                acc_q29 >= 4294967296,
                256,
                (acc_q29 + 4294967296 + 16777216) >> 25,
            ),
        )
        return self.tanh_lut[idx]

    def predict_action(self, obs_q15: np.ndarray) -> int:
        x = obs_q15.astype(np.int64)
        h1_acc = (self.b1 << 15) + (self.w1 @ x)
        h1 = self._tanh_vec(h1_acc)
        h2_acc = (self.b2 << 15) + (self.w2 @ h1)
        h2 = self._tanh_vec(h2_acc)
        logits = (self.bo << 15) + (self.wo @ h2)
        return 1 if int(logits[1]) > int(logits[0]) else 0


def evaluate_actor_on_fpga(
    actor: Q214ActorSim,
    seeds: List[int],
    difficulty: int = 1,
    max_steps: int = 3000,
    use_safety: bool = False,
) -> Dict[str, float]:
    scores = []
    safety_hits = 0
    total_steps = 0
    core = FpgaHelicopterCore(difficulty_level=difficulty)

    for seed in seeds:
        core.reset(lfsr_seed=seed, difficulty_level=difficulty)
        # 对齐 FPGA 复位第 1 帧默认油门 0
        core.step(0)
        for _ in range(max_steps - 1):
            if core.game_over:
                break
            obs_q15 = core.get_obs_q15()
            nn_action = actor.predict_action(obs_q15)
            if use_safety:
                override, safe_act = core.safety_governor()
                if override:
                    safety_hits += 1
                    act = safe_act
                else:
                    act = nn_action
            else:
                act = nn_action
            core.step(act)
            total_steps += 1
        scores.append(core.score)

    arr = np.array(scores, dtype=np.float64)
    return {
        "seed_1ace": float(scores[0]),
        "mean": float(np.mean(arr)),
        "median": float(np.median(arr)),
        "min": float(np.min(arr)),
        "max": float(np.max(arr)),
        "pass_3000_pct": float(np.mean(arr >= max_steps) * 100.0),
        "safety_rate_pct": (safety_hits / max(1, total_steps)) * 100.0,
    }


def main() -> None:
    parser = argparse.ArgumentParser(description="FPGA Q2.14 定点纯神经网络 100 路线离线体检")
    parser.add_argument("--weights", type=Path, default=None, help="7 个 .hex 权重目录")
    parser.add_argument("--model", type=Path, default=None, help="SB3 .zip 模型文件")
    parser.add_argument("--routes", type=int, default=100, help="测试路线数量（默认 100，第 1 条为 0x1ACE）")
    parser.add_argument("--difficulty", type=int, default=1, choices=[0, 1, 2], help="0=简单 1=普通 2=困难")
    parser.add_argument("--max-steps", type=int, default=3000, help="单局满分上限帧数")
    args = parser.parse_args()

    if args.model is not None:
        from stable_baselines3 import PPO

        model = PPO.load(str(args.model), device="cpu")
        actor = Q214ActorSim.from_sb3_model(model)
        label = f"SB3 Model ({args.model.name}) -> Q2.14"
    else:
        wdir = args.weights or (ROOT_DIR / "fpga_helicopter" / "step6" / "weights")
        actor = Q214ActorSim.from_hex_dir(wdir)
        label = f"FPGA HEX Weights ({wdir})"

    seeds = make_benchmark_seeds(args.routes)
    diff_name = {0: "EASY(120px/3px)", 1: "NORMAL(100px/4px)", 2: "HARD(80px/5px)"}[args.difficulty]

    print(f"===== FPGA Q2.14 离线体检: {label} =====")
    print(f"测试难度: {diff_name} | 路线数: {args.routes} (含硬件开机种子 0x1ACE) | 上限: {args.max_steps} 帧\n")

    pure = evaluate_actor_on_fpga(actor, seeds, difficulty=args.difficulty, max_steps=args.max_steps, use_safety=False)
    print("【1. 纯神经网络（彻底拔掉安全监督拐杖！）】")
    print(f"  开机路线 0x1ACE 得分 : {pure['seed_1ace']:6.0f} / {args.max_steps}")
    print(f"  {args.routes} 路线平均得分     : {pure['mean']:7.1f}  (中位数 {pure['median']:.1f}, 最低 {pure['min']:.0f})")
    print(f"  满分通关率 (>=3000)  : {pure['pass_3000_pct']:5.1f}%")

    safe = evaluate_actor_on_fpga(actor, seeds, difficulty=args.difficulty, max_steps=args.max_steps, use_safety=True)
    print("\n【2. 对照组：加上旧版安全监督】")
    print(f"  开机路线 0x1ACE 得分 : {safe['seed_1ace']:6.0f} / {args.max_steps}")
    print(f"  {args.routes} 路线平均得分     : {safe['mean']:7.1f}  (中位数 {safe['median']:.1f}, 最低 {safe['min']:.0f})")
    print(f"  满分通关率 (>=3000)  : {safe['pass_3000_pct']:5.1f}% | 安全监督出手占比: {safe['safety_rate_pct']:.2f}%")


if __name__ == "__main__":
    main()
