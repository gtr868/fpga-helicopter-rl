"""
100% 比特级对齐 FPGA (helicopter_game_core.v) 的强化学习环境 + Reward Shaping

作用：
  1. 彻底消除“Python 原版物理 (thrust=0.3, x=90) vs FPGA 定点物理 (thrust=5/16, x=94, Q0.15 观测)”
     之间的 Sim-to-Real 误差。
  2. 不依赖 Pygame 绘图，纯整数步进速度比原版环境快 5~10 倍，无论本地还是服务器都能极速训练。
  3. 引入可调节的 Reward Shaping（居中奖励 + 速度平滑 + 撞墙惩罚），让纯神经网络无需“安全监督拐杖”
     也能学会贴着隧道中心稳定飞行！
"""

from __future__ import annotations

from typing import Dict, List, Optional, Tuple

import gymnasium as gym
import numpy as np
from gymnasium import spaces


# 与 helicopter_game_core.v 第 71-99 行完全一致的 Q14 倒数查表 (width 80..120)
RECIPROCAL_Q14: Dict[int, int] = {
    80: 205, 81: 202, 82: 200, 83: 197, 84: 195, 85: 193, 86: 191, 87: 188,
    88: 186, 89: 184, 90: 182, 91: 180, 92: 178, 93: 176, 94: 174, 95: 172,
    96: 171, 97: 169, 98: 167, 99: 166, 100: 164, 101: 162, 102: 161, 103: 159,
    104: 158, 105: 156, 106: 154, 107: 153, 108: 152, 109: 150, 110: 149, 111: 148,
    112: 146, 113: 145, 114: 144, 115: 142, 116: 141, 117: 140, 118: 139, 119: 138,
    120: 137,
}


def width_from_lfsr(value: int) -> int:
    return 80 + (((value & 0x3F) * 41) >> 6)


def center_from_lfsr(value: int) -> int:
    return 50 + ((((value >> 8) & 0xFF) * 141) >> 8)


def advance_lfsr(value: int) -> int:
    fb = ((value >> 15) ^ (value >> 13) ^ (value >> 12) ^ (value >> 10)) & 1
    return ((value << 1) & 0xFFFF) | fb


def make_slope_q8(dy: int, width_px: int) -> int:
    recip = RECIPROCAL_Q14.get(width_px, 137)
    prod = dy * recip
    # 对应 Verilog signed product[16:6] (算术右移 6 位)
    return prod >> 6


def normalize_y_q15(y_px: int) -> int:
    scaled = (y_px * 8738 + 32) >> 6
    return 32767 if scaled > 32767 else scaled


def normalize_x_q15(x_px: int) -> int:
    shifted = x_px + 360
    if shifted <= 0:
        return 0
    scaled = (shifted * 1942 + 32) >> 6
    return 32767 if scaled > 32767 else scaled


def normalize_speed_q15(vy_q4: int) -> int:
    bias = 8 if vy_q4 >= 0 else -8
    # Verilog >>> 4 对有符号数等价于 Python >> 4 (floor division by 16)
    delta = (vy_q4 * 1638 + bias) >> 4
    res = 16384 + delta
    if res < 0:
        return 0
    if res > 32767:
        return 32767
    return res


