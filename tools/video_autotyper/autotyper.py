#!/usr/bin/env python3
"""
NATA POS Video Auto-Typer (Zero-Dependency Windows Edition)
===========================================================
Alat bantu rekam layar untuk seri video pembuatan aplikasi NATA POS.
Mengetik blok kode inti secara otomatis huruf-per-huruf ke VS Code (atau
menulis progresif ke file sandbox) tanpa perlu menghafal satu baris kode pun.

Fitur utama:
- Pure Python 3.10+ standard library (tanpa pip install).
- Mode `keys`: Windows SendInput (KEYEVENTF_UNICODE) akurat untuk semua simbol Dart.
- Mode `file-stream`: Menulis progresif langsung ke file di folder sandbox/.
- Tombol F8 untuk Pause/Resume, tombol ESC untuk berhenti darurat seketika.
- Menu interaktif per Part (`--part 1` s.d. `--part 7`).
"""

from __future__ import annotations

import argparse
import ctypes
from ctypes import wintypes
import glob
import json
import os
from pathlib import Path
import random
import sys
import time
from typing import Any

BASE_DIR = Path(__file__).resolve().parent
SCENES_DIR = BASE_DIR / "scenes"
SANDBOX_DIR = BASE_DIR / "sandbox"

# ---------------------------------------------------------------------------
# Windows SendInput & GetAsyncKeyState bindings (x64 & x86 safe)
# ---------------------------------------------------------------------------
IS_WINDOWS = os.name == "nt"

if IS_WINDOWS:
    user32 = ctypes.WinDLL("user32", use_last_error=True)

    INPUT_MOUSE = 0
    INPUT_KEYBOARD = 1
    INPUT_HARDWARE = 2

    KEYEVENTF_EXTENDEDKEY = 0x0001
    KEYEVENTF_KEYUP = 0x0002
    KEYEVENTF_UNICODE = 0x0004
    KEYEVENTF_SCANCODE = 0x0008

    VK_RETURN = 0x0D
    VK_ESCAPE = 0x1B
    VK_F8 = 0x77

    ULONG_PTR = ctypes.c_size_t

    class MOUSEINPUT(ctypes.Structure):
        _fields_ = (
            ("dx", wintypes.LONG),
            ("dy", wintypes.LONG),
            ("mouseData", wintypes.DWORD),
            ("dwFlags", wintypes.DWORD),
            ("time", wintypes.DWORD),
            ("dwExtraInfo", ULONG_PTR),
        )

    class KEYBDINPUT(ctypes.Structure):
        _fields_ = (
            ("wVk", wintypes.WORD),
            ("wScan", wintypes.WORD),
            ("dwFlags", wintypes.DWORD),
            ("time", wintypes.DWORD),
            ("dwExtraInfo", ULONG_PTR),
        )

    class HARDWAREINPUT(ctypes.Structure):
        _fields_ = (
            ("uMsg", wintypes.DWORD),
            ("wParamL", wintypes.WORD),
            ("wParamH", wintypes.WORD),
        )

    class _INPUT_UNION(ctypes.Union):
        _fields_ = (
            ("mi", MOUSEINPUT),
            ("ki", KEYBDINPUT),
            ("hi", HARDWAREINPUT),
        )

    class INPUT(ctypes.Structure):
        _anonymous_ = ("_input",)
        _fields_ = (
            ("type", wintypes.DWORD),
            ("_input", _INPUT_UNION),
        )

    user32.SendInput.argtypes = (wintypes.UINT, ctypes.POINTER(INPUT), ctypes.c_int)
    user32.SendInput.restype = wintypes.UINT
    user32.GetAsyncKeyState.argtypes = (ctypes.c_int,)
    user32.GetAsyncKeyState.restype = wintypes.SHORT

    def _send_inputs(items: list[INPUT]) -> None:
        arr = (INPUT * len(items))(*items)
        sent = user32.SendInput(len(items), arr, ctypes.sizeof(INPUT))
        if sent != len(items):
            err = ctypes.get_last_error()
            raise OSError(f"SendInput gagal (sent={sent}/{len(items)}, err={err})")

    def _press_vk(vk: int) -> None:
        down = INPUT(type=INPUT_KEYBOARD)
        down.ki = KEYBDINPUT(wVk=vk, wScan=0, dwFlags=0, time=0, dwExtraInfo=0)
        up = INPUT(type=INPUT_KEYBOARD)
        up.ki = KEYBDINPUT(
            wVk=vk, wScan=0, dwFlags=KEYEVENTF_KEYUP, time=0, dwExtraInfo=0
        )
        _send_inputs([down, up])

    def _press_unicode_char(ch: str) -> None:
        code = ord(ch)
        down = INPUT(type=INPUT_KEYBOARD)
        down.ki = KEYBDINPUT(
            wVk=0, wScan=code, dwFlags=KEYEVENTF_UNICODE, time=0, dwExtraInfo=0
        )
        up = INPUT(type=INPUT_KEYBOARD)
        up.ki = KEYBDINPUT(
            wVk=0,
            wScan=code,
            dwFlags=KEYEVENTF_UNICODE | KEYEVENTF_KEYUP,
            time=0,
            dwExtraInfo=0,
        )
        _send_inputs([down, up])

    def is_key_down(vk: int) -> bool:
        return bool(user32.GetAsyncKeyState(vk) & 0x8000)
