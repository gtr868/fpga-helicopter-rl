"""
FPGA 直升机上位机：免显示器实时镜像显示 + 串口选择工具栏 + 60fps 遥测波形曲线

特点：
  1. 内置可视化串口工具栏：支持下拉选择串口（COMx / DEMO）、刷新端口、连接/断开、清空曲线。
  2. 即使启动时未插开发板也不会闪退，插好 Type-C 后点“刷新 -> 连接”即可。
  3. 兼容直接 Python 运行与 PyInstaller 打包成独立 .exe 桌面软件。
"""

from __future__ import annotations

import argparse
import math
import struct
import sys
import time
from collections import deque
from dataclasses import dataclass
from pathlib import Path
from typing import List, Optional, Tuple

import pygame

try:
    import serial
    import serial.tools.list_ports
except ImportError:
    serial = None


PACKET_HEADER = b"\xaa\x55"
PACKET_LEN = 32
GAME_W = 360
GAME_H = 240
SCALE = 2
VIEW_W = GAME_W * SCALE  # 720
VIEW_H = GAME_H * SCALE  # 480
PANEL_W = 430
TOOLBAR_H = 44
WIN_W = VIEW_W + PANEL_W + 24
WIN_H = TOOLBAR_H + VIEW_H + 22
HELI_X = 94

DIFF_NAMES = {0: "EASY", 1: "NORMAL", 2: "HARD"}


def resource_path(rel_path: str) -> Path:
    """兼容源码运行与 PyInstaller --onefile 打包后的资源路径。"""
    base = getattr(sys, "_MEIPASS", None)
    if base:
        p = Path(base) / rel_path
        if p.exists():
            return p
    return Path(__file__).resolve().parent.parent / rel_path


@dataclass
class TelemetryFrame:
    safety_override: bool
    ai_mode: bool
    debug_view: bool
    paused: bool
    game_over: bool
    throttle: bool
    difficulty: int
    player_y: int
    player_vy: float
    center_y: int
    half_height: int
    score: int
    point_count: int
    tunnel_points: List[Tuple[int, int]]
    seq: int
    beep_enabled: bool = True


def encode_telemetry_packet(frame: TelemetryFrame) -> bytes:
    flags = (
        ((1 if frame.safety_override else 0) << 7)
        | ((1 if frame.ai_mode else 0) << 6)
        | ((1 if frame.debug_view else 0) << 5)
        | ((1 if frame.paused else 0) << 4)
        | ((1 if frame.game_over else 0) << 3)
        | ((1 if frame.throttle else 0) << 2)
        | (frame.difficulty & 0x03)
    )
    vy_q4 = max(-160, min(160, int(round(frame.player_vy * 16.0))))
    score = frame.score & 0xFFFFF
    pts = list(frame.tunnel_points[:6])
    while len(pts) < 6:
        pts.append((1000, 120))

    body = bytearray()
    body.extend(
        struct.pack(
            ">BBhBBBBBB",
            flags,
            frame.player_y & 0xFF,
            vy_q4,
            frame.center_y & 0xFF,
            frame.half_height & 0xFF,
            (score >> 16) & 0xFF,
            (score >> 8) & 0xFF,
            score & 0xFF,
            ((0x80 if frame.beep_enabled else 0x00) | (frame.point_count & 0x0F)),
        )
    )
    for tx, ty in pts:
        body.extend(struct.pack(">hB", int(tx), int(ty) & 0xFF))
    body.append(frame.seq & 0xFF)

    checksum = 0
    for b in body:
        checksum ^= b
    return PACKET_HEADER + bytes(body) + bytes([checksum])


