# Mockups

Clickable HTML prototypes (plain `index.html`, `styles.css`, `app.js`, made-up data) for every new or reworked screen.
They are references only and are never shipped.

Process: build the mockup, publish it as a Claude Artifact, iterate with the maintainer until it is approved,
record the approval in its `mockup.json`, then build the real screens and list their files under `sources`.
If the real UI changes later, update and republish the mockup or mark it `superseded`.
`./scripts/mockup-status.sh` (to be added with the app) reports which mockups are current or stale.

| Mockup | Status | Link |
|---|---|---|
| [app](app/) | draft 5 (adaptive layout, 2026-12-21) awaiting approval; draft 4.2 approved 2026-12-12 | https://claude.ai/artifact/ViAV1X6QpbqpFTtRmD7ayY |
| [files](files/) | draft 14.2 (one adaptive app, FluidFiles) approved 2026-12-23 | https://claude.ai/artifact/Li2TzZp3vLoCrQdCR8vxNe |
