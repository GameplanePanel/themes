# themes — AI assistant guide

This repository holds the official themes of the [GameplanePanel/Gameplane](https://github.com/GameplanePanel/Gameplane) theme marketplace (spec 043 there). It is content only: one folder per theme, no application code. Default branch: `master`. What a theme package is and how to work on one: [`README.md`](README.md).

## How it fits into Gameplane

- **Package rules live in Gameplane:** `specs/043-theme-marketplace/contracts/theme-package.md`, enforced by the `themepkg` module and the `gp-module theme` commands. Nothing here re-implements them.
- **CI** is `.github/workflows/validate.yaml`: it builds `gp-module` from the pinned Gameplane commit and runs `./build.sh validate`; on pull requests it also runs `./build.sh check-bump`, which fails when a changed theme keeps its version. Bump the pin in `.github/actions/gp-module/action.yml` (the single place, shared with the release) when the package rules change.
- **Release** is `.github/workflows/release.yaml`: a `v*` tag pushes every unpublished theme version to `ghcr.io/gameplanepanel/gameplane-themes/<name>:<version>` and signs it with the project cosign key (the module key pair). Sessions cannot push tags: the maintainer tags.
- **The list of official themes ships in the Gameplane chart** (`themes.officialSource.themes`). A new theme needs a Gameplane PR that adds its name there, with a `changelog/unreleased/` entry.

## Rules

Gameplane's [`AGENTS.md`](https://github.com/GameplanePanel/Gameplane/blob/master/AGENTS.md) core rules apply here. The ones that matter most in this repository:

- **Validate, never bypass:** every theme passes `./build.sh validate`. Fix the theme; never loosen the check or skip a theme.
- **A published version is immutable:** any change to a released theme bumps `version` in its `theme.yaml` and adds a `changelog` line.
- **Folder name = `name` in `theme.yaml`.** No file other than `theme.yaml`, `theme.css` and `previews/{light,dark}.{png,webp}` in a theme folder.
- **Previews are real:** regenerate them with `hack/capture-previews.ts` after any token or CSS change; never hand-edit or reuse another theme's preview.
- **No remote content in `theme.css`:** no `@import`, no remote `url()`, no fonts fetched from the network.
- **Git:** signed commits (`git commit -s`), conventional prefixes (`feat:`, `fix:`, `chore:`, `docs:` …), one branch per unit of work, never amend pushed commits; delete the branch after merge.
