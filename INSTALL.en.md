[← YSKlanet](README.en.md) · [Русский](INSTALL.md)

# Install on your Mac without Terminal

Requires macOS 14 or newer. The disk image includes Apple Silicon and Intel builds. Runtime tests were performed on Apple Silicon.

Upgrading? Save your work, back up your projects and old apps, then quit both via Command-Q before replacing them.

**[Download YSKlanet 7.1.1 for Mac · DMG](https://github.com/kevich19-bit/YSKlanet/releases/download/v7.1.1/YSKlanet-7.1.1-Universal.dmg)**　·　[Release notes](https://github.com/kevich19-bit/YSKlanet/releases/tag/v7.1.1)

1. Double-click the downloaded **DMG**.
2. Drag **YSKlanet** onto **Applications**. For window management, fan readings and SMART, drag **YSKlanet Windows** there too. It’s an optional companion for Mac.
3. Eject the disk image and open **YSKlanet** from Applications. Look for its icon in the menu bar near the clock.

> **First launch.** The apps are locally signed without Developer ID or Apple notarization. If macOS cannot verify the developer, check the source. Only if you trust this copy, go to **System Settings → Privacy & Security** and select **Open Anyway** for YSKlanet if available. The helper may need separate confirmation. Stop if macOS reports damage or malware. Keep Gatekeeper enabled. [Apple Support](https://support.apple.com/guide/mac-help/mh40616/mac)

## Troubleshooting

- **No confirmation button.** It’s normally available for about an hour after you try to open the app. A managed Mac may have additional restrictions. Stop if your administrator doesn’t allow the installation. [Apple’s instructions](https://support.apple.com/guide/mac-help/mh40616/mac)
- **No Dock icon.** Look for YSKlanet in the menu bar. Click its icon to open the panel. You can change languages in the sidebar.
- **The helper is unavailable.** Keep both apps from the same DMG in Applications, side by side, with their original names. Window management may require Accessibility permission. Reading SSD health works without it.
- **You downloaded a folder of code.** In [Releases](https://github.com/kevich19-bit/YSKlanet/releases/tag/v7.1.1), select **YSKlanet-7.1.1-Universal.dmg**. Source code archives are for building from scratch.

Grant window control, screen or audio permissions only for features you use. The main app runs in App Sandbox. The optional helper runs outside the sandbox.

[User guide](Docs/English.md) · [Build from source](BUILD.en.md) · [Disk image checksum](Packaging/README.md) · [Support](https://github.com/kevich19-bit/YSKlanet/issues/new)