def decode_telemetry_packet(pkt: bytes) -> Optional[TelemetryFrame]:
    if len(pkt) != PACKET_LEN or pkt[0] != 0xAA or pkt[1] != 0x55:
        return None
    xor_val = 0
    for b in pkt[2:31]:
        xor_val ^= b
    if xor_val != pkt[31]:
        return None

    flags, py, vy_q4, cy, hh, s_hi, s_mid, s_lo, pt_cnt_raw = struct.unpack(">BBhBBBBBB", pkt[2:12])
    beep_enabled = bool(pt_cnt_raw & 0x80)
    pt_cnt = pt_cnt_raw & 0x0F
    score = (s_hi << 16) | (s_mid << 8) | s_lo
    pts: List[Tuple[int, int]] = []
    offset = 12
    valid_pts = min(6, pt_cnt)
    for idx in range(6):
        tx, ty = struct.unpack(">hB", pkt[offset : offset + 3])
        offset += 3
        if idx < valid_pts:
            pts.append((tx, ty))
    seq = pkt[30]

    return TelemetryFrame(
        safety_override=bool(flags & 0x80),
        ai_mode=bool(flags & 0x40),
        debug_view=bool(flags & 0x20),
        paused=bool(flags & 0x10),
        game_over=bool(flags & 0x08),
        throttle=bool(flags & 0x04),
        difficulty=flags & 0x03,
        player_y=py,
        player_vy=vy_q4 / 16.0,
        center_y=cy,
        half_height=hh,
        score=score,
        point_count=pt_cnt,
        tunnel_points=pts,
        seq=seq,
        beep_enabled=beep_enabled,
    )


class PacketStreamParser:
    def __init__(self) -> None:
        self.buf = bytearray()
        self.bad_checksums = 0

    def reset(self) -> None:
        self.buf.clear()
        self.bad_checksums = 0

    def feed(self, data: bytes) -> List[TelemetryFrame]:
        if data:
            self.buf.extend(data)
        frames: List[TelemetryFrame] = []
        while len(self.buf) >= PACKET_LEN:
            idx = self.buf.find(PACKET_HEADER)
            if idx < 0:
                del self.buf[:-1]
                break
            if idx > 0:
                del self.buf[:idx]
            if len(self.buf) < PACKET_LEN:
                break
            pkt = bytes(self.buf[:PACKET_LEN])
            frame = decode_telemetry_packet(pkt)
            if frame is not None:
                frames.append(frame)
                del self.buf[:PACKET_LEN]
            else:
                self.bad_checksums += 1
                del self.buf[:2]
        return frames


def scan_port_options() -> List[Tuple[str, str]]:
    """返回可选端口列表 [(device_id, display_label), ...]，优先把 CH340 排在最前。"""
    items: List[Tuple[int, str, str]] = []
    if serial is not None:
        for p in serial.tools.list_ports.comports():
            desc = (p.description or "").strip()
            upper = f"{desc} {p.manufacturer or ''}".upper()
            if any(k in upper for k in ("CH340", "USB-SERIAL", "USB SERIAL", "UART", "CP210", "FTDI")):
                prio = 0
            elif "蓝牙" in desc or "BLUETOOTH" in upper:
                prio = 2
            else:
                prio = 1
            short_desc = desc[:22] + ("..." if len(desc) > 22 else "")
            items.append((prio, p.device, f"{p.device} - {short_desc}" if short_desc else p.device))
    items.sort(key=lambda x: (x[0], x[1]))
    result = [(dev, label) for _, dev, label in items]
    result.append(("DEMO", "DEMO - 离线仿真演示"))
    return result


class DemoPacketSource:
    def __init__(self) -> None:
        self.t = 0
        self.y = 120.0
        self.vy = 0.0
        self.beep_enabled = True

    def read_bytes(self) -> bytes:
        self.t += 1
        cy = int(120 + 48 * math.sin(self.t * 0.035))
        err = self.y - cy
        throttle = (err + self.vy * 4.5) > 0
        if throttle:
            self.vy = -0.3125 if self.vy > 0 else max(-10.0, self.vy - 0.3125)
        else:
            self.vy = min(10.0, self.vy + 0.5)
        self.y = max(20.0, min(220.0, self.y + self.vy))

        pts = []
        base_x = -(self.t * 4) % 100
        for k in range(6):
            px = base_x + k * 100
            py = int(120 + 48 * math.sin((self.t + (px - HELI_X) * 0.25) * 0.035))
            pts.append((px, max(50, min(190, py))))

        frame = TelemetryFrame(
            safety_override=abs(self.y - cy) > 34,
            ai_mode=True,
            debug_view=True,
            paused=False,
            game_over=False,
            throttle=throttle,
            difficulty=1,
            player_y=int(round(self.y)),
            player_vy=self.vy,
            center_y=cy,
            half_height=50,
            score=self.t,
            point_count=6,
            tunnel_points=pts,
            seq=self.t & 0xFF,
            beep_enabled=self.beep_enabled,
        )
        return encode_telemetry_packet(frame)


