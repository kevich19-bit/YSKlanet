# YSKlanet 7.1.1 for macOS

**YSKlanet Windows → Summary → Check SMART** makes a single, read-only request to the internal boot SSD. Switching apps keeps the summary open but stops readings and clears the app list and SSD result. Press the corresponding button to start again. A drive result expires after five minutes. Unsupported readings are shown as dashes. The battery charge-capacity ratio can differ from Apple's Maximum Capacity in System Settings. Pointer effects slow down when idle. Get the [prebuilt disk image](../INSTALL.en.md) or [build from source](../BUILD.en.md). The apps are locally signed without Developer ID or notarization.

Home opens with a greeting, system volume, idle sleep controls, network throughput, disk usage, battery and thermal readings. The menu bar opens a compact version. Click a row for details. Use **Summary** in YSKlanet Windows to start optional measurements for fans and connected app sockets. Per-app bandwidth is unavailable. The idle timer stays in Focus until started.

Select **Duration → Until stopped or app quits** for an unlimited session. On battery power, the warning and **Allow sleep** button remain available without ending your session. Closing the lid and manual sleep remain under system control.

The images below illustrate version 7.0.1. See the changelog for the latest changes.

YSKlanet keeps the current project's next task, notes, files, apps and focus timer in the menu bar and an optional overlay beside the camera. The [MIT license](../LICENSE) covers the application. The [bundled fonts](Typography.md) use the SIL Open Font License. No paid services are required.

## Start here

For the standard Finder installation, [download and install the DMG](../INSTALL.en.md) and continue with the language and project settings below.

### Optional source build

Build locally on macOS 14+ with Swift 6, Apple Command Line Tools and Python 3 for verification. The local release was built on Apple Silicon using Swift 6.3.3 and SDK 26.5. The per-app mixer requires 14.2 or newer. Single-window MOV recording requires 15 or newer.

Get the source ZIP from a trusted source and check its SHA-256 against a value published separately. Extract into a fresh folder using Finder. In Terminal type `cd` and a space, drag in the folder containing README.md and press Return. With Python 3.9+ installed, run the following command.

```sh
/usr/bin/python3 -I -B Tools/local.py en
```

The [local build tool](../Tools/local.py) checks requirements, runs source checks and tests, builds the pair and verifies their integrity. Append `--check` for a preflight without compilation. It refuses to overwrite an existing `.build` or `Release` directory. It does not install or open the apps. Signature integrity does not identify a publisher.

