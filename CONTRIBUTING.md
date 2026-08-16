# Contributing

## Development

```bash
python3 manage.py setup
python3 manage.py analyze
python3 manage.py test
python3 manage.py build-linux
```

Install Linux TTS dependencies:

```bash
python3 manage.py install-python-deps
```

## Packaging

Generated packages are written to `dist/` and should not be committed.

```bash
python3 manage.py package-all
```

## Legacy Code

The original Vala/Python implementation is preserved in `legacy/` for reference.
Generated legacy build outputs and virtual environments are ignored.
