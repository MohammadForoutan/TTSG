#!/usr/bin/env python3
import argparse
import asyncio
import os
import sys

try:
    import edge_tts
except Exception:
    print("Missing dependency edge_tts. Run: python3 -m pip install -r requirements.txt", file=sys.stderr)
    raise


def speed_to_rate(speed: float) -> str:
    percent = round((speed - 1.0) * 100)
    percent = max(-50, min(100, percent))
    if percent >= 0:
        return f"+{percent}%"
    return f"{percent}%"


async def synth(text: str, voice: str, out: str, speed: float) -> None:
    communicate = edge_tts.Communicate(text, voice, rate=speed_to_rate(speed))
    with open(out, "wb") as audio_file:
        async for chunk in communicate.stream():
            if chunk["type"] == "audio":
                audio_file.write(chunk["data"])


def main() -> int:
    parser = argparse.ArgumentParser()
    parser.add_argument("--voice", required=True)
    parser.add_argument("--text", required=True)
    parser.add_argument("--out", required=True)
    parser.add_argument("--speed", type=float, default=1.0)
    args = parser.parse_args()

    out_dir = os.path.dirname(args.out)
    if out_dir:
        os.makedirs(out_dir, exist_ok=True)

    try:
        asyncio.run(synth(args.text, args.voice, args.out, args.speed))
    except Exception as error:
        print("Error during synthesis:", error, file=sys.stderr)
        return 2
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
