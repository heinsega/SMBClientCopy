#!/usr/bin/env python3
# SMBClientCopy - synthesize completion.wav
# Copyright (C) 2026 heinsega
# SPDX-License-Identifier: GPL-3.0-or-later
"""合成拷贝完成提示音 completion.wav（低沉「铛」）。
纯 Python 标准库实现，音色按 Volume Mount 类钟声的频谱与包络特征合成：
  低频双主音（约 129 Hz + 328 Hz）缓慢涌起 → 约 0.34 s 后快速衰减 → 0.7 s 余韵收尾，
  起音阶段叠加上方短促泛音（约 574/609/937/1968 Hz）形成「击」的质感。
用法：python3 tools/makecompletion.py [输出路径]
"""
import math, random, struct, sys, wave

SR = 48000
DUR = 0.95


def master_env(t):
    """整体包络：约 0.24 s 缓慢涌起，保持到 0.35 s，再约 60 ms 快速衰减，之后只剩很小的余韵。"""
    if t < 0.35:
        return (1.0 - math.exp(-t / 0.09)) ** 1.3
    main = 0.93 * math.exp(-(t - 0.35) / 0.060)
    tail = 0.07 * math.exp(-max(0.0, t - 0.50) / 0.10) if t > 0.50 else 0.0
    return max(main, tail)


def synth():
    rnd = random.Random(20261225)
    n = int(SR * DUR)
    # (频率 Hz, 幅度, 衰减时间常数 s, 初相位)
    # 持续低音组：决定「铛」的音高（129 + 328 两个主音，加上少量 398/656/984）
    sustained = [
        (128.9, 0.90, 4.0, 0.0),
        (328.1, 1.00, 1.5, 0.8),
        (398.4, 0.10, 1.0, 1.7),
        (656.2, 0.06, 0.7, 2.4),
        (984.4, 0.20, 1.2, 0.4),
        (164.1, 0.05, 2.0, 1.1),
        (281.2, 0.04, 2.0, 2.8),
    ]
    # 瞬态高音组：起音的金属/木「击」感，衰减很快
    transient = [
        (246.1, 0.30, 0.16, 1.4),
        (574.2, 0.45, 0.10, 0.2),
        (609.4, 0.30, 0.11, 2.1),
        (937.5, 0.32, 0.075, 1.0),
        (1968.8, 0.11, 0.045, 2.6),
        (2683.6, 0.07, 0.032, 0.7),
        (35.2, 0.10, 0.30, 0.0),
    ]
    out = [0.0] * n
    t_attack = 0.05
    for f, amp, tau, ph in sustained:
        w = 2 * math.pi * f
        for i in range(n):
            t = i / SR
            out[i] += amp * master_env(t) * math.exp(-t / tau) * math.sin(w * t + ph)
    for f, amp, tau, ph in transient:
        w = 2 * math.pi * f
        for i in range(n):
            t = i / SR
            env = (1 - math.exp(-t / t_attack)) * math.exp(-t / tau)
            out[i] += amp * env * math.sin(w * t + ph)
    # 起音瞬间短促噪声（约 25 ms），模拟敲击接触声
    noise_len = int(SR * 0.028)
    for i in range(noise_len):
        t = i / SR
        out[i] += 0.22 * math.exp(-t / 0.007) * (rnd.random() * 2 - 1)
    # 末尾淡出
    fade = int(SR * 0.08)
    for i in range(fade):
        out[n - 1 - i] *= i / fade
    peak = max(abs(v) for v in out)
    gain = 0.86 / peak
    return [v * gain for v in out]


def main():
    out_path = sys.argv[1] if len(sys.argv) > 1 else "completion.wav"
    mono = synth()
    # 轻微立体声展宽：右声道延迟 0.35 ms，音色不变
    d = int(SR * 0.00035)
    left = mono
    right = [0.0] * d + mono[:-d]
    pcm = bytearray()
    for l, r in zip(left, right):
        pcm += struct.pack("<hh", int(max(-1, min(1, l)) * 32767), int(max(-1, min(1, r)) * 32767))
    with wave.open(out_path, "wb") as w:
        w.setnchannels(2); w.setsampwidth(2); w.setframerate(SR)
        w.writeframes(bytes(pcm))
    print("wrote", out_path)


if __name__ == "__main__":
    main()
