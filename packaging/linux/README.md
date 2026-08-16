# TTSG Flutter Reader for Linux

This package installs TTSG for the current user only. It does not require sudo
and does not replace an existing `tts.desktop` launcher.

## Install

```bash
./install.sh
```

Then open **TTSG Flutter Reader** from your app menu.

## Text-to-speech dependency

Linux speech uses the Python `edge-tts` package. If speech is unavailable,
install it with:

```bash
python3 -m pip install -r ~/.local/share/ttsg-flutter/requirements.txt
```

## Uninstall

```bash
./uninstall.sh
```