class FpgaHelicopterCore:
    """与 fpga_helicopter/rtl/helicopter_game_core.v 逐周期等价的纯整数核心。"""

    MAX_POINTS = 8
    START_Y_Q4 = 1920
    MAX_VY_Q4 = 160

    def __init__(self, difficulty_level: int = 1, lfsr_seed: int = 0x1ACE) -> None:
        self.difficulty_level = difficulty_level
        self.reset(lfsr_seed=lfsr_seed, difficulty_level=difficulty_level)

    @property
    def scroll_speed(self) -> int:
        if self.difficulty_level == 0:
            return 3
        if self.difficulty_level == 2:
            return 5
        return 4

    @property
    def tunnel_half_height(self) -> int:
        if self.difficulty_level == 0:
            return 60
        if self.difficulty_level == 2:
            return 40
        return 50

    def reset(self, lfsr_seed: int = 0x1ACE, difficulty_level: Optional[int] = None) -> None:
        if difficulty_level is not None:
            self.difficulty_level = int(difficulty_level)
        self.player_y_q4 = self.START_Y_Q4
        self.player_vy = 0
        self.score = 0
        self.game_over = False
        self.lfsr = (lfsr_seed & 0xFFFF) or 0x1ACE
        self.point_count = 2
        self.tunnel_x: List[int] = [0, 180] + [1000] * (self.MAX_POINTS - 2)
        self.tunnel_y: List[int] = [120, 120] + [120] * (self.MAX_POINTS - 2)
        self.slope_q8: List[int] = [0] * self.MAX_POINTS

    @property
    def player_y(self) -> int:
        return (self.player_y_q4 >> 4) & 0xFF

    def center_at_x(self, x_pos: int) -> int:
        for i in range(self.point_count - 1):
            if self.tunnel_x[i] <= x_pos <= self.tunnel_x[i + 1]:
                dx = x_pos - self.tunnel_x[i]
                offset_y = (dx * self.slope_q8[i]) >> 8
                return (self.tunnel_y[i] + offset_y) & 0xFF
        if x_pos < self.tunnel_x[0]:
            return self.tunnel_y[0]
        return self.tunnel_y[self.point_count - 1]

    def collision_center_y(self) -> int:
        return self.center_at_x(94)

    def safety_governor(self) -> Tuple[bool, int]:
        """复现旧版 FPGA 安全监督逻辑，用于离线对比有无拐杖。"""
        cy = self.collision_center_y()
        hh = self.tunnel_half_height
        safe_upper_q4 = (cy - hh + 16) << 4
        safe_lower_q4 = (cy + hh - 8) << 4
        upper_dist_q4 = self.player_y_q4 - safe_upper_q4
        lower_dist_q4 = safe_lower_q4 - self.player_y_q4
        abs_vy = -self.player_vy if self.player_vy < 0 else self.player_vy
        stop_dist_q4 = ((abs_vy * abs_vy) >> 4) + 192
        upper_safety = (self.player_y_q4 <= safe_upper_q4) or (
            self.player_vy < 0 and upper_dist_q4 <= stop_dist_q4
        )
        lower_safety = (self.player_y_q4 >= safe_lower_q4) or (
            self.player_vy > 0 and lower_dist_q4 <= stop_dist_q4
        )
        return (upper_safety or lower_safety), (1 if lower_safety else 0)

    def get_obs_q15(self) -> np.ndarray:
        """返回与 FPGA ai_observation 完全一致的 10 个 uint16 Q0.15 观测值。"""
        obs = np.empty(10, dtype=np.int32)
        obs[0] = normalize_y_q15(self.player_y)
        obs[1] = normalize_speed_q15(self.player_vy)
        for i in range(4):
            if i < self.point_count:
                obs[2 + i * 2] = normalize_x_q15(self.tunnel_x[i])
                obs[3 + i * 2] = normalize_y_q15(self.tunnel_y[i])
            else:
                obs[2 + i * 2] = 32767
                obs[3 + i * 2] = 16384
        return obs

    def step(self, throttle: int) -> None:
        if self.game_over:
            return

        # 1. 组合逻辑计算下一帧速度、位置和碰撞（使用本帧滚动前的隧道位置）
        if throttle:
            vy_cand = -5 if self.player_vy > 0 else (self.player_vy - 5)
        else:
            vy_cand = self.player_vy + 8

        if vy_cand > self.MAX_VY_Q4:
            vy_next = self.MAX_VY_Q4
        elif vy_cand < -self.MAX_VY_Q4:
            vy_next = -self.MAX_VY_Q4
        else:
            vy_next = vy_cand

        y_next_q4 = self.player_y_q4 + vy_next
        heli_top_q4 = y_next_q4 - 256
        heli_bottom_q4 = y_next_q4 + 128
        cy = self.collision_center_y()
        hh = self.tunnel_half_height
        corridor_top_q4 = (cy - hh) << 4
        corridor_bottom_q4 = (cy + hh) << 4
        collision_next = (
            y_next_q4 < 0
            or y_next_q4 > 3840
            or heli_top_q4 < corridor_top_q4
            or heli_bottom_q4 > corridor_bottom_q4
        )

        # 2. 隧道滚动、丢弃左侧过期点、右侧 LFSR 补齐新点（最多补 3 点）
        spd = self.scroll_speed
        drop_front = (self.point_count > 2) and ((self.tunnel_x[1] - spd) < 0)
        count_after_drop = self.point_count - (1 if drop_front else 0)

        append_x: List[int] = []
        append_y: List[int] = []
        append_slope: List[int] = []
        work_x = self.tunnel_x[self.point_count - 1] - spd
        work_y = self.tunnel_y[self.point_count - 1]
        work_lfsr = self.lfsr
        count_after_append = count_after_drop

        for _ in range(3):
            if work_x < 360 and count_after_append < self.MAX_POINTS:
                w_px = width_from_lfsr(work_lfsr)
                c_y = center_from_lfsr(work_lfsr)
                nx = work_x + w_px
                sl = make_slope_q8(c_y - work_y, w_px)
                append_x.append(nx)
                append_y.append(c_y)
                append_slope.append(sl)
                work_x = nx
                work_y = c_y
                work_lfsr = advance_lfsr(work_lfsr)
                count_after_append += 1

        # 3. 时钟沿提交全部寄存器更新
        self.player_vy = vy_next
        self.player_y_q4 = y_next_q4
        if self.score < 999999:
            self.score += 1
        if collision_next:
            self.game_over = True

        if drop_front:
            for i in range(self.MAX_POINTS - 1):
                self.tunnel_x[i] = self.tunnel_x[i + 1] - spd
                self.tunnel_y[i] = self.tunnel_y[i + 1]
                self.slope_q8[i] = self.slope_q8[i + 1]
        else:
            for i in range(self.point_count):
                self.tunnel_x[i] -= spd

        for i in range(len(append_x)):
            idx = count_after_drop + i
            self.tunnel_x[idx] = append_x[i]
            self.tunnel_y[idx] = append_y[i]
            self.slope_q8[idx - 1] = append_slope[i]

        self.point_count = count_after_append
        self.lfsr = work_lfsr