else:
    VK_RETURN = 0x0D
    VK_ESCAPE = 0x1B
    VK_F8 = 0x77

    def _press_vk(vk: int) -> None:
        raise RuntimeError("Mode 'keys' hanya didukung di Windows.")

    def _press_unicode_char(ch: str) -> None:
        raise RuntimeError("Mode 'keys' hanya didukung di Windows.")

    def is_key_down(vk: int) -> bool:
        return False


# ---------------------------------------------------------------------------
# Scene loader & sandbox helpers
# ---------------------------------------------------------------------------
def load_all_manifests() -> list[dict[str, Any]]:
    manifests: list[dict[str, Any]] = []
    for file_path in sorted(glob.glob(str(SCENES_DIR / "part*_scenes.json"))):
        with open(file_path, "r", encoding="utf-8") as fh:
            data = json.load(fh)
            data["_path"] = file_path
            manifests.append(data)
    manifests.sort(key=lambda m: int(m.get("part", 0)))
    return manifests


def index_scenes(manifests: list[dict[str, Any]]) -> dict[str, dict[str, Any]]:
    result: dict[str, dict[str, Any]] = {}
    for manifest in manifests:
        part_num = manifest["part"]
        part_title = manifest["part_title"]
        default_file = manifest["sandbox_file"]
        for scene in manifest["scenes"]:
            enriched = dict(scene)
            enriched["part"] = part_num
            enriched["part_title"] = part_title
            enriched.setdefault("sandbox_file", default_file)
            result[scene["id"]] = enriched
    return result


def estimate_seconds(code: str, speed: float = 1.0) -> int:
    if speed <= 0:
        speed = 1.0
    chars = len(code)
    newlines = code.count("\n")
    # Rata-rata ~34ms per karakter + ~140ms jeda alami akhir baris
    raw_sec = (chars * 0.034 + newlines * 0.14) / speed
    return max(3, int(round(raw_sec)))


def prepare_sandbox(manifests: list[dict[str, Any]], part_filter: str) -> None:
    SANDBOX_DIR.mkdir(parents=True, exist_ok=True)
    targets = manifests
    if part_filter != "all":
        num = int(part_filter.lower().replace("part", "").strip())
        targets = [m for m in manifests if int(m["part"]) == num]
        if not targets:
            raise SystemExit(f"Part '{part_filter}' tidak ditemukan.")

    for m in targets:
        target_path = SANDBOX_DIR / m["sandbox_file"]
        header = m.get("starter_header", "").rstrip() + "\n\n"
        target_path.write_text(header, encoding="utf-8")
        print(f"[SIAP] {target_path.relative_to(BASE_DIR.parent.parent)}")

        # Jika ada scene dengan sandbox_file berbeda (mis. SQL di Part 7), siapkan juga
        seen = {m["sandbox_file"]}
        for s in m["scenes"]:
            alt = s.get("sandbox_file")
            if alt and alt not in seen:
                seen.add(alt)
                alt_path = SANDBOX_DIR / alt
                if alt.endswith(".sql"):
                    alt_header = (
                        f"-- ============================================================================\n"
                        f"-- PART {m['part']} — {s['title']}\n"
                        f"-- Acuan asli: {s['source_ref']}\n"
                        f"-- ============================================================================\n\n"
                    )
                else:
                    alt_header = header
                alt_path.write_text(alt_header, encoding="utf-8")
                print(f"[SIAP] {alt_path.relative_to(BASE_DIR.parent.parent)}")


