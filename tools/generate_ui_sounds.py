"""Tạo các âm thanh UI đơn giản cho launcher bằng cách tổng hợp sóng âm.

Âm thanh do script này tự sinh ra nên không vướng bản quyền.
Chỉ dùng thư viện chuẩn của Python.

Chạy từ thư mục gốc repo:
    python tools/generate_ui_sounds.py
Kết quả: các file .wav trong launcher/assets/sounds/
"""

from __future__ import annotations

import argparse
import logging
import math
import struct
import wave
from dataclasses import dataclass
from pathlib import Path

SAMPLE_RATE = 44_100
LOGGER = logging.getLogger("generate_ui_sounds")


@dataclass(frozen=True)
class Tone:
    """Một nốt: tần số bắt đầu/kết thúc (Hz), độ dài (giây), âm lượng 0..1."""

    freq_start: float
    freq_end: float
    duration: float
    volume: float = 0.5


# Mỗi âm thanh là một chuỗi nốt phát nối tiếp nhau.
SOUNDS: dict[str, list[Tone]] = {
    # Di chuyển giữa các tile: tiếng "tích" ngắn, cao
    "ui_move": [Tone(1400, 1200, 0.035, 0.35)],
    # Chọn / xác nhận: hai nốt đi lên
    "ui_select": [Tone(660, 660, 0.05, 0.45), Tone(990, 990, 0.09, 0.45)],
    # Quay lại: hai nốt đi xuống
    "ui_back": [Tone(587, 587, 0.05, 0.4), Tone(392, 392, 0.08, 0.4)],
    # Thông báo (toast): một nốt mềm
    "ui_notify": [Tone(880, 880, 0.12, 0.3)],
    # Khởi động (boot screen): ba nốt đi lên, nốt cuối ngân dài
    "ui_boot": [
        Tone(523, 523, 0.12, 0.35),
        Tone(659, 659, 0.12, 0.35),
        Tone(784, 784, 0.12, 0.35),
        Tone(1047, 1047, 0.7, 0.4),
    ],
}


def render_tone(tone: Tone) -> list[float]:
    """Sinh mẫu âm cho một nốt: sóng sin + chút sóng bậc 2, có fade in/out để không bị 'bụp'."""
    total = int(SAMPLE_RATE * tone.duration)
    attack = max(1, int(SAMPLE_RATE * 0.004))
    samples: list[float] = []
    phase = 0.0
    for i in range(total):
        t = i / total
        freq = tone.freq_start + (tone.freq_end - tone.freq_start) * t
        phase += 2 * math.pi * freq / SAMPLE_RATE
        value = math.sin(phase) + 0.25 * math.sin(2 * phase)
        envelope = min(1.0, i / attack) * (1.0 - t) ** 2  # lên nhanh, tắt dần
        samples.append(value * envelope * tone.volume / 1.25)
    return samples


def write_wav(path: Path, samples: list[float]) -> None:
    """Ghi mẫu âm (float -1..1) ra file WAV 16-bit mono."""
    frames = b"".join(struct.pack("<h", int(max(-1.0, min(1.0, s)) * 32767)) for s in samples)
    with wave.open(str(path), "wb") as wav:
        wav.setnchannels(1)
        wav.setsampwidth(2)
        wav.setframerate(SAMPLE_RATE)
        wav.writeframes(frames)


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument(
        "--out",
        type=Path,
        default=Path(__file__).resolve().parent.parent / "launcher" / "assets" / "sounds",
        help="Thư mục đích (mặc định: launcher/assets/sounds)",
    )
    args = parser.parse_args()
    logging.basicConfig(level=logging.INFO, format="%(levelname)s %(message)s")

    out_dir: Path = args.out
    out_dir.mkdir(parents=True, exist_ok=True)
    for name, tones in SOUNDS.items():
        samples = [s for tone in tones for s in render_tone(tone)]
        path = out_dir / f"{name}.wav"
        write_wav(path, samples)
        LOGGER.info("Đã tạo %s (%.0f ms)", path, len(samples) / SAMPLE_RATE * 1000)


if __name__ == "__main__":
    main()