def load_font(size: int) -> pygame.font.Font:
    ttf = resource_path("ref_helicopter_rl/assets/ark-pixel-12px-monospaced-zh_cn.ttf")
    if ttf.is_file():
        try:
            return pygame.font.Font(str(ttf), size)
        except Exception:
            pass
    return pygame.font.Font(None, size)


def load_helicopter_frames() -> List[pygame.Surface]:
    asset = resource_path("ref_helicopter_rl/assets/helicopter.png")
    if asset.is_file():
        try:
            sheet = pygame.image.load(str(asset)).convert_alpha()
            rects = [
                pygame.Rect(0, 0, 29, 20),
                pygame.Rect(29, 0, 29, 20),
                pygame.Rect(0, 20, 29, 20),
                pygame.Rect(29, 20, 29, 20),
            ]
            return [sheet.subsurface(r) for r in rects]
        except Exception:
            pass
    return []


def draw_button(
    screen: pygame.Surface,
    rect: pygame.Rect,
    text: str,
    font: pygame.font.Font,
    bg: Tuple[int, int, int],
    border: Tuple[int, int, int],
    fg: Tuple[int, int, int] = (235, 240, 250),
) -> None:
    pygame.draw.rect(screen, bg, rect, border_radius=5)
    pygame.draw.rect(screen, border, rect, 1, border_radius=5)
    lbl = font.render(text, True, fg)
    screen.blit(lbl, lbl.get_rect(center=rect.center))


