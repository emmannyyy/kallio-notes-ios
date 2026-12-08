# Task cards

One card is roughly one PR. A card says exactly which files to create or change, the types and function
signatures, the behaviour as numbered rules, the tests, the build and test commands, what "done" means and what
not to touch. The implementer starts with no other context: everything it needs is in the card or in a file the
card names.

Cards `0xx-mac-*` belong to Phase 9 Lead M (the native macOS app, target `KallioMac`, sources in `Mac/`). The
design they share is `kallio-qa/briefs/phase9-mac-design.md` (copied below as "Shared rules" in each card that
needs it).

| Card | Topic | Model | First review |
|---|---|---|---|
| 001 | KallioEditor shared package (#123) | Sonnet 5.5 (started before the card rule) | yes |
| 002 | Mac target and app shell | DeepSeek V4.1 Flash | |
| 003 | Mac canvas: tiles, zoom, scroll, bench | Sonnet 5.5 (hard: rendering) | |
| 006 | Mac Notes panel | DeepSeek V4.1 Flash | |

Cards `1xx-kallio-*` belong to Phase 9 Lead F (the `.kallio` format, modules `KallioKit` and `XoppKallio`). Spec:
`kallio-qa/specs/kallio-format.md`. Rules pasted into every card: [1xx-RULES.md](1xx-RULES.md).

| Card | Topic | Model | First review |
|---|---|---|---|
| 101 | [ZIP container](101-kallio-zip.md) | DeepSeek V4.1 Flash | |
| 102 | [Page codec and manifest](102-kallio-codec.md) | DeepSeek V4.1 Flash | |
