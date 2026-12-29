"""Export the trained SB3 PPO actor as fixed-point FPGA ROM images.

The exporter intentionally includes only the actor (policy) MLP. The critic
is used during PPO training and is not needed for deterministic inference.
"""

from __future__ import annotations

import argparse
import hashlib
import json
from pathlib import Path

import numpy as np
from stable_baselines3 import PPO


ROOT = Path(__file__).resolve().parents[1]
DEFAULT_MODEL = ROOT / "rl_lab" / "models" / "ppo_heli_32x32.zip"
DEFAULT_OUT = ROOT / "fpga_helicopter" / "step6" / "weights"
WEIGHT_SCALE = 1 << 14  # signed Q2.14 stored in 16 bits

ACTOR_TENSORS = (
    ("layer1_weight", "mlp_extractor.policy_net.0.weight"),
    ("layer1_bias", "mlp_extractor.policy_net.0.bias"),
    ("layer2_weight", "mlp_extractor.policy_net.2.weight"),
    ("layer2_bias", "mlp_extractor.policy_net.2.bias"),
    ("action_weight", "action_net.weight"),
    ("action_bias", "action_net.bias"),
)


def quantize_q214(values: np.ndarray) -> tuple[np.ndarray, float]:
    scaled = np.rint(values.astype(np.float64) * WEIGHT_SCALE)
    clipped = np.clip(scaled, -32768, 32767).astype(np.int16)
    max_abs_error = float(np.max(np.abs(clipped.astype(np.float64) / WEIGHT_SCALE - values)))
    return clipped, max_abs_error


def write_hex(path: Path, values: np.ndarray, depth: int | None = None) -> None:
    flat = values.reshape(-1)
    if depth is not None and depth < flat.size:
        raise ValueError(f"ROM depth {depth} is smaller than the tensor size {flat.size}")
    if depth is not None and depth > flat.size:
        flat = np.pad(flat, (0, depth - flat.size), constant_values=0)
    path.write_text("".join(f"{int(v) & 0xFFFF:04x}\n" for v in flat), encoding="ascii")


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--model", type=Path, default=DEFAULT_MODEL)
    parser.add_argument("--out", type=Path, default=DEFAULT_OUT)
    args = parser.parse_args()

    model_path = args.model.resolve()
    output_dir = args.out.resolve()
    if not model_path.is_file():
        raise FileNotFoundError(f"PPO checkpoint not found: {model_path}")

    model = PPO.load(str(model_path), device="cpu")
    if tuple(model.observation_space.shape or ()) != (10,):
        raise ValueError(f"Expected 10 observations, got {model.observation_space}")
    if getattr(model.action_space, "n", None) != 2:
        raise ValueError(f"Expected Discrete(2) actions, got {model.action_space}")

    state = model.policy.state_dict()
    output_dir.mkdir(parents=True, exist_ok=True)
    tensor_manifest: dict[str, dict[str, object]] = {}
    for filename, key in ACTOR_TENSORS:
        if key not in state:
            raise KeyError(f"Actor tensor missing from checkpoint: {key}")
        source = state[key].detach().cpu().numpy()
        quantized, max_error = quantize_q214(source)
        target = output_dir / f"{filename}.hex"
        rom_depth = {"layer1_weight": 512, "layer2_weight": 1024, "action_weight": 64,
                     "layer1_bias": 32, "layer2_bias": 32, "action_bias": 2}[filename]
        write_hex(target, quantized, depth=rom_depth)
        tensor_manifest[filename] = {
            "source_key": key,
            "shape": list(source.shape),
            "layout": "row_major_output_by_input" if source.ndim == 2 else "output_order",
            "format": "signed_int16_Q2.14",
            "file": target.name,
            "elements": int(source.size),
            "max_abs_quantization_error": max_error,
        }

    # Uniform tanh ROM: 257 samples from -8.0 to +8.0 in 1/16 steps,
    # returned as signed Q1.15. Values outside the domain saturate at ends.
    tanh_x = np.linspace(-8.0, 8.0, 257, dtype=np.float64)
    tanh_q15 = np.clip(np.rint(np.tanh(tanh_x) * (1 << 15)), -32768, 32767).astype(np.int16)
    write_hex(output_dir / "tanh_lut.hex", tanh_q15, depth=512)
    tensor_manifest["tanh_lut"] = {
        "shape": [257],
        "layout": "ascending_input_from_minus8_to_plus8_step_1_over_16",
        "format": "signed_int16_Q1.15",
        "file": "tanh_lut.hex",
        "elements": 257,
        "index_hint": "clamp the Q3.29 preactivation to [-8,+8], then index = round((x+8)*16)",
    }

    manifest = {
        "source_model": str(model_path),
        "source_sha256": hashlib.sha256(model_path.read_bytes()).hexdigest(),
        "observation_count": 10,
        "action_count": 2,
        "actor_architecture": [10, 32, 32, 2],
        "hidden_activation": "tanh",
        "weight_format": "signed_int16_Q2.14",
        "input_format": "unsigned_Q0.15 [0,1]",
        "accumulator_guidance": "signed >=40-bit; product scale Q3.29; add bias shifted left 15 before rescaling",
        "decision": "deterministic argmax of the two action logits; softmax is unnecessary",
        "tensors": tensor_manifest,
        "excluded_training_only_tensors": ["value_net.*", "mlp_extractor.value_net.*"],
    }
    (output_dir / "manifest.json").write_text(
        json.dumps(manifest, ensure_ascii=False, indent=2) + "\n", encoding="utf-8"
    )
    print(f"Exported actor ROM images to {output_dir}")
    print("Architecture: 10 -> 32(tanh) -> 32(tanh) -> 2 logits")
    print(f"Checkpoint SHA-256: {manifest['source_sha256']}")


if __name__ == "__main__":
    main()
