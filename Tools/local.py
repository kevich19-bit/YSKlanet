#!/usr/bin/env python3
"""Build a fresh, trusted source archive locally. No installation or app launch."""
import argparse
import os
from pathlib import Path
import re
import stat
import subprocess
import sys

ROOT = Path(__file__).absolute().parents[1]
PARTS = ("Sources", "Windows", "Tests", "Examples", "Tools", "Resources")
OUTPUTS = (".build", "Release")
PYTHON = (sys.executable, "-I", "-B", "Tools/verify.py")
STAGES = (
    ("Проверяю исходники и права", "Checking source and entitlements", (*PYTHON, "--source")),
    ("Проверяю проекты и управление", "Testing projects and controls", ("./Tools/test.sh",)),
    ("Проверяю таймер сна", "Testing keep-awake sessions", ("./Tools/stay-awake-test.sh",)),
    ("Проверяю датчики на примерах", "Testing sensor fixtures", ("./Tools/vitals-test.sh",)),
    ("Проверяю подсчёт размеров", "Testing folder totals", ("./Tools/storage-test.sh",)),
    ("Проверяю счётчики интерфейсов", "Testing interface counters", ("./Tools/link-test.sh",)),
    ("Проверяю сводку сети", "Testing app connection summaries", ("./Tools/traffic-test.sh",)),
    ("Проверяю 12 планов", "Validating 12 sample plans", ("./Tools/plans-test.sh",)),
    ("Собираю обе программы. Обычно несколько минут",
     "Building both apps. This can take several minutes", ("./Tools/build.sh", "--universal")),
    ("Сверяю состав, подписи и архитектуры", "Verifying files, signatures and architectures", PYTHON),
)


class Stop(Exception):
    """Both strings are safe to display. Never ask for passwords or permissions."""


def need(ok, ru, en):
    if not ok:
        raise Stop(ru, en)


def clean_environment():
    env = {"PATH": "/usr/bin:/bin:/usr/sbin:/sbin", "HOME": str(Path.home()), "LC_ALL": "en_US.UTF-8"}
    temp = os.environ.get("TMPDIR", "")
    if os.path.isabs(temp):
        try:
            path = Path(temp).resolve(strict=True)
            info = path.stat()
        except (OSError, RuntimeError):
            pass
        else:
            if stat.S_ISDIR(info.st_mode) and info.st_uid == os.geteuid() and not info.st_mode & 0o077:
                env["TMPDIR"] = str(path) + "/"
    return env


def query(*command):
    result = subprocess.run(command, env=clean_environment(), stdin=subprocess.DEVNULL,
                            capture_output=True, timeout=45, check=True)
    return result.stdout.decode("utf-8", "replace").strip()


def requires_tools():
    need(sys.platform == "darwin" and sys.version_info >= (3, 9),
         "Нужны macOS 14+ и Python 3.9+.", "Use macOS 14+ and Python 3.9+.")
    need(os.geteuid() != 0, "Запустите из своей учётной записи без sudo.",
         "Run as your regular user without sudo.")
    try:
        version = query("/usr/bin/sw_vers", "-productVersion")
        need(int(version.split(".")[0]) >= 14, "Нужна macOS 14+.", "Use macOS 14+.")
        query("/usr/bin/xcode-select", "--print-path")
        compiler = query("/usr/bin/xcrun", "swiftc", "--version")
        sdk = query("/usr/bin/xcrun", "--sdk", "macosx", "--show-sdk-version")
        match = re.search(r"Swift version (\d+)(?:\.(\d+))?", compiler, re.I)
        need(match and int(match.group(1)) >= 6,
             "Обновите Command Line Tools до версии со Swift 6.", "Update Command Line Tools to a version with Swift 6.")
    except (OSError, ValueError, subprocess.SubprocessError) as error:
        raise Stop("Проверьте установку Command Line Tools и выбор среды разработки.",
                   "Check your installation of Command Line Tools and the selected developer directory.") from error
    print("macOS " + version + "  /  " + match.group(0) + "  /  SDK " + sdk, flush=True)


def check_folder(root):
    # This safeguards the output locations. Trust the archive independently before executing code.
    need(root.resolve() == root and root.is_dir(), "Откройте реальную папку без ссылок.",
         "Use a real folder without symlinks.")
    need(all(not os.path.lexists(root / name) for name in OUTPUTS),
         "Уже есть .build или Release. Сохраните их и распакуйте архив в новую папку.",
         "A .build or Release folder already exists. Keep your work and extract a fresh copy.")
    for name in PARTS:
        part = root / name
        need(not part.is_symlink() and part.is_dir(), "Проверьте целостность архива.", "Check the original archive.")
        for path in part.rglob("*"):
            info = path.lstat()
            need(stat.S_ISDIR(info.st_mode) or (stat.S_ISREG(info.st_mode) and info.st_nlink == 1),
                 "В исходниках обнаружена ссылка или особый файл.", "Unexpected link or special file in source.")
    for name in ("test.sh", "build.sh", "plans-test.sh", "windows.sh", "stay-awake-test.sh", "vitals-test.sh",
                 "storage-test.sh", "link-test.sh", "traffic-test.sh"):
        item = root / "Tools" / name
        need(item.is_file() and os.access(item, os.X_OK), "Распакуйте исходный ZIP через Finder на Mac.",
             "Use Finder to extract the original ZIP on your Mac.")


def perform(root, language, check_only):
    requires_tools()
    check_folder(root)
    steps = STAGES[:1] if check_only else STAGES
    for number, stage in enumerate(steps, 1):
        print(f"\n[{number}/{len(steps)}] {stage[language]}", flush=True)
        if number == 2:
            for name in OUTPUTS:
                (root / name).mkdir(mode=0o700, exist_ok=False)
        # Keep compiler and test errors visible. Condense only successful verifier output.
        command = stage[2]
        verify = command[:len(PYTHON)] == PYTHON
        result = subprocess.run(command, cwd=root, env=clean_environment(), stdin=subprocess.DEVNULL,
                                stdout=subprocess.PIPE if verify else None)
        need(result.returncode == 0,
             "Сбой. Не запускайте файлы из этой папки. Проверьте сообщение выше и повторите на свежей копии.",
             "Build stopped. Do not launch files from this folder. Check the message above and use a fresh copy.")
        if verify:
            for line in result.stdout.decode("utf-8", "replace").splitlines():
                if line.startswith("PASS "):
                    print(line, flush=True)
    if check_only:
        print(("Проверка пройдена. Для сборки повторите команду без --check.",
               "Checks passed. Run again without --check to build.")[language])
    else:
        print(("\nГотово. Для запуска откройте Release/YSKlanet.app. Помощник необязателен.\n"
               "Сборка для своего Mac. Установка и нотарификация не выполнялись.",
               "\nDone. Open Release/YSKlanet.app to start. The helper is optional.\n"
               "For local use only. No installation or notarization was performed.")[language])


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("language", choices=("ru", "en"), nargs="?", default="ru")
    parser.add_argument("--check", action="store_true", help="Check prerequisites and source only.")
    args = parser.parse_args()
    choice = int(args.language == "en")
    try:
        perform(ROOT, choice, args.check)
    except Stop as problem:
        sys.exit(problem.args[choice])
    except OSError as problem:
        sys.exit(("Не удалось прочитать или создать файлы. Проверьте папку и место на диске.",
                  "Unable to read or create files. Check the directory and free space.")[choice]
                 + f" ({problem.errno})")
    except KeyboardInterrupt:
        sys.exit(("Отменено. Не запускайте неполную сборку.", "Cancelled. Do not use partial output.")[choice])
