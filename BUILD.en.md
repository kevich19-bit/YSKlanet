[← YSKlanet](README.en.md) · [Русский](BUILD.md) · [Install the prebuilt app](INSTALL.en.md)

# Build from source

These two methods are for developers. For a standard installation use the [disk image](INSTALL.en.md).

### 1. Prepare your Mac

You’ll need macOS 14 or newer, Apple Command Line Tools with Swift 6, and Python 3.9+. The app was tested on Apple Silicon. The build includes Intel support, but it hasn’t been tested on a physical Intel Mac.

Press <kbd>⌘</kbd> <kbd>Space</kbd>, type “Terminal” and press Return. Run the following command and wait for Apple’s installer to finish.

```sh
xcode-select --install
```

If the tools are already installed, you can continue. Check for updates in **System Settings → General → Software Update**. [Apple’s instructions](https://developer.apple.com/documentation/xcode/installing-the-command-line-tools)

### Using Git

Once the developer tools are installed, run the entire block in Terminal. If the Release folder opens, skip to step 4.

```sh
cd "$HOME/Downloads" &&
/usr/bin/git -c advice.detachedHead=false clone --depth 1 --branch v7.1.1 https://github.com/kevich19-bit/YSKlanet.git YSKlanet-7.1.1 &&
/usr/bin/python3 -I -B YSKlanet-7.1.1/Tools/local.py en &&
/usr/bin/open YSKlanet-7.1.1/Release
```

### Using a ZIP

### 2. Download the project

[**Download YSKlanet 7.1.1 from GitHub**](https://github.com/kevich19-bit/YSKlanet/archive/refs/tags/v7.1.1.zip)

Open Downloads. If you see a ZIP, double-click it in Finder. The **YSKlanet-7.1.1** folder should contain `README.md` and a `Tools` folder. Your Mac will run build scripts from this folder. Use a source you trust.

### 3. Build the apps

In Terminal type `cd` followed by **one space**. Drag the extracted **YSKlanet-7.1.1** folder into Terminal and press Return. Paste the following command and press Return again.

```sh
/usr/bin/python3 -I -B Tools/local.py en && /usr/bin/open Release
```

The script checks the source and runs tests. Step **9/10** can take several minutes without new output. Wait for **Done** and the `Release` folder. The script leaves installed apps in place. It runs without `sudo` and keeps macOS security settings intact.

### 4. Move to Applications

1. Drag **YSKlanet.app** into Applications. This is all you need for projects, notes, timers and Home.
2. For window management and the detailed system summary, drag **YSKlanet Windows.app** from the same build into the same folder. This is an optional macOS app.
3. Open **YSKlanet**. Click its menu bar icon to see the compact controls. In Home, choose **Start your first project**. Change the interface language in the sidebar.

Upgrading? Save your work, quit both apps with <kbd>⌘ Q</kbd> and back up your apps and project data before replacing either app. [User guide](Docs/English.md)

### Troubleshooting

| What you see | What to do |
|---|---|
| Folder `already exists` | Keep the old folder. Unzip the download into a fresh folder and use that one for step 3. |
| `can't open file` or `No such file` | Repeat `cd` followed by a space. Drag the folder containing `README.md` and `Tools` into Terminal. |
| Missing Swift 6 or `xcrun` | Update Apple’s tools. To check a fresh source folder without building, run `/usr/bin/python3 -I -B Tools/local.py en --check` there. |
| macOS blocks launch | Stop and review the source and build output. Leave Gatekeeper enabled. A local signature doesn’t identify the publisher. [Apple Support](https://support.apple.com/en-us/102445) |
| The helper is unavailable | Keep both apps from the same build together. Controlling other apps’ windows requires Accessibility permission. Reading SSD health works without it. |

For help, [open an issue](https://github.com/kevich19-bit/YSKlanet/issues/new) with your macOS version, processor type, step number and first error line. Remove names, private paths and tokens. Please report security concerns [privately](SECURITY.md).
