# App Store

The kit is `fastlane/Fastfile` plus `store/` (config in `store/ship.json`, listing text in `store/metadata/`).
It comes from the maintainer's `ship-ios-app-store` tooling and runs through its `fl.sh` wrapper from the repo root:

```sh
fl.sh preflight   # local checks only; runs scripts/store-prebuild.sh (xcodegen) first
fl.sh doctor      # preflight plus read-only App Store Connect checks
```

Nothing is archived, uploaded or submitted by these two. The App Store Connect API key stays in
`~/.appstoreconnect/` and is never copied into this repository.

## Before the first upload (owner)

- Create the app record: iOS, name "Kallio Notes", bundle id `com.studyszn.xournal`, SKU `kallionotes-ipad`.
- Replace `OWNER-TO-PROVIDE-…` in `store/metadata/en-US/` with a live support URL and privacy policy URL
  (and a marketing URL, or delete that file). The policy must cover the data in the table below.
- Confirm the copyright holder in `store/metadata/copyright.txt`.
- Make a demo sign-in account that is approved for cloud sync and can be used from an unknown device (no
  second-step prompt). Put it in `~/.appstoreconnect/config.env` as `ASC_DEMO_USER` and
  `ASC_DEMO_PASSWORD`, and replace the `<owner to …>` lines in `store/review/notes.txt`. Never commit the
  password: this repository is meant to be public.
- Set the review contact (`ASC_REVIEW_FIRST_NAME`, `ASC_REVIEW_LAST_NAME`, `ASC_REVIEW_EMAIL`,
  `ASC_REVIEW_PHONE`) in the same file.
- Build from a checkout that has `Config/Secrets.xcconfig`, or the app ships without sign-in and sync.
- Sign in with Apple and in-app account deletion must be in the build (guidelines 4.8 and 5.1.1(v)).
- Make the source repository public: the listing says the app is open source, and the GPL requires the source.
- GPL and App Store terms: the Free Software Foundation holds that Apple's terms add restrictions
  the GPL does not allow. Since the clean-room rewrite (December 2026, [CLEANROOM.md](../CLEANROOM.md))
  the app contains no Xournal++ code, so its own copyright holders can and do allow App Store
  distribution ([COPYING.iOS](../COPYING.iOS)). Before submitting, the owner should confirm the
  legal holder name (TODO in NOTICE.md) and, ideally, have a lawyer look at COPYING.iOS.
- Add 1 to 10 screenshots for a 13" iPad (see the TODO in `store/screenshots.json`).

## App Privacy answers (web only)

These must match `App/Resources/PrivacyInfo.xcprivacy`. All are **linked to the user**, **not used for
tracking**, purpose **App Functionality** only. Nothing is collected from people who do not sign in.

| Category | Data type | What it is here |
| --- | --- | --- |
| Contact Info | Name | The name the sign-in provider sends with the account |
| Contact Info | Email Address | The account email |
| Identifiers | User ID | The account id that owns synced notebooks |
| User Content | Photos or Videos | Photos and camera scans placed in a synced notebook |
| User Content | Other User Content | Synced notebooks, PDFs, covers, titles and folder names |

The app has no analytics or advertising SDK. Handwriting search indexing runs on the iPad.

## Required-reason APIs

| Category | Reason | Used for |
| --- | --- | --- |
| UserDefaults | CA92.1 | Settings read only by this app |
| File timestamp | C617.1 | Cover and document files inside the app container |
| Disk space | E174.1 | Refusing an import that would not fit |
| System boot time | 35F9.1 | Timing between input events |

Active keyboard APIs are not used. The SwiftPM dependencies add no further categories.
