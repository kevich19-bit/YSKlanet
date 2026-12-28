# Type in YSKlanet 7

Choose **YSKlanet → Type and mark** in the sidebar to preview Russian or English before applying changes. In the companion, use **Aa**. The two apps store their choices independently.

| Choice | Use | How it resolves |
|---|---|---|
| SF Pro | Compact rows, long task names, native default | System font |
| Manrope | Rounded geometry from Factory, Cyrillic labels | Bundled variable file |
| SF Rounded | Softer headings and short labels | System rounded design |
| Avenir Next | Geometric project headings | macOS family, where available |
| New York | Editorial titles at 15 pt and above | System serif design, system text below 15 pt |
| JetBrains Mono | Technical headings at 15 pt and above | Bundled mono face, system text below 15 pt |

<img src="Previews/type-ru.png" width="345" alt="Кириллица и цифры"> <img src="Previews/type-en.png" width="345" alt="Type in English">

Space Grotesk is reserved for the Latin wordmark. JetBrains Mono aligns times, file sizes and numeric readouts. System symbols, keyboard glyphs, editable text and native dialogs retain their macOS fallbacks. The [font resolver](../Sources/PlanetType.swift) uses local files or installed system fonts. The system can supply fallback glyphs for individual characters.

Both app bundles include the original variable TrueType files and SIL Open Font License texts. Core Text opens bundled descriptors locally. No font installation or network service is involved. A missing font falls back to the system face.

| Family | Original in Google Fonts at d50d12f | License | SHA-256 of TTF |
|---|---|---|---|
| Manrope | [Manrope](https://github.com/google/fonts/tree/d50d12f162efc7bde4ce60f64b03949c56c9f317/ofl/manrope) | [OFL 1.1](../Resources/Fonts/Manrope-OFL.txt) | `3ae11c49db0455a3cc33e37d380f20fdb8c7f8b41dc07625c177e3d87a9d6ae6` |
| Space Grotesk | [Space Grotesk](https://github.com/google/fonts/tree/d50d12f162efc7bde4ce60f64b03949c56c9f317/ofl/spacegrotesk) | [OFL 1.1](../Resources/Fonts/SpaceGrotesk-OFL.txt) | `acad6de1fc93436f5c0f1f4137751ef04f1aea3063e7036535970ffcfbd79f72` |
| JetBrains Mono | [JetBrains Mono](https://github.com/google/fonts/tree/d50d12f162efc7bde4ce60f64b03949c56c9f317/ofl/jetbrainsmono) | [OFL 1.1](../Resources/Fonts/JetBrainsMono-OFL.txt) | `48715a42ec242c21e9f02692891e147d022299a52e48d5e413e1a942193ffeda` |

The MIT license in the repository covers the YSKlanet application code. Each font keeps its own license and copyright.
