# Rebrand: Xournal → Kallio Notes (all apps, 27 Nov 2026)

The owner renamed the product family to **Kallio Notes**.

The GitHub repos are already renamed:
- emmannyyy/xournal-web → **kallio-notes-web**
- xournal-ios → **kallio-notes-ios**
- xournal-android → **kallio-notes-android**

The desktop forks are kallio-notes-linux and kallio-notes-windows. Old GitHub URLs redirect. Local checkout folders keep their old names (`~/Desktop/All Repos/xournal-*`); don't move them, because other agents are using them. The local `origin` remotes are already updated.

## Change (user-facing brand)
- App/display name **"Kallio Notes"** everywhere a user sees the product name:
  - window/page titles;
  - landing page and guide;
  - PWA manifest (`name: "Kallio Notes"`, `short_name: "Kallio"`);
  - About / settings screens, sign-in screen, toasts and dialogs that name the app, empty states;
  - iOS `CFBundleDisplayName`, Android `app_name` label;
  - App Store / Play listing text in the repo, if any;
  - READMEs and docs headings, the GitHub repo description.
- Keep the current icon artwork (white page with a red stroke on `#1f2430`); it's brand-neutral. Only change wordmarks/text next to it.
- Internal docs (README, AGENTS.md, PARITY/PLAN docs): rename the product and the repo links (`emmannyyy/kallio-notes-*`). The sister-apps table should list all five repos: web, iOS, Android, Linux, Windows.

## Do NOT change (compatibility; breaking these loses user data or links)
- **"Xournal++"** wherever it means the desktop app or its file format, e.g. "Import from Xournal++", "Export for Xournal++", "Xournal++ compatible". That's a true statement about compatibility, not our brand.
- The `.xopp` format and its XML.
- Supabase table/bucket/RPC names (`xournal_notebooks`, `xournal_folders`, `xournal-notebooks`, `xournal_access_role`).
- localStorage / UserDefaults / SharedPreferences keys (`xournal-*`): renaming wipes users' settings.
- IndexedDB names, cache names.
- iOS bundle id, Android `applicationId`/package names, signing, `xournal://` URL scheme and deep-link paths.
- Code identifiers, module and class names (no mass refactor).
- The production domain `xournal.studyszn.com` keeps working: Google sign-in redirects and the iOS/Android app links depend on it.

## Domain (web only)
- Add **`kallio.studyszn.com`** to the Vercel project (`vercel domains add kallio.studyszn.com` / `vercel alias`). It should serve the same deployment.
- DNS is on Cloudflare, and we have no API access. The **owner** must add `A  kallio  76.76.21.21`, proxy OFF (DNS only), just like `xournal`.
- Google sign-in on the new domain also needs the owner to add `https://kallio.studyszn.com/**` to the Supabase Auth **Redirect URLs** allow-list. Do not change the Site URL, and don't touch auth settings yourself.
- Until both are done, keep `xournal.studyszn.com` as the primary domain. Don't redirect it. Make sure the app builds sign-in redirect URLs from `window.location.origin`, not a hard-coded host, so both domains work once allow-listed.
- Update `docs/DEPLOY.md` with the two owner steps.

## Process
- Do it as one focused PR per repo, `chore/rebrand-kallio-notes`, with a small diff limited to strings and docs. Other PRs are open in these repos and should rebase easily.
- Tests stay green. Update any test that asserts on the old display name.
- Screenshots of the changed screens at 4 sizes (phone, tablet portrait, tablet landscape, desktop) checked for clipping, e.g. "Kallio Notes" is longer than "Xournal" in title bars, the home-screen label and the landing hero.
- Commit trailer `Co-Authored-By: Claude Opus 5.5 <noreply@anthropic.com>`. The PR body ends with "🤖 Generated with [Claude Code](https://claude.com/claude-code)".
