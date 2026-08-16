#!/usr/bin/env python3
import argparse
import asyncio
import os
import sys

try:
    import edge_tts
except Exception as e:
    print('Missing dependency edge_tts. Run: pip install -r requirements.txt', file=sys.stderr)
    raise


async def synth(text: str, voice: str, out: str, timings: str | None):
    communicate = edge_tts.Communicate(text, voice)
    with open(out, 'wb') as audio_file:
        timing_file = open(timings, 'w', encoding='utf-8') if timings else None
        try:
            async for chunk in communicate.stream():
                if chunk['type'] == 'audio':
                    audio_file.write(chunk['data'])
                elif chunk['type'] == 'WordBoundary' and timing_file:
                    start_ns = int(chunk['offset']) * 100
                    duration_ns = int(chunk['duration']) * 100
                    word = str(chunk.get('text', '')).replace('\t', ' ').replace('\n', ' ')
                    timing_file.write(f'{start_ns}\t{duration_ns}\t{word}\n')
        finally:
            if timing_file:
                timing_file.close()


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument('--voice', required=True)
    parser.add_argument('--text', required=True)
    parser.add_argument('--out', required=True)
    parser.add_argument('--timings')
    args = parser.parse_args()

    out_dir = os.path.dirname(args.out)
    if out_dir and not os.path.exists(out_dir):
        os.makedirs(out_dir, exist_ok=True)
    if args.timings:
        timings_dir = os.path.dirname(args.timings)
        if timings_dir and not os.path.exists(timings_dir):
            os.makedirs(timings_dir, exist_ok=True)

    try:
        asyncio.run(synth(args.text, args.voice, args.out, args.timings))
    except Exception as e:
        print('Error during synthesis:', e, file=sys.stderr)
        sys.exit(2)


if __name__ == '__main__':
    main()
