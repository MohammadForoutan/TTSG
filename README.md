# TTSG

Flutter rewrite of the original Vala/GTK text-to-speech demo.

The original project is preserved in `legacy/`.

## Screenshot

![TTSG reader showing Persian text highlighting](image.png)

## Features

- Android and Linux desktop Flutter targets
- Reader tab with language, voice, chunk highlight mode, theme, font size, and speed controls
- Settings tab with saved defaults
- Sentence, paragraph, and word chunking
- Highlighting of the currently spoken chunk
- Android speech through native `TextToSpeech`
- Linux desktop speech through `edge-tts`

## Setup

Use the helper script:

```bash
python3 manage.py setup
python3 manage.py run
```

Other useful commands:

```bash
python3 manage.py build-linux
python3 manage.py package-linux
python3 manage.py package-deb
python3 manage.py package-rpm
python3 manage.py package-all
python3 manage.py open
python3 manage.py analyze
python3 manage.py test
python3 manage.py check-tts
python3 manage.py install-python-deps
```

Or run Flutter directly. Resolve packages from the local Flutter SDK/cache:

```bash
flutter pub get --offline
```

Run on Linux desktop:

```bash
flutter run -d linux
```

Build the Linux debug bundle:

```bash
flutter build linux --debug --no-pub
```

Build distributable Linux packages:

```bash
python3 manage.py package-all
```

Outputs are written to `dist/`:

```bash
sudo apt install ./dist/ttsg-flutter_1.0.0_amd64.deb
sudo dnf install ./dist/ttsg-flutter-1.0.0-1.x86_64.rpm
```

Build an Android debug APK after installing/configuring Android SDK:

```bash
flutter build apk --debug --no-pub
```

## Notes

- On Linux, install the Python dependency with `python3 manage.py install-python-deps`.
- Linux playback uses the native Flutter Linux runner with GStreamer.
- Install GStreamer development/runtime packages if Linux build or playback is missing them.
- On Android, the selected voice names are kept for UI compatibility; the native engine chooses the closest installed voice for the selected locale.
- Settings are stored in `~/.config/ttsg/settings.json` on Linux and in the app's internal files directory on Android.

## GitHub

- CI is configured in `.github/workflows/ci.yml`.
- Manual Linux package builds are configured in `.github/workflows/package.yml`.
- Generated build and package outputs are ignored by Git.
- Choose and add a `LICENSE` file before publishing the repository publicly.
