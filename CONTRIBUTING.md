# Contributing

Thank you for helping with Kallio Notes for iPad.

## Licence of contributions

Inbound is the same as outbound: by contributing you agree that your contribution is licensed under
`GPL-2.0-or-later`, the same licence as the project (see [LICENSE](LICENSE)). You keep your copyright.

If you copy or port code from Xournal++ or anywhere else, say where it came from, check that its
licence is compatible, and add it to [NOTICE.md](NOTICE.md). Files derived from Xournal++ carry an
`SPDX-License-Identifier` header.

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
