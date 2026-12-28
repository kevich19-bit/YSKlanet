[Русский](../INSTALL.md) · [English](../INSTALL.en.md) · [GitHub Release](https://github.com/kevich19-bit/YSKlanet/releases/tag/v7.1.1)

# YSKlanet 7.1.1 · Universal DMG

**[Скачать для Mac / Download for Mac](https://github.com/kevich19-bit/YSKlanet/releases/download/v7.1.1/YSKlanet-7.1.1-Universal.dmg)** · 35.6 MB (35594560 bytes) · macOS 14+ · arm64 + x86_64

**SHA-256**

```text
dd8d848a06c59647bd3324caf00f1345277144d7de4e8b80b1654f09e57fd55e  YSKlanet-7.1.1-Universal.dmg
```

## Установка

Откройте DMG, перетащите YSKlanet в Applications, извлеките образ и откройте программу из «Программ». Для работы с окнами и дополнительными датчиками можно перенести в ту же папку YSKlanet Windows. Обе программы работают на Mac. Помощник работает вне App Sandbox.

Подпись локальная. У выпуска нет Developer ID и нотарификации Apple. При первом запуске macOS может заблокировать каждую из программ. [Как поступить при предупреждении](../INSTALL.md)

Контрольная сумма относится к опубликованному файлу. Она помогает заметить повреждение при загрузке. Личность разработчика она не подтверждает. Образ проверен на Apple Silicon. Запуск на компьютере Intel не проверяли.

## Installation

Open the DMG, drag YSKlanet into Applications, eject the disk image and launch the app from Applications. For window controls and extra sensors, copy YSKlanet Windows into the same folder. Both apps run on macOS. The optional helper runs outside App Sandbox.

Both apps are ad hoc signed. This release has no Developer ID signature or Apple notarization. macOS may block either app at first launch. [First launch and troubleshooting](../INSTALL.en.md)

The checksum identifies the published disk image and can help detect a damaged download. It cannot verify the publisher’s identity. Tested on Apple Silicon. The Intel build has not been run on Intel hardware.

## Для разработчиков / For developers

[Код приложения / App source at v7.1.1](https://github.com/kevich19-bit/YSKlanet/tree/v7.1.1) · [Инструменты / Build requirements](../BUILD.en.md)

To build the disk image on macOS, use a clean checkout of this revision of `main` containing the Packaging folder. The original source tag predates the packaging scripts. You need Swift 6, Apple Command Line Tools and Python 3.10 or later with venv and pip. Packaging was tested with Python 3.12. Run from the repository root with an empty Release folder.

```sh
python3 -I -B Tools/local.py en &&
python3 -m venv .build/packaging-env &&
.build/packaging-env/bin/python -m pip install --only-binary=:all: --require-hashes -r Packaging/requirements.txt &&
.build/packaging-env/bin/python -I -B Packaging/make_dmg.py
```

The script verifies the two local apps and creates the artwork using AppKit. It mounts the image read-only, checks the Applications link and Finder layout, and compares file content and executable bits before and after a test copy. It writes the disk image and a local checksum file to Release. The Python tools are only used during packaging. The script does not launch the apps, publish anything or change Gatekeeper settings.

A new disk image can have a different hash because filesystem metadata and timestamps vary. Use [the comparison tool](../Tools/compare.py) to compare app bundles separately.
