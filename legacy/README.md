# Vala GNOME TTS demo (edge-tts)

Simple GNOME app written in Vala that uses a Python helper (`tts_worker.py`) with `edge-tts` to synthesize text in chunks (sentence, paragraph, word), plays each chunk and highlights the text while it's being read.

The `Settings` tab lets you save default language, voice, highlight mode, theme, font size, and playback speed.

Prereqs
- Linux with GTK/GStreamer development packages
- Vala compiler, Meson, Ninja
- Python 3 and pip

Install Python deps
```bash
python3 -m pip install -r requirements.txt
```

Build
```bash
meson setup builddir
meson compile -C builddir
```

Or with the helper script:
```bash
python3 manage.py build
```

Run
```bash
./builddir/vala-tts-gnome
```

Or:
```bash
python3 manage.py run
```

Notes
- The app calls `tts_worker.py` to synthesize each chunk into `/tmp` mp3 files using `edge-tts`.
- Voices provided are a small sample. You can extend the voice lists in `src/main.vala`.
- Saved settings are stored in `~/.config/vala-tts-gnome/settings.ini`.
- Realtime speed changes use GStreamer's `pitch` element when available to preserve voice pitch.
