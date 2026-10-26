#!/usr/bin/env python3
"""Checks a RELEASE Flutter binary for demo/seed fixture strings.

Usage (after a release build):
  flutter build ios --release --no-codesign
  python3 tool/check_release_fixtures.py build/ios/iphoneos/Runner.app/Frameworks/App.framework/App

Dart stores string literals in the AOT snapshot as UTF-16LE (and sometimes UTF-8), so both encodings are searched.
A positive control (a string that MUST be present in every release) proves that the search itself works.
Exit code 1 when a forbidden fixture string is found, or when the control is missing.
"""
import sys

# Demo and seed values from lib/features/v1/data/v1_demo_fixtures.dart and the seed data files.
FORBIDDEN = [
    'Семья Boom Bala',
    '+7 700 000 00 00',
    'Филиал пока не выбран',
    'Алина',
    'MAGIC PARTY',
    'WOW PARTY',
    'STAR PARTY',
    'Boom Bala Al-Farabi',
    'Выходные в Boom Bala',
    'Повод вернуться всей семьей в выходные',
]
# Must be present in every release build: the V1 home text for a new client (a real, always-shipped string). Proves that the
# scan can find a string at all.
CONTROL = 'Выберите филиал и посмотрите праздники, билеты и меню.'


def present(data: bytes, text: str) -> bool:
    return text.encode('utf-16-le') in data or text.encode('utf-8') in data


def main() -> int:
    if len(sys.argv) != 2:
        print(__doc__)
        return 2
    data = open(sys.argv[1], 'rb').read()
    if not present(data, CONTROL):
        print(f'FAIL: positive control not found; the scan cannot be trusted: {CONTROL!r}')
        return 1
    leaked = [s for s in FORBIDDEN if present(data, s)]
    for s in leaked:
        print(f'LEAK: fixture string present in release binary: {s!r}')
    if leaked:
        return 1
    print(f'OK: no fixture strings in release binary ({len(FORBIDDEN)} checked, control present)')
    return 0


if __name__ == '__main__':
    sys.exit(main())