def sync_vscode_snippets(manifests: list[dict[str, Any]]) -> Path:
    repo_root = BASE_DIR.parent.parent
    vscode_dir = repo_root / ".vscode"
    vscode_dir.mkdir(parents=True, exist_ok=True)
    out_path = vscode_dir / "nata_video.code-snippets"

    snippets: dict[str, Any] = {}
    for m in manifests:
        for s in m["scenes"]:
            target = s.get("sandbox_file", m["sandbox_file"])
            scope = "sql" if str(target).endswith(".sql") else "dart"
            key = f"NATA Video {s['id'].upper()}: {s['title']}"
            body = [
                line.replace("\\", "\\\\").replace("$", "\\$")
                for line in s["code"].splitlines()
            ]
            snippets[key] = {
                "scope": scope,
                "prefix": s["prefix"],
                "body": body,
                "description": f"Part {m['part']} ({s['source_ref']}) — {s['title']}",
            }

    out_path.write_text(
        json.dumps(snippets, indent=2, ensure_ascii=False) + "\n",
        encoding="utf-8",
    )
    print(f"[SNIPPETS] {len(snippets)} VS Code snippets ditulis ke {out_path.relative_to(repo_root)}")
    return out_path


def reset_sandbox() -> int:
    SANDBOX_DIR.mkdir(parents=True, exist_ok=True)
    removed = 0
    for ext in ("*.dart", "*.sql", "*.tmp"):
        for fp in SANDBOX_DIR.glob(ext):
            fp.unlink()
            removed += 1
    print(f"[RESET] {removed} file sandbox dibersihkan di {SANDBOX_DIR}.")
    return removed


# ---------------------------------------------------------------------------
# Typing engines (keys & file-stream)
# ---------------------------------------------------------------------------
def _char_delay(ch: str, next_ch: str, speed: float, jitter: bool) -> float:
    if ch == "\n":
        base = 0.16 if next_ch == "\n" else 0.11
    elif ch in "{};":
        base = 0.065
    elif ch == " ":
        base = 0.018
    else:
        base = 0.031

    if jitter:
        base *= random.uniform(0.65, 1.38)
    return max(0.001, base / max(speed, 0.1))


class PauseAbortController:
    def __init__(self) -> None:
        self.paused = False
        self._f8_was_down = False

    def check(self) -> bool:
        """Return False jika user menekan ESC (abort)."""
        if not IS_WINDOWS:
            return True

        if is_key_down(VK_ESCAPE):
            print("\n[STOP] Dihentikan oleh tombol ESC.")
            return False

        f8_down = is_key_down(VK_F8)
        if f8_down and not self._f8_was_down:
            self.paused = not self.paused
            state = "JEDA (tekan F8 lagi untuk lanjut)" if self.paused else "LANJUT"
            print(f"\n[F8] {state}")
        self._f8_was_down = f8_down

        while self.paused:
            if is_key_down(VK_ESCAPE):
                print("\n[STOP] Dihentikan oleh tombol ESC saat jeda.")
                return False
            f8_now = is_key_down(VK_F8)
            if f8_now and not self._f8_was_down:
                self.paused = False
                print("\n[F8] LANJUT")
                self._f8_was_down = True
                break
            self._f8_was_down = f8_now
            time.sleep(0.05)

        return True


def run_countdown(seconds: int) -> bool:
    if seconds <= 0:
        return True
    print(
        f"\nKlik jendela editor VS Code sekarang! Mulai dalam {seconds} detik "
        "(ESC = batal, F8 = jeda/lanjut)..."
    )
    for remaining in range(seconds, 0, -1):
        print(f"  -> {remaining}...", flush=True)
        step_end = time.perf_counter() + 1.0
        while time.perf_counter() < step_end:
            if IS_WINDOWS and is_key_down(VK_ESCAPE):
                print("[BATAL] Countdown dibatalkan dengan ESC.")
                return False
            time.sleep(0.05)
    print("  -> MULAI MENGETIK!\n", flush=True)
    return True


def type_via_keys(code: str, speed: float, jitter: bool, countdown: int) -> bool:
    if not IS_WINDOWS:
        raise SystemExit("Mode 'keys' hanya dapat dijalankan di Windows.")
    if not run_countdown(countdown):
        return False

    normalized = code.replace("\r\n", "\n").replace("\t", "  ")
    ctrl = PauseAbortController()
    total = len(normalized)

    for idx, ch in enumerate(normalized):
        if not ctrl.check():
            return False
        next_ch = normalized[idx + 1] if idx + 1 < total else ""
        if ch == "\n":
            _press_vk(VK_RETURN)
        else:
            _press_unicode_char(ch)
        time.sleep(_char_delay(ch, next_ch, speed, jitter))

    print("\n[SELESAI] Pengetikan adegan selesai dengan mulus!")
    return True