def draw_game_mirror(
    canvas: pygame.Surface,
    frame: Optional[TelemetryFrame],
    trail: deque,
    heli_sprites: List[pygame.Surface],
    anim_tick: int,
    status_hint: str,
    font_small: pygame.font.Font,
    font_big: pygame.font.Font,
) -> None:
    canvas.fill((58, 0, 109))
    if frame is None:
        msg = font_big.render("等待连接 FPGA 串口...", True, (255, 220, 120))
        canvas.blit(msg, msg.get_rect(center=(GAME_W // 2, GAME_H // 2 - 16)))
        tip = font_small.render(status_hint[:44], True, (215, 210, 245))
        canvas.blit(tip, tip.get_rect(center=(GAME_W // 2, GAME_H // 2 + 12)))
        tip2 = font_small.render("在上方选择 CH340 串口并点【连接】", True, (170, 220, 255))
        canvas.blit(tip2, tip2.get_rect(center=(GAME_W // 2, GAME_H // 2 + 32)))
        return

    scroll = frame.score // 2
    for s in range(28):
        sx = (s * 47 - scroll) % GAME_W
        sy = (s * 73 + 19) % GAME_H
        col = (255, 160, 255) if (s & 1) else (190, 120, 255)
        canvas.set_at((sx, sy), col)

    pts = frame.tunnel_points
    if len(pts) >= 2:
        hh = frame.half_height
        top_poly = [(x, max(0, y - hh)) for x, y in pts] + [(GAME_W + 40, 0), (-40, 0)]
        bot_poly = [(x, min(GAME_H, y + hh)) for x, y in pts] + [(GAME_W + 40, GAME_H), (-40, GAME_H)]
        pygame.draw.polygon(canvas, (118, 90, 20), top_poly)
        pygame.draw.polygon(canvas, (118, 90, 20), bot_poly)
        pygame.draw.lines(canvas, (168, 132, 34), False, [(x, max(0, y - hh)) for x, y in pts], 2)
        pygame.draw.lines(canvas, (168, 132, 34), False, [(x, min(GAME_H, y + hh)) for x, y in pts], 2)

        if frame.debug_view:
            pygame.draw.lines(canvas, (110, 110, 150), False, pts, 1)
            for px, py in pts:
                if -5 <= px <= GAME_W + 5:
                    pygame.draw.circle(canvas, (255, 220, 80), (px, py), 2)

    if frame.debug_view and len(trail) >= 2:
        trail_pts = [(HELI_X - (len(trail) - 1 - i) * 4, ty) for i, ty in enumerate(trail)]
        trail_pts = [(x, y) for x, y in trail_pts if x >= 0]
        if len(trail_pts) >= 2:
            pygame.draw.lines(canvas, (255, 60, 60), False, trail_pts, 1)

    if heli_sprites:
        idx = (anim_tick // 2) % 2 if frame.player_vy < 0 else (2 + (anim_tick % 2))
        spr = heli_sprites[idx]
        canvas.blit(spr, spr.get_rect(center=(HELI_X, frame.player_y - 3)))
    else:
        pygame.draw.rect(canvas, (0, 240, 255), pygame.Rect(HELI_X - 14, frame.player_y - 8, 28, 14), border_radius=3)
        pygame.draw.line(canvas, (255, 255, 255), (HELI_X - 16, frame.player_y - 10), (HELI_X + 16, frame.player_y - 10), 2)

    if frame.debug_view:
        y0 = frame.player_y
        y1 = max(2, min(GAME_H - 2, int(round(y0 + frame.player_vy * 8.0))))
        pygame.draw.line(canvas, (0, 255, 100), (HELI_X, y0), (HELI_X, y1), 1)
        if abs(y1 - y0) >= 3:
            d = 1 if y1 > y0 else -1
            pygame.draw.line(canvas, (0, 255, 100), (HELI_X, y1), (HELI_X - 3, y1 - d * 3), 1)
            pygame.draw.line(canvas, (0, 255, 100), (HELI_X, y1), (HELI_X + 3, y1 - d * 3), 1)

    if frame.game_over:
        pygame.draw.line(canvas, (255, 40, 40), (HELI_X - 16, frame.player_y - 16), (HELI_X + 16, frame.player_y + 16), 3)
        pygame.draw.line(canvas, (255, 40, 40), (HELI_X + 16, frame.player_y - 16), (HELI_X - 16, frame.player_y + 16), 3)
        over = font_big.render("坠机 (按 KEY0 重开)", True, (255, 85, 85))
        canvas.blit(over, over.get_rect(center=(GAME_W // 2, GAME_H // 2)))
    elif frame.paused:
        pmsg = font_big.render("已暂停 (按 KEY3 继续)", True, (255, 230, 90))
        canvas.blit(pmsg, pmsg.get_rect(center=(GAME_W // 2, GAME_H // 2)))

    hud_bg = pygame.Surface((GAME_W, 20), pygame.SRCALPHA)
    hud_bg.fill((0, 0, 0, 155))
    canvas.blit(hud_bg, (0, 0))
    mode_str = "FPGA AI" if frame.ai_mode else "MANUAL"
    mode_col = (80, 255, 140) if frame.ai_mode else (120, 210, 255)
    diff_str = DIFF_NAMES.get(frame.difficulty, "?")
    canvas.blit(font_small.render(f"SCORE:{frame.score:06d}", True, (255, 255, 255)), (6, 4))
    canvas.blit(font_small.render(mode_str, True, mode_col), (122, 4))
    canvas.blit(font_small.render(diff_str, True, (255, 210, 100)), (200, 4))
    if frame.ai_mode and frame.safety_override:
        canvas.blit(font_small.render("SAFETY!", True, (255, 120, 40)), (278, 4))


def draw_telemetry_panel(
    screen: pygame.Surface,
    x0: int,
    y0: int,
    w: int,
    h: int,
    history: deque,
    latest: Optional[TelemetryFrame],
    port_label: str,
    rx_fps: float,
    total_pkts: int,
    bad_crc: int,
    dropped: int,
    font_title: pygame.font.Font,
    font_mono: pygame.font.Font,
) -> None:
    pygame.draw.rect(screen, (20, 24, 34), pygame.Rect(x0, y0, w, h), border_radius=8)
    pygame.draw.rect(screen, (55, 65, 88), pygame.Rect(x0, y0, w, h), 1, border_radius=8)

    c1 = pygame.Rect(x0 + 14, y0 + 28, w - 28, 165)
    screen.blit(font_title.render("1. 高度 Y vs 隧道安全通道 (0~240 px)", True, (220, 230, 250)), (c1.x, y0 + 8))
    pygame.draw.rect(screen, (12, 16, 24), c1)
    pygame.draw.rect(screen, (60, 72, 95), c1, 1)

    c2 = pygame.Rect(x0 + 14, y0 + 222, w - 28, 145)
    screen.blit(font_title.render("2. 竖直速度 Vy (-10~+10) & 油门脉冲", True, (220, 230, 250)), (c2.x, y0 + 202))
    pygame.draw.rect(screen, (12, 16, 24), c2)
    pygame.draw.rect(screen, (60, 72, 95), c2, 1)
    mid_y2 = c2.y + c2.h // 2
    pygame.draw.line(screen, (55, 65, 85), (c2.x, mid_y2), (c2.right, mid_y2), 1)

    n = len(history)
    if n >= 2:
        max_len = history.maxlen or 240
        dx = c1.w / max(1, max_len - 1)
        x_start = c1.right - (n - 1) * dx

        top_pts, bot_pts, ctr_pts, ply_pts, vy_pts = [], [], [], [], []
        for i, f in enumerate(history):
            px = int(round(x_start + i * dx))
            top_y = c1.y + int(round(max(0, f.center_y - f.half_height) / 240.0 * c1.h))
            bot_y = c1.y + int(round(min(240, f.center_y + f.half_height) / 240.0 * c1.h))
            ctr_y = c1.y + int(round(f.center_y / 240.0 * c1.h))
            ply_y = c1.y + int(round(f.player_y / 240.0 * c1.h))
            top_pts.append((px, top_y))
            bot_pts.append((px, bot_y))
            ctr_pts.append((px, ctr_y))
            ply_pts.append((px, ply_y))

            if f.ai_mode and f.safety_override:
                pygame.draw.line(screen, (140, 55, 20), (px, c1.y + 1), (px, c1.bottom - 1), 1)
            if f.throttle:
                pygame.draw.line(screen, (180, 75, 45), (px, c2.bottom - 1), (px, c2.bottom - 22), 2)

            vy_clamped = max(-10.0, min(10.0, f.player_vy))
            vy_py = mid_y2 + int(round((vy_clamped / 10.0) * (c2.h * 0.42)))
            vy_pts.append((px, vy_py))

        pygame.draw.lines(screen, (130, 110, 45), False, top_pts, 1)
        pygame.draw.lines(screen, (130, 110, 45), False, bot_pts, 1)
        pygame.draw.lines(screen, (220, 200, 80), False, ctr_pts, 1)
        pygame.draw.lines(screen, (0, 235, 255), False, ply_pts, 2)
        pygame.draw.lines(screen, (90, 255, 130), False, vy_pts, 2)

    info_y = y0 + 378
    if latest is not None:
        stats = [
            f"端口: {port_label} | 帧率: {rx_fps:4.1f} Hz | 累计帧: {total_pkts}",
            f"高度Y:{latest.player_y:3d}  中心:{latest.center_y:3d}  速度:{latest.player_vy:+5.2f}  油门:{int(latest.throttle)}",
            f"校验错: {bad_crc}   丢帧: {dropped}   安全监督: {'触发' if latest.safety_override else '未触发'}",
        ]
    else:
        stats = [
            f"端口: {port_label} | 帧率: 0.0 Hz",
            "尚未收到 FPGA 0xAA 0x55 遥测数据包...",
            f"校验错: {bad_crc}   丢帧: {dropped}",
        ]

    for idx, line in enumerate(stats):
        screen.blit(font_mono.render(line, True, (195, 210, 235)), (x0 + 14, info_y + idx * 20))

    led_y = y0 + 448
    led_states = [
        ("LED1:油门", bool(latest and latest.throttle), (255, 190, 40)),
        ("LED2:AI", bool(latest and latest.ai_mode), (60, 255, 120)),
        ("LED3:坠机", bool(latest and latest.game_over), (255, 70, 70)),
        ("LED4:通信", rx_fps > 5.0, (80, 180, 255)),
    ]
    for i, (label, on, color) in enumerate(led_states):
        lx = x0 + 20 + i * 100
        pygame.draw.circle(screen, color if on else (50, 55, 65), (lx, led_y + 7), 6)
        pygame.draw.circle(screen, (140, 150, 170), (lx, led_y + 7), 6, 1)
        screen.blit(font_mono.render(label, True, (210, 220, 235)), (lx + 11, led_y))


def run_self_test() -> None:
    demo = DemoPacketSource()
    parser = PacketStreamParser()
    raw = bytearray(b"\x00\xff\xaa\x12noise")
    for _ in range(10):
        raw.extend(demo.read_bytes())
    frames = parser.feed(bytes(raw))
    assert len(frames) == 10 and frames[0].seq == 1 and frames[-1].seq == 10
    assert parser.bad_checksums == 0
    print(f"Protocol self-test PASSED: {len(frames)}/10 frames OK")


def main() -> None:
    parser = argparse.ArgumentParser(description="FPGA 直升机串口实时镜像与遥测上位机")
    parser.add_argument("--port", type=str, default=None, help="初始串口号，如 COM5")
    parser.add_argument("--baud", type=int, default=115200, help="波特率（默认 115200）")
    parser.add_argument("--demo", action="store_true", help="启动时直接进入离线演示模式")
    parser.add_argument("--self-test", action="store_true", help="仅跑协议自测后退出")
    args = parser.parse_args()

    if args.self_test:
        run_self_test()
        return

    pygame.init()
    screen = pygame.display.set_mode((WIN_W, WIN_H))
    pygame.display.set_caption("FPGA 直升机上位机 - 实时镜像 & 遥测曲线")
    clock = pygame.time.Clock()

    canvas = pygame.Surface((GAME_W, GAME_H))
    heli_sprites = load_helicopter_frames()
    font_small = load_font(12)
    font_big = load_font(18)
    font_title = load_font(13)
    font_mono = load_font(12)

    port_options = scan_port_options()
    selected_idx = 0
    if args.demo:
        for i, (dev, _) in enumerate(port_options):
            if dev == "DEMO":
                selected_idx = i
                break
    elif args.port:
        found = False
        for i, (dev, _) in enumerate(port_options):
            if dev.upper() == args.port.upper():
                selected_idx = i
                found = True
                break
        if not found:
            port_options.insert(0, (args.port, f"{args.port} (手动指定)"))
            selected_idx = 0

    ser = None
    demo_src: Optional[DemoPacketSource] = None
    connected_label = "未连接"
    status_hint = "请选择串口后点击【连接】"
    dropdown_open = False
    beep_enabled = True

    stream_parser = PacketStreamParser()
    history: deque = deque(maxlen=240)
    trail: deque = deque(maxlen=24)
    latest: Optional[TelemetryFrame] = None
    total_pkts = 0
    dropped = 0
    last_seq: Optional[int] = None
    fps_counter = 0
    fps_t0 = time.monotonic()
    rx_fps = 0.0
    anim_tick = 0

    def clear_buffers() -> None:
        nonlocal latest, total_pkts, dropped, last_seq, fps_counter, rx_fps
        stream_parser.reset()
        history.clear()
        trail.clear()
        latest = None
        total_pkts = 0
        dropped = 0
        last_seq = None
        fps_counter = 0
        rx_fps = 0.0

    def disconnect() -> None:
        nonlocal ser, demo_src, connected_label, status_hint
        if ser is not None:
            try:
                ser.close()
            except Exception:
                pass
            ser = None
        demo_src = None
        connected_label = "未连接"
        status_hint = "已断开连接，可切换串口重新连接"

    def connect_selected() -> None:
        nonlocal ser, demo_src, connected_label, status_hint
        disconnect()
        clear_buffers()
        dev, _ = port_options[selected_idx]
        if dev == "DEMO":
            demo_src = DemoPacketSource()
            connected_label = "DEMO"
            status_hint = "离线仿真模式运行中"
            return
        if serial is None:
            status_hint = "缺少 pyserial 库"
            return
        try:
            ser = serial.Serial(dev, baudrate=args.baud, timeout=0)
            ser.reset_input_buffer()
            connected_label = dev
            status_hint = f"已连接 {dev} @ {args.baud} bps"
        except Exception as exc:
            ser = None
            connected_label = "连接失败"
            status_hint = f"打开 {dev} 失败: {exc}"

    def refresh_ports() -> None:
        nonlocal port_options, selected_idx, status_hint
        cur_dev = port_options[selected_idx][0] if port_options else "DEMO"
        port_options = scan_port_options()
        selected_idx = 0
        for i, (dev, _) in enumerate(port_options):
            if dev == cur_dev:
                selected_idx = i
                break
        status_hint = f"已刷新串口，共发现 {len(port_options) - 1} 个硬件串口"

    def toggle_buzzer() -> None:
        nonlocal beep_enabled, status_hint
        target_on = not beep_enabled
        if demo_src is not None:
            demo_src.beep_enabled = target_on
            beep_enabled = target_on
            status_hint = f"演示模式：蜂鸣器已{'开启' if target_on else '关闭'}"
            return
        if ser is None:
            status_hint = "请先连接开发板串口，再控制蜂鸣器开关"
            return
        try:
            cmd = b"B" if target_on else b"M"
            ser.write(cmd)
            ser.flush()
            beep_enabled = target_on
            status_hint = f"已发送指令：{'打开' if target_on else '关闭'}板载蜂鸣器"
        except Exception as exc:
            status_hint = f"发送蜂鸣器指令失败: {exc}"

    # 启动时如果检测到 CH340 / 非蓝牙串口或指定了 --demo / --port，自动尝试连接
    first_dev = port_options[selected_idx][0]
    if args.demo or args.port or (first_dev != "DEMO" and "蓝牙" not in port_options[selected_idx][1]):
        connect_selected()

    # 顶部工具栏按钮区域
    rect_combo = pygame.Rect(68, 8, 250, 28)
    rect_refresh = pygame.Rect(326, 8, 72, 28)
    rect_connect = pygame.Rect(406, 8, 82, 28)
    rect_clear = pygame.Rect(496, 8, 76, 28)
    rect_beep = pygame.Rect(580, 8, 102, 28)

    running = True
    while running:
        for event in pygame.event.get():
            if event.type == pygame.QUIT:
                running = False
            elif event.type == pygame.KEYDOWN and event.key == pygame.K_ESCAPE:
                if dropdown_open:
                    dropdown_open = False
                else:
                    running = False
            elif event.type == pygame.MOUSEBUTTONDOWN and event.button == 1:
                mx, my = event.pos
                if dropdown_open:
                    handled = False
                    for idx in range(len(port_options)):
                        item_rect = pygame.Rect(rect_combo.x, rect_combo.bottom + idx * 28, rect_combo.w, 28)
                        if item_rect.collidepoint(mx, my):
                            selected_idx = idx
                            dropdown_open = False
                            connect_selected()
                            handled = True
                            break
                    if not handled:
                        dropdown_open = False
                else:
                    if rect_combo.collidepoint(mx, my):
                        refresh_ports()
                        dropdown_open = True
                    elif rect_refresh.collidepoint(mx, my):
                        refresh_ports()
                    elif rect_connect.collidepoint(mx, my):
                        if ser is not None or demo_src is not None:
                            disconnect()
                        else:
                            connect_selected()
                    elif rect_clear.collidepoint(mx, my):
                        clear_buffers()
                    elif rect_beep.collidepoint(mx, my):
                        toggle_buzzer()

        # 读取数据（容错拔线异常）
        raw = b""
        if demo_src is not None:
            raw = demo_src.read_bytes()
        elif ser is not None:
            try:
                waiting = ser.in_waiting
                if waiting > 0:
                    raw = ser.read(waiting)
            except Exception as exc:
                disconnect()
                status_hint = f"串口已断开: {exc}"

        frames = stream_parser.feed(raw)
        for f in frames:
            total_pkts += 1
            fps_counter += 1
            if last_seq is not None:
                delta = (f.seq - last_seq) & 0xFF
                if delta > 1:
                    dropped += delta - 1
            last_seq = f.seq
            latest = f
            beep_enabled = f.beep_enabled
            history.append(f)
            if f.score <= 1:
                trail.clear()
            if not f.paused and not f.game_over:
                trail.append(f.player_y)

        now = time.monotonic()
        if now - fps_t0 >= 0.5:
            rx_fps = fps_counter / (now - fps_t0)
            fps_counter = 0
            fps_t0 = now

        anim_tick += 1
        screen.fill((12, 14, 20))

        # 顶部工具栏
        pygame.draw.rect(screen, (22, 26, 38), pygame.Rect(0, 0, WIN_W, TOOLBAR_H))
        pygame.draw.line(screen, (52, 62, 86), (0, TOOLBAR_H - 1), (WIN_W, TOOLBAR_H - 1), 1)
        screen.blit(font_title.render("串口:", True, (210, 220, 240)), (16, 15))

        cur_label = port_options[selected_idx][1] if port_options else "无串口"
        draw_button(screen, rect_combo, f"{cur_label}  ▼", font_mono, (32, 38, 54), (90, 110, 150))
        draw_button(screen, rect_refresh, "刷新串口", font_mono, (36, 46, 66), (85, 110, 150))
        is_conn = ser is not None or demo_src is not None
        draw_button(
            screen,
            rect_connect,
            "断开连接" if is_conn else "连接串口",
            font_mono,
            (150, 48, 48) if is_conn else (38, 128, 72),
            (220, 95, 95) if is_conn else (80, 200, 120),
        )
        draw_button(screen, rect_clear, "清空曲线", font_mono, (44, 50, 68), (95, 105, 130))
        draw_button(
            screen,
            rect_beep,
            "蜂鸣器: 开" if beep_enabled else "蜂鸣器: 关",
            font_mono,
            (36, 118, 92) if beep_enabled else (68, 68, 78),
            (85, 210, 165) if beep_enabled else (130, 130, 145),
        )

        # 右侧状态提示
        status_color = (90, 245, 140) if is_conn else (255, 190, 90)
        screen.blit(font_mono.render(f"状态: {status_hint}", True, status_color), (694, 15))

        # 游戏镜像画布
        gy0 = TOOLBAR_H + 10
        draw_game_mirror(canvas, latest, trail, heli_sprites, anim_tick, status_hint, font_small, font_big)
        scaled = pygame.transform.scale(canvas, (VIEW_W, VIEW_H))
        screen.blit(scaled, (10, gy0))
        pygame.draw.rect(screen, (70, 80, 110), pygame.Rect(10, gy0, VIEW_W, VIEW_H), 1)

        # 右侧遥测波形面板
        draw_telemetry_panel(
            screen,
            x0=VIEW_W + 20,
            y0=gy0,
            w=PANEL_W - 6,
            h=VIEW_H,
            history=history,
            latest=latest,
            port_label=connected_label,
            rx_fps=rx_fps,
            total_pkts=total_pkts,
            bad_crc=stream_parser.bad_checksums,
            dropped=dropped,
            font_title=font_title,
            font_mono=font_mono,
        )

        # 下拉列表置于最顶层绘制
        if dropdown_open:
            mx, my = pygame.mouse.get_pos()
            for idx, (_, label) in enumerate(port_options):
                item_rect = pygame.Rect(rect_combo.x, rect_combo.bottom + idx * 28, rect_combo.w, 28)
                hover = item_rect.collidepoint(mx, my)
                bg = (58, 78, 115) if hover else (30, 36, 52)
                draw_button(screen, item_rect, label, font_mono, bg, (100, 125, 170))

        pygame.display.flip()
        clock.tick(60)

    disconnect()
    pygame.quit()


if __name__ == "__main__":
    main()
