# Gameplane official themes

The official themes of the [Gameplane](https://github.com/GameplanePanel/Gameplane) theme marketplace. Every Gameplane install lists the ones named in its chart (see [Release](#release)) in the **Theme catalog** (Settings → Theme), from the built-in `official` source (`ghcr.io/gameplanepanel/gameplane-themes`).

A theme is one folder:

```
<name>/
  theme.yaml          name, version, author, license, and the 14 color tokens per mode
  theme.css           optional extra CSS (sanitized: no @import, no remote url())
  previews/light.png  one preview per mode that has tokens (PNG or WebP,
  previews/dark.png   at most 1600x1000 px and 512 KiB)
```

The package rules live in Gameplane: [`contracts/theme-package.md`](https://github.com/GameplanePanel/Gameplane/blob/master/specs/043-theme-marketplace/contracts/theme-package.md). The same validator runs here in CI, in the panel when it indexes a source, and again at install.

## Themes

| Theme | What it does |
|---|---|
| [Arcade Neon](arcade-neon/) | Electric violet with a cyan focus ring, in both modes. |
| [Arctic Blue](arctic-blue/) | Cool slate surfaces and glacial blue. |
| [Blueprint Board](blueprint-board/) | Drafting grid, ruled panels, and dashed focus rings. |
| [Brutalist](brutalist/) | Square corners, 2px borders, hard offset shadows. |
| [Catppuccin](catppuccin/) | Catppuccin Latte in light mode and Mocha in dark mode. |
| [Compact Density](compact-density/) | Scales the whole interface down through the root font size. No color changes. |
| [Cyberpunk Neon](cyberpunk-neon/) | Neon magenta and cyan on near-black, with a restrained glow in dark mode. |
| [Dashboard Bento](dashboard-bento/) | Asymmetric 12-column layout for metrics and fleet panels. |
| [Deep Ocean](deep-ocean/) | Midnight blue surfaces and sea-glass teal. |
| [Dracula](dracula/) | Dracula in dark mode and a lightened paper variant in light mode. |
| [Elegant Serif](elegant-serif/) | Serif body text, no color changes. |
| [Ember Forge](ember-forge/) | Charcoal, kiln orange, and squared corners. |
| [Everforest](everforest/) | Warm forest greens and soft paper tones in both modes. |
| [Flat Workbench](flat-workbench/) | Removes card boxes and organizes content with dividers. |
| [Flight Deck](flight-deck/) | Original instrument-panel redesign: teal signal light, amber focus, angular panels, and dense readouts. |
| [Forest Camp](forest-camp/) | Pine, fern, and natural warmth. |
| [Glass Observatory](glass-observatory/) | Translucent panels, blur, and atmospheric light. |
| [Gruvbox](gruvbox/) | Gruvbox warm retro colors in both modes. |
| [High Contrast Focus](high-contrast-focus/) | Stronger borders and muted text, a global focus ring, and underlined content links. |
| [Kanagawa](kanagawa/) | Kanagawa Wave in dark mode and Lotus in light mode, inspired by Hokusai. |
| [Kinetic Hover](kinetic-hover/) | Responsive hover and press feedback with reduced-motion support. |
| [Large Type](large-type/) | Scales the whole interface up through the root font size. No color changes. |
| [Lavender Dream](lavender-dream/) | Lilac surfaces, violet controls, and generous corners. |
| [Monokai](monokai/) | Monokai in dark mode and a warm paper light variant with the same neon accents. |
| [No Motion](no-motion/) | Turns off nearly all transitions and animations across the app. |
| [Nord](nord/) | Nord: Snow Storm in light mode and Polar Night in dark mode. |
| [Ocean Deep](ocean-deep/) | Dark-first abyssal navy with a cyan accent. |
| [Paper Map](paper-map/) | Parchment surfaces, ink, and compact corners. |
| [Pastel Sakura](pastel-sakura/) | Light-first soft cherry-blossom pastel. |
| [Phosphor Terminal](phosphor-terminal/) | Green-phosphor CRT: green palette, monospace type, square corners, scanlines and glow. |
| [Rose Pine](rose-pine/) | Rosé Pine Dawn in light mode and Rosé Pine Main in dark mode. |
| [Rounded Playful](rounded-playful/) | Maximum roundness: pill buttons and 20px cards. No color changes. |
| [Sepia Paper](sepia-paper/) | Warm e-reader paper tones. |
| [Sidebar Right](sidebar-right/) | Moves the desktop sidebar to the right edge. No color changes. |
| [Soft 3D Controls](soft-3d-controls/) | Raised cards, inset fields, and tactile button presses. |
| [Solarized](solarized/) | The Solarized palette in both modes. |
| [Synthwave](synthwave/) | Neon magenta, electric cyan, and deep violet for a retro-futuristic dashboard. |
| [Terminal Green](terminal-green/) | Phosphor green, monospace, and compact corners. |
| [Tokyo Night](tokyo-night/) | Tokyo Night in dark mode and Tokyo Night Day in light mode, with soft blue accents. |
| [Top Nav Blue](top-nav-blue/) | Moves the desktop sidebar into a horizontal bar above the header, with a blue accent. |

Every theme ships light and dark tokens. The themes that only change layout, shape, type or motion keep the Modern Pink colors.

## Work on a theme

You need `gp-module`, built from a Gameplane checkout:

```sh
cd <Gameplane>/gp-module && go build -o ~/bin/gp-module ./cmd/gp-module
```

Then, from this repository:

```sh
gp-module theme init my-theme --light --dark   # scaffold a new theme
gp-module theme preview my-theme               # local sample page, nothing is published
./build.sh validate --name my-theme            # every package rule
./build.sh validate                            # every theme
```

Previews are screenshots of the real dashboard with the theme applied. `hack/capture-previews.ts` starts the dashboard in mock mode (no cluster needed) and writes `previews/light.png` and `previews/dark.png`:

```sh
(cd <Gameplane>/web && npm ci)
node hack/capture-previews.ts --web <Gameplane>/web my-theme
```

Changing a published theme means bumping `version` in its `theme.yaml`: a published version is never overwritten. Add a line to `changelog` in `theme.yaml` to say what changed. CI refuses a pull request that changes a theme without bumping it (`./build.sh check-bump --base origin/master` runs the same check).

## Release

A `v*` tag runs `.github/workflows/release.yaml`. It pushes every theme version that is not published yet to `ghcr.io/gameplanepanel/gameplane-themes/<name>:<version>` and signs it with the project cosign key, the same key pair as the official modules (public half: [`signing/cosign.pub`](https://github.com/GameplanePanel/Gameplane/blob/master/signing/cosign.pub)).

The panel indexes the theme names listed in the Gameplane chart (`themes.officialSource.themes` in `charts/gameplane/values.yaml`). A new theme shows up in installs once its name is added there.

To push to your own registry:

```sh
./build.sh push --registry localhost:5001/themes --plain-http
```

## License

The themes are licensed under AGPL-3.0-only, like Gameplane. Catppuccin, Dracula, Everforest, Gruvbox, Kanagawa, Monokai, Nord, Rosé Pine, Solarized and Tokyo Night follow the color palettes of those projects.