def type_via_file_stream(
    scene: dict[str, Any],
    code: str,
    speed: float,
    jitter: bool,
    countdown: int,
    replace_file: bool = False,
) -> bool:
    SANDBOX_DIR.mkdir(parents=True, exist_ok=True)
    target_path = SANDBOX_DIR / scene["sandbox_file"]

    if countdown > 0:
        print(
            f"\nBuka file '{target_path.relative_to(BASE_DIR.parent.parent)}' di VS Code! "
            f"Stream dimulai dalam {countdown} detik (ESC = batal, F8 = jeda)..."
        )
        if not run_countdown(countdown):
            return False

    normalized = code.replace("\r\n", "\n").replace("\t", "  ")
    ctrl = PauseAbortController()

    mode = "w" if replace_file or not target_path.exists() else "a"
    prefix = "" if mode == "w" else "\n\n"
    full_text = prefix + normalized + "\n"
    total = len(full_text)

    with open(target_path, mode, encoding="utf-8", newline="\n") as fh:
        for idx, ch in enumerate(full_text):
            if not ctrl.check():
                return False
            fh.write(ch)
            fh.flush()
            next_ch = full_text[idx + 1] if idx + 1 < total else ""
            time.sleep(_char_delay(ch, next_ch, speed, jitter))

    print(
        f"\n[SELESAI] File-stream selesai ditulis ke "
        f"{target_path.relative_to(BASE_DIR.parent.parent)}!"
    )
    return True


# ---------------------------------------------------------------------------
# CLI output & interactive menu
# ---------------------------------------------------------------------------
def print_scene_list(manifests: list[dict[str, Any]], speed: float) -> None:
    print("\n=== DAFTAR ADEGAN AUTO-TYPER NATA POS (7 PART / 21 ADEGAN) ===")
    for m in manifests:
        print(f"\nPart {m['part']} — {m['part_title']} (sandbox: {m['sandbox_file']})")
        print("-" * 78)
        for s in m["scenes"]:
            lines = len(s["code"].splitlines())
            est = estimate_seconds(s["code"], speed)
            print(
                f"  {s['id']:<7} | {lines:>2} baris | ~{est:>2} dtk | "
                f"{s['title']}  [{s['source_ref']}]"
            )
    print(
        "\nContoh pakai:\n"
        "  python tools/video_autotyper/autotyper.py --part 1\n"
        "  python tools/video_autotyper/autotyper.py --scene p1_s1 --speed 1.2\n"
        "  python tools/video_autotyper/autotyper.py --scene p1_s1 --mode file-stream\n"
    )


def interactive_part_menu(
    manifests: list[dict[str, Any]],
    part_num: int,
    mode: str,
    speed: float,
    jitter: bool,
    countdown: int,
) -> None:
    matched = [m for m in manifests if int(m["part"]) == part_num]
    if not matched:
        raise SystemExit(f"Part {part_num} tidak ditemukan (tersedia 1..7).")
    manifest = matched[0]
    scenes = manifest["scenes"]

    while True:
        print(f"\n============================================================")
        print(f" PART {manifest['part']} — {manifest['part_title']}")
        print(f" File Sandbox: tools/video_autotyper/sandbox/{manifest['sandbox_file']}")
        print(f" Mode: {mode} | Kecepatan: {speed}x | Countdown: {countdown} dtk")
        print(f"============================================================")
        for i, s in enumerate(scenes, start=1):
            est = estimate_seconds(s["code"], speed)
            print(f"  [{i}] {s['id']} — {s['title']} (~{est} dtk)")
        print("  [P] Siapkan / Reset file starter Part ini")
        print("  [M] Ganti mode (keys <-> file-stream)")
        print("  [Q] Keluar")

        choice = input("\nPilih menu: ").strip().lower()
        if choice == "q":
            break
        if choice == "p":
            prepare_sandbox(manifests, f"part{part_num}")
            continue
        if choice == "m":
            mode = "file-stream" if mode == "keys" else "keys"
            print(f"[INFO] Mode diganti menjadi: {mode}")
            continue

        if choice.isdigit() and 1 <= int(choice) <= len(scenes):
            scene = dict(scenes[int(choice) - 1])
            scene.setdefault("sandbox_file", manifest["sandbox_file"])
            print(f"\n>>> Adegan: {scene['id']} — {scene['title']}")
            print(f">>> Sandbox: tools/video_autotyper/sandbox/{scene['sandbox_file']}")
            print(f">>> Acuan Kode Asli: {scene['source_ref']}")
            if mode == "keys":
                type_via_keys(scene["code"], speed, jitter, countdown)
            else:
                type_via_file_stream(scene, scene["code"], speed, jitter, countdown)
        else:
            print("Pilihan tidak dikenal. Masukkan angka 1-3, P, M, atau Q.")


