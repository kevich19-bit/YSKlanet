# Contributing to YSKlanet

Keep new features optional. Document each data source and the lifetime of every background service. Include Russian and English UI labels. Keep effects click-through, respect Reduce Motion and stop transient sessions on close. Clearly label persistent changes to files, window positions, audio routing and microphone state.

## Local checks

Run these commands from a real directory on macOS. Keep data fixtures synthetic. Build products and screenshots generated for review belong in `.build`.

```sh
./Tools/test.sh
./Tools/plans-test.sh
./Tools/stress.sh
./Tools/mix-test.sh --sanitize
./Tools/telemetry-test.sh --sanitize
python3 -B -m unittest discover -s Tests -p '*_test.py' -v
./Tools/build.sh --universal
python3 -I -B Tools/verify.py
python3 -I -B Tools/distribute.py --rehearse
```

After building twice from the same revision, run `python3 -B Tools/compare.py "/path/to/second/Release"` to verify both pairs and compare their hashes, sizes and executable bits. Use the same toolchain for both builds.

The following tests require an unlocked macOS desktop. Run them sequentially.

```sh
./Tools/desktop-test.sh --sandbox
./Tools/lifecycle-test.sh
./Tools/window-test.sh
./Tools/desktop-test.sh --previews
YSK_AI_PREVIEW=1 .build/EdgePreviews.app/Contents/MacOS/YSKlanet
YSK_SEVEN_PREVIEW=1 .build/EdgePreviews.app/Contents/MacOS/YSKlanet
```

- The sandbox suite uses a separate application ID, temporary panels and a short idle-sleep assertion. The 20-second try-on check is intentional.
- The optimized lifecycle test exercises session revocation and off-thread delivery through private notification centers. It does not lock the actual computer or send system sleep events.
- The companion suite checks input policies, layout and mixer logic and renders its own views. Manually test real hardware and permission changes on a separate test account with consent.
- The preview target writes a pointer GIF and PNGs of its own views to `.build/Previews`. It uses sample data. Inspect each image before sharing. A second launch renders the Task Center with a temporary local feed. See the [release checklist](Docs/Release.ru.md) for additional preview modes. No screen recording is required.
- To render 72 offscreen frames of the studio's own snow preview at a nominal 24 fps, run `EDGE_WEATHER_FRAMES=1 ./Tools/desktop-test.sh --previews`. Output goes to `.build/WeatherFrames`. Preview code is excluded from release builds.

For v7, cover migration without overwriting v2, ⌘R handoffs, the shared-plan boundary, interrupted approvals, presentation across locks, repeated local writes and each supported language. Check six type choices and every mark at the narrowest size. Do not enable hooks, submit software to Apple, start third-party apps or modify a person's preferences as a side effect of a build. Exercise the publisher with synthetic credentials and fixtures only.

The cooling adapter is optional, uses a fixed read-only field list and is not a hardware control API. The normal telemetry tests use a synthetic controller. Keep the two desktop apps free of shell execution. Homebrew plan tools stay separate and must default to offline review.

Please avoid posting personal logs, screen captures of other apps, signing keys, build products, chat titles or machine-specific paths. Preserve the [font licenses](Docs/Typography.md). See [SECURITY.md](SECURITY.md) before reporting a security issue.
