<p align="center">
  <img src="Resources/MatrixFoldSmall.png" width="92" alt="">
</p>
<h1 align="center">YSKlanet</h1>
<p align="center"><strong>Projects, background tasks and Mac controls in your menu bar</strong></p>
<p align="center">7.1.1 · macOS 14+ · Apple Silicon and Intel · Free · MIT</p>
<p align="center">
  <a href="README.md">Русский</a>　·　<strong>English</strong>　·　<a href="#installation">Installation</a>　·　<a href="https://github.com/kevich19-bit/YSKlanet/archive/refs/tags/v7.1.1.zip">Download source ZIP</a>
</p>

Say you’re editing an episode and still need to check the audio at 00:17. Leave a note in the project and pin your footage folder. Tomorrow, press <kbd>⌘</kbd> <kbd>R</kbd> in YSKlanet, pick the files you want to open and get back to the cut.

![An episode edit with tasks, a note and pinned project materials](Docs/Previews/v711/project-en.png)

## Installation

**7.1.1 is a source release.** Your Mac builds the app locally. This release has no Developer ID signature or Apple notarization. You don’t need a paid developer account.

1. Open **Terminal** with <kbd>⌘</kbd> <kbd>Space</kbd>. If this is your first build, run `xcode-select --install` and wait for Apple’s developer tools to finish installing. Skip this step if you already have them.
2. Copy the **whole block** into Terminal and press Return. It downloads version 7.1.1 from GitHub to Downloads, runs the checks and opens the output folder. You can skip the ZIP download when using this method.

```sh
cd "$HOME/Downloads" &&
/usr/bin/git -c advice.detachedHead=false clone --depth 1 --branch v7.1.1 https://github.com/kevich19-bit/YSKlanet.git YSKlanet-7.1.1 &&
/usr/bin/python3 -I -B YSKlanet-7.1.1/Tools/local.py en &&
/usr/bin/open YSKlanet-7.1.1/Release
```

3. Once step **10/10** succeeds, drag **YSKlanet** to Applications and open it. For window management, fan readings or SMART, move **YSKlanet Windows** alongside it. Both apps run on macOS. The second one is optional.

You’ll need recent Apple developer tools with Swift 6 and Python 3.9+. Allow several minutes for the build. Already downloaded the ZIP or hit an error? [ZIP instructions, upgrades and troubleshooting](INSTALL.en.md) · [Review the build script](Tools/local.py)

## First steps

| What you want to do | Where to start |
|---|---|
| Keep your Mac awake during an export | In **Home**, pick a duration or an end time. Use **Allow sleep** to release the request. macOS still decides what happens when you close the lid. |
| Check whether a render is progressing | Open **Task Center → Sources** and choose a growing file. The floating panel shows its size. Exact progress requires the task to report it. |
| Check your Mac | Click Network, Storage or Battery in **Home**. For a one-time drive check, open **YSKlanet Windows → Summary → Check SMART**. |
| Tone down the effects | Pick a theme under **Appearance** and adjust pointer and screen edge effects. Click the app name to change the typeface and mark. |

| [Task Center](Docs/Previews/v711/tasks-en.png) | [Appearance](Docs/Previews/v711/appearance-en.png) |
|:---:|:---:|
| [![Sample render progress and other running tasks](Docs/Previews/v711/tasks-en.png)](Docs/Previews/v711/tasks-en.png) | [![Themes, palettes and pointer controls](Docs/Previews/v711/appearance-en.png)](Docs/Previews/v711/appearance-en.png) |

<details>
<summary><strong>Companion summary and changes in 7.1.1</strong></summary>

![The summary stays open with readings paused when you switch apps](Docs/Previews/control-en-summary.png)

Switching away pauses fan and network readings, clears the app list and removes the SSD snapshot. The summary stays open. SMART results expire after five minutes. Available readings vary by Mac model. macOS controls fan speed.

The full-to-design capacity ratio compares two battery readings. Check System Settings for Apple’s own estimate. Home updates less often in the background, and hidden windows pause visual updates.

[Changelog in Russian](CHANGELOG.md) · [Guide in English](Docs/English.md)

</details>

## Shortcuts while YSKlanet is active

| <kbd>⌘ R</kbd> | <kbd>⌘ I</kbd> | <kbd>⌘ G</kbd> | <kbd>⌘ Y</kbd> | <kbd>⌘ K</kbd> |
|:---:|:---:|:---:|:---:|:---:|
| Resume project | Task Center | Floating tasks | Temporary shelf | Command search |

## Data and permissions

Projects stay on your Mac. The main app runs in App Sandbox and handles notes, plans and the focus timer on its own. The optional helper runs outside the sandbox. Grant Accessibility, screen recording, system audio or Bluetooth access only for features you use. If macOS blocks launch, keep security settings enabled and [check the build](INSTALL.en.md).

Screenshots show version 7.1.1 with sample data. The code is available under [MIT](LICENSE). Fonts use [SIL OFL](Docs/Typography.md).

[User guide](Docs/English.md) · [Sample plans](Examples/README.md) · [Background tasks](Docs/Processes.md) · [Security](SECURITY.md) · [Contributing](CONTRIBUTING.md)
