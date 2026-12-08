# Contributing

Thank you for helping with Kallio Notes for iPad.

## Licence of contributions

Inbound is the same as outbound: by contributing you agree that your contribution is licensed under
`GPL-2.0-or-later`, the same licence as the project (see [LICENSE](LICENSE)). You keep your copyright.

You also agree that your contribution may be distributed under the App Store permission in
[COPYING.iOS](COPYING.iOS).

**Do not copy, translate or port code from Xournal++** (or from any other program whose authors
have not agreed to COPYING.iOS), and do not port the old translated modules of the Kallio Notes
web app (`src/render/contour.ts`, `src/render/background.ts`, `src/ink/erase.ts`,
`src/ink/stabilizer.ts`, `src/ink/strokeInput.ts`). Reading and writing the `.xopp` file format
is fine. For the rendering, eraser and pen-input behaviour, the reference is the behaviour specs
in [docs/cleanroom/specs/](docs/cleanroom/specs/) ([CLEANROOM.md](CLEANROOM.md)). Code from
elsewhere must have a compatible licence and be listed in [NOTICE.md](NOTICE.md).

## Developer Certificate of Origin

Every commit must be signed off, which states that you agree to the
[Developer Certificate of Origin 1.1](https://developercertificate.org/): you wrote the change, or
otherwise have the right to submit it under this licence.

```sh
git commit -s
```

This adds a `Signed-off-by:` line with your name and email address to the commit message.

## Building and testing

Set up as in "Build it yourself" in the [README](README.md). Then:

- `scripts/test.sh` — package tests (model, file format, rendering, sync). Add `--filter Name` for a subset.
- `scripts/build-app.sh` — the app compiles for the simulator.
- `scripts/uitest.sh -only-testing:XournalUITests/<Class>` — UI tests for the screens you changed.
- `scripts/check-licences.sh` — if you touched licences or dependencies.

## Pull requests

- Keep them small, one topic each, against `master`.
- Say what you changed and what you ran. Add screenshots for UI changes, light and dark.
- Do not commit secrets, signing settings or anyone's personal documents. Test files must be ones you
  made or are allowed to publish.
- Changes to the `.xopp` format or the cloud tables affect the other Kallio Notes apps; open an issue
  to discuss them first.
- New dependencies need a GPL-compatible licence, an entry in `NOTICE.md` and their licence text in
  `App/Resources/Licences/`.