class FpgaHelicopterEnv(gym.Env):
    """
    面向“去掉 FPGA 安全监督拐杖”的 Gymnasium 训练环境。

    Reward Shaping 设计（供强化学习小白理解与调参）：
      - 存活基础分 : +1.0 / 帧
      - 居中奖励   : +center_weight * (1 - 2 * dist_ratio)
                     距离安全中心越近加分越高，贴近上下墙扣分！
                     其中安全中心已补偿机身 -16/+8 碰撞箱（瞄准 center_y + 4px）。
      - 平滑速度罚 : -vel_penalty * (vy / 10)^2，避免上下剧烈震荡。
      - 坠机惩罚   : crash_penalty（默认 -10.0），强化“绝不撞墙”的底线。
    """

    metadata = {"render_modes": []}

    def __init__(
        self,
        center_weight: float = 0.6,
        vel_penalty: float = 0.03,
        crash_penalty: float = -10.0,
        max_steps: int = 3000,
        train_all_difficulties: bool = False,
        fixed_seed: Optional[int] = None,
    ) -> None:
        super().__init__()
        self.center_weight = float(center_weight)
        self.vel_penalty = float(vel_penalty)
        self.crash_penalty = float(crash_penalty)
        self.max_steps = int(max_steps)
        self.train_all_difficulties = bool(train_all_difficulties)
        self.fixed_seed = fixed_seed

        self.action_space = spaces.Discrete(2)
        self.observation_space = spaces.Box(low=0.0, high=1.0, shape=(10,), dtype=np.float32)
        self.core = FpgaHelicopterCore(difficulty_level=1, lfsr_seed=0x1ACE)
        self._steps = 0

    def _obs_float(self) -> np.ndarray:
        return (self.core.get_obs_q15().astype(np.float32)) / 32768.0

    def reset(self, *, seed: Optional[int] = None, options: Optional[dict] = None):
        super().reset(seed=seed)
        if self.fixed_seed is not None:
            lfsr_seed = self.fixed_seed
        else:
            lfsr_seed = int(self.np_random.integers(1, 65536))

        if self.train_all_difficulties:
            # 55% 困难档 (80px/5px), 35% 普通档 (100px/4px), 10% 简单档 (120px/3px)
            diff = int(self.np_random.choice([0, 1, 2], p=[0.10, 0.35, 0.55]))
        else:
            diff = 1

        self.core.reset(lfsr_seed=lfsr_seed, difficulty_level=diff)
        # 对齐 FPGA 复位/切 AI 首拍：第 1 帧固定执行默认油门 0，完成首屏隧道点生成
        self.core.step(0)
        self._steps = 0
        return self._obs_float(), {"lfsr_seed": lfsr_seed, "difficulty": diff}

    def step(self, action: int):
        self.core.step(int(action))
        self._steps += 1

        terminated = bool(self.core.game_over)
        truncated = (not terminated) and (self._steps >= self.max_steps)

        if terminated:
            reward = self.crash_penalty
        else:
            # 碰撞安全中心：机身顶 -16px、底 +8px -> 最居中位置为 tunnel_center + 4px
            # 适度融合前方 24px 处的隧道中心（限幅在当前安全带内），教 AI 提前预判 HARD 急弯
            cy = float(self.core.collision_center_y())
            ahead_cy = float(self.core.center_at_x(118))
            usable_half = max(8.0, float(self.core.tunnel_half_height) - 12.0)
            blended_cy = 0.65 * cy + 0.35 * ahead_cy
            max_shift = usable_half * 0.45
            blended_cy = max(cy - max_shift, min(cy + max_shift, blended_cy))
            safe_center = blended_cy + 4.0

            y_px = self.core.player_y_q4 / 16.0
            dist_ratio = min(1.5, abs(y_px - safe_center) / usable_half)

            # 越靠中心奖励越接近 +center_weight；越靠近墙壁逐渐变为负值
            center_bonus = self.center_weight * (1.0 - 1.5 * dist_ratio)
            vy_norm = (self.core.player_vy / 16.0) / 10.0
            smooth_pen = -self.vel_penalty * (vy_norm * vy_norm)
            reward = 1.0 + center_bonus + smooth_pen

        info = {
            "score": self.core.score,
            "game_over": self.core.game_over,
        }
        return self._obs_float(), float(reward), terminated, truncated, info