def parse_args() -> argparse.Namespace:
    parser = argparse.ArgumentParser(
        description="NATA POS Video Auto-Typer (Anti-Nyontek VS Code Helper)"
    )
    parser.add_argument("--list", action="store_true", help="Tampilkan semua 21 adegan")
    parser.add_argument("--scene", type=str, help="ID adegan (contoh: p1_s1)")
    parser.add_argument(
        "--part", type=int, choices=range(1, 8), help="Buka menu interaktif untuk Part 1..7"
    )
    parser.add_argument(
        "--prepare",
        type=str,
        help="Siapkan file starter sandbox (contoh: part1 atau all)",
    )
    parser.add_argument(
        "--reset", action="store_true", help="Hapus seluruh file .dart/.sql di sandbox/"
    )
    parser.add_argument(
        "--sync-snippets",
        action="store_true",
        help="Regenerasi .vscode/nata_video.code-snippets dari seluruh manifest adegan",
    )
    parser.add_argument(
        "--mode",
        choices=("keys", "file-stream"),
        default="keys",
        help="Mode ketik: 'keys' (SendInput ke VS Code) atau 'file-stream' (tulis ke file)",
    )
    parser.add_argument(
        "--speed",
        type=float,
        default=1.0,
        help="Pengali kecepatan ketik (default: 1.0; >1 lebih cepat, <1 lebih lambat)",
    )
    parser.add_argument(
        "--countdown",
        type=int,
        default=4,
        help="Detik hitung mundur sebelum mulai mengetik (default: 4)",
    )
    parser.add_argument(
        "--no-jitter",
        action="store_true",
        help="Nonaktifkan variasi jeda acak antar karakter",
    )
    parser.add_argument(
        "--replace",
        action="store_true",
        help="Khusus mode file-stream: timpa file sandbox daripada append",
    )
    parser.add_argument(
        "--dry-run",
        action="store_true",
        help="Tampilkan pratinjau kode & estimasi durasi tanpa mengetik",
    )
    return parser.parse_args()


def main() -> int:
    args = parse_args()
    manifests = load_all_manifests()
    if not manifests:
        print(f"[ERROR] Tidak ada manifest adegan ditemukan di {SCENES_DIR}")
        return 1

    if args.reset:
        reset_sandbox()
        return 0

    if args.sync_snippets:
        sync_vscode_snippets(manifests)
        return 0

    if args.prepare:
        prepare_sandbox(manifests, args.prepare)
        return 0

    if args.list:
        print_scene_list(manifests, args.speed)
        return 0

    if args.part is not None:
        interactive_part_menu(
            manifests=manifests,
            part_num=args.part,
            mode=args.mode,
            speed=args.speed,
            jitter=not args.no_jitter,
            countdown=args.countdown,
        )
        return 0

    if args.scene:
        scenes = index_scenes(manifests)
        scene = scenes.get(args.scene.strip())
        if not scene:
            print(f"[ERROR] ID adegan '{args.scene}' tidak ditemukan. Gunakan --list.")
            return 1

        est = estimate_seconds(scene["code"], args.speed)
        print(f"Adegan  : {scene['id']} — {scene['title']}")
        print(f"Part    : Part {scene['part']} ({scene['part_title']})")
        print(f"Acuan   : {scene['source_ref']}")
        print(f"Sandbox : tools/video_autotyper/sandbox/{scene['sandbox_file']}")
        print(f"Durasi  : ~{est} detik pada speed {args.speed}x")

        if args.dry_run:
            print("\n--- PRATINJAU KODE (DRY RUN) ---")
            print(scene["code"])
            print("--- AKHIR PRATINJAU ---")
            return 0

        if args.mode == "keys":
            ok = type_via_keys(
                scene["code"], args.speed, not args.no_jitter, args.countdown
            )
        else:
            ok = type_via_file_stream(
                scene,
                scene["code"],
                args.speed,
                not args.no_jitter,
                args.countdown,
                replace_file=args.replace,
            )
        return 0 if ok else 2

    print_scene_list(manifests, args.speed)
    return 0


if __name__ == "__main__":
    sys.exit(main())