Missing developer tools? See [Apple’s installation steps](https://developer.apple.com/documentation/xcode/installing-the-command-line-tools). If the script cannot find a file, check that README.md and Tools are in the current folder. If macOS blocks an app, stop and check its origin. Keep system protections enabled. Launching the app on macOS 14 and compiling it with an older SDK are separate compatibility questions.

After successful verification, open `Release/YSKlanet.app`. Keep the two apps from the same release next to each other. The optional helper is called **YSKlanet Windows**. Both are Mac apps, locally signed ad hoc. Neither has a Developer ID signature or notarization. Keep Gatekeeper enabled. A Universal 2 build includes both architectures. Testing on a physical Intel Mac is still pending.

Choose **English** from the sidebar, then **Start your first project**. Enter a project name. Optionally select a plan, set your first step and pin a folder. You can skip the introduction or replay it from **⌘K → Getting started**. A new introduction will leave existing projects intact. Click the **RU** menu at the top of the sidebar to switch languages at any time.

<img src="Previews/welcome-en.png" width="350" alt="Get started"> <img src="Previews/resume-en.png" width="365" alt="Resume a video project">

Click the mark in the menu bar for compact controls. Right-click for the classic menu. The images use fictitious data.

![English view](Previews/home-1100-en.png)

| Shortcut while active | Action |
|---|---|
| ⌘N | Start a blank project or use a workflow template |
| ⌘R | Resume the current project |
| ⌘T | Open eight starter plans and your own template library |
| ⇧⌘D | Hide the main app for screen sharing |
| ⌘B | Find a Mac utility or pin up to eight favorites for the current project |
| ⌘U | Open the last Tools tab |
| ⌘Y | Open the temporary shelf for up to 12 items |
| ⌘I | Open Task Center |
| ⌘G | Show or hide the floating task panel |
| ⌘K | Search active projects, tasks, materials, background themes and commands |
| ⌘J | Show a floating note |
| ⌘L | Open the eight-slot orbit menu near the pointer |
| ⌘[ and ⌘] | Switch projects without launching items |
| ⌘Q | Quit the app, including the menu bar item |

## Plan a project

Add files or directories from Finder or the picker. Use the shelf for supported installed apps, HTTPS links and plain-text snippets. Snippets expand `{project}`, `{task}`, `{date}` and `{time}` on copy. Pin up to six launch items and inspect the list before opening. Set task dates, export an ICS file or duplicate a plan with shifted dates.

**Before you stop**, press **⌘R**. Leave a short instruction like “Check the audio at 00:17” below your next task. The next morning, pick the project, press **⌘R**, check your note and uncheck items you don't need right now. Confirm the selected materials before opening them. This won't unpin anything. Use the menu beside a missing document to reconnect it.

Try one of the [six extra plans in English or Russian](../Examples/README.md). Each includes six steps and eight favorite commands. Use **⌘T → Import…** and choose the original file.

**To share a workflow**, press **⌘T → From project**. Remove confidential names and links, press Return to add each step, adjust dates, then save. You can store 24 custom templates. Use the share icon to export a JSON file and the import button to review a plan before saving it. Create a project from a template to give it independent tasks and new dates.

![Template library](Previews/library-en.png)

A project template carries its title, tasks, deadlines, palette and favorite tools. It omits access bookmarks and notes. The separate recovery export includes notes and archived projects. Review plaintext exports before sharing them. Neither export backs up original files.

## Work with editors

In **Shelf → Add → Editors**, pin an installed copy of Final Cut Pro, DaVinci Resolve, Premiere Pro or Figma. For a file, choose **… → Send to editor**. Verify the destination before confirming. YSKlanet checks the app signature and supported file types. If the editor does not advertise a suitable handler, use Finder and import manually. Versions, locations and signatures vary. These are launch and handoff controls. Editing and cloud sync are handled by your editor.

To pause effects only while editing, open **Appearance → Scenes → App profiles**, choose an app, select a palette and the pause option, save and enable automatic switching. Bring the editor to the front. The profile only applies while the selected app is in front. You can try it with Notes. The wallpaper option depends on your background switch. If you turn off automatic switching, saved rules remain available.

<img src="Previews/editors-en.png" width="300" alt="Editor availability"> <img src="Previews/profiles-en.png" width="405" alt="App profiles">

## Follow background work

For file growth, start with **⌘I → Sources → Choose file…**. For exact counts, explicitly connect a local source and turn on only the sources you want. The [local activity walkthrough](Processes.md) covers a 12/80 frame demo, Codex and Claude Code hooks, renders, local generation, builds and disconnection. A review state requires a human check. It cannot certify output quality. Opening this panel alone does not configure command-line tools.

<img src="Previews/sources-en.png" width="435" alt="Local sources with synthetic progress">

Open **Task Center → Add** to choose a file, browser download, running application, deadline or timer. ⌘G keeps a compact list above other windows. Pin a row or right-click it for a reminder in 5, 15, 30 or 60 minutes. You can have up to eight reminders in this unlocked session. Closing the main window keeps YSKlanet running. Quitting stops monitoring. Following an application detects the exit of a selected instance for up to six hours. An exit alone does not establish success. Screen contents are not needed for this feature.

<img src="Previews/ai-en-small.png" width="695" alt="Task Center in a narrow window using example data">

**Task Center → Add → Link status folder** opens a local folder created by the [project skill](../Skills/ysklanet-status/SKILL.md). Progress and token counts come from explicit updates. They do not measure an account balance. The demo is separate. A standalone optional utility, `python3 -I Tools/codex_status.py --once`, can export local Codex chat metadata. It depends on a specific SQLite schema and can include private titles and project labels. Both optional Finder .command launchers require typing YES to export. Press Return without typing to cancel. A direct Python invocation starts immediately. Keep the output out of cloud folders. Keep the folder private. No login item is installed.

## Before a call

Close sheets and finish any window recording or preview. With YSKlanet active, press **⇧⌘D** before sharing. Check for the shield and verify that the main app, note, floating panels and island have disappeared. Check the companion, notifications and other windows separately. When possible, share only the window you need. Stop sharing first, then click the shield or press **⇧⌘D** in YSKlanet again, then choose **Show**. This mode stays on across launches until you confirm. Only available in-session state can be restored. Locking the Mac clears sensitive temporary state. Running work and timers can continue.

## Customize the Mac

Click **YSKlanet** in the sidebar to preview six type choices and five mark options. Try SF Pro for a long list, Manrope for Factory, SF Rounded, Avenir Next, New York or JetBrains Mono. The last two change larger labels only. Choose a ribbon, layers, knot, the original sphere or an empty header. Use Apply to save, Cancel to keep your old choices. Switch the companion separately via **Aa**. User content stays in the language you wrote it in.

![Type and mark](Previews/type-en.png)

Choose the dark blue and orange Planet palette, Graphite or Factory. Manrope, Space Grotesk and JetBrains Mono load only inside the apps. Try a scene, adjust the snow direction or preview one of ten pointer animations. The island has eight pages. In **Island → Trackpad** assign actions including project switching. External scroll effects are opt-in. The app cannot determine whether a gesture actually turned a page in another app. **Hide all** stops visual overlays. Privacy mode conceals selected project details on the island and in the quick panel. Check floating notes, shelves and open windows before sharing your screen.

Try **Appearance → Edges** for copper, aurora, snow, lights, meteors or progress. Set the display sides, pointer glint, sweep on page changes, direction and safe insets independently. Use a known progress source such as a countdown or an active export. You can bind a named look to a project. A moving mark responds to the pointer while its window is active. You can disable motion independently. Reduced motion uses a still image.

![Mac utility catalog](Previews/mac-en-catalog.png)

- **Media** can edit still frames, mask regions, extract text and QR codes, export copies and record a selected window without audio. Only the temporary preview honors the chosen region. The recording includes the entire selected window.
- **Exports** watches up to eight files for six hours or a chosen folder for new temporary downloads for 15 minutes. An unchanged size for 15 seconds does not prove a render succeeded.
- **Sound** changes supported devices and mute controls. Changes may persist. The optional ⌃⌥M shortcut only requests mute for the current system input. Check programs that use their own input devices. **Player** queues local files with captions, A–B repeat and an optional spectrum.
- **Files** provides explicit paste, optional in-memory history of the app’s own copies, file creation and confirmed same-volume moves. Check every proposed name. A batch can partially succeed. Use copies for testing.
- **My Mac** supports local inspection of selected apps, comparison with installed versions and inspection of Homebrew reports. It does not retrieve a remote update catalog or run package manager commands. Inspect duplicates and back up originals before moving a file to Trash.

- **Keyboard** offers a local repeat filter with an optional selection of up to eight physical keys. The timed cleaning panel is not a system lock. Follow [Apple's cleaning instructions](https://support.apple.com/en-us/103258) before cleaning hardware.
- **Events** can recognize a user-selected image of a notification with Vision. Review sensitive text before copying. The local clipboard can be read by other apps.
- **Software** can swap eligible notarized versions of a closed third-party app in your own Applications folder. Keep the backup copy and a separate data backup. A swap cannot roll back the other app’s data. A standalone optional terminal tool can apply selected formula upgrades after review. Homebrew can download and execute third-party code. Neither GUI app runs that tool.

## Optional companion

![Window controls](Previews/control-en-arrange.png)

Use the helper for 30 layouts, temporary window sets, Dock controls, mouse wheel filters or per-process sound. It operates **outside App Sandbox**. Accessibility, screen content, system audio and Bluetooth are separate capabilities. Grant only what you use. Start with one filter at a time. Stop active sessions before closing. Some settings, window positions and external file changes can persist. Force-quitting an unresponsive app can lose unsaved work.

**Cooling** can display a single fan speed reading or a graph for up to ten minutes. It uses an undocumented read-only AppleSMC interface. You may see missing readings. Zero is distinct from an unavailable sensor. Do not lower system protections to obtain readings. The **Battery** button opens [Apple's power mode settings](https://support.apple.com/en-us/101613). There is no manual fan override. Early thermal pause in the main app can stop effects at fair thermal pressure while work continues.

<img src="Previews/control-en-cooling.png" width="688" alt="Cooling with synthetic readings">

## Migration and privacy

Quit older versions before launching this one. The primary bundle ID remains `studio.ysk.edge`. Keep private backups of both older apps, preferences and the project store. On first migration version 7 creates `Projects-v3.json` from v2 or, if absent, v1. The old file is preserved. To go back to 6, quit both apps, save a private copy of v3 and your settings, then restore both v6 bundles. Changes made in v3 stay there. Version 6 reads v2. The stores are not merged and some preferences are shared. Do not run both releases at the same time.

The main app is sandboxed with no network entitlement. It can read and write items granted through the system picker. Project files are plaintext and can include notes and access bookmarks. Keep secrets elsewhere. [Security policy](../SECURITY.md) · [Test instructions](../CONTRIBUTING.md) · [Release guide in Russian](Release.ru.md)
