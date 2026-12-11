# Uploading AltCrafter 0.2.1 to CurseForge

## 1. Create the project (first time only)
CurseForge -> Authors -> Create Project -> World of Warcraft -> Addons.

| Field | Value |
|---|---|
| Name | AltCrafter |
| Summary | See what gear your characters can craft for your alts, and which crafted sets fit each level range. |
| Main category | Professions |
| Additional categories | Tooltip, Bags & Inventory (optional) |
| License | All Rights Reserved (or MIT if you want others to reuse the code) |
| Avatar | `curseforge-icon.png` (400x400) |
| Description | paste `curseforge-description.md` (set the editor to Markdown) |

## 2. Upload the file
Project -> Files -> Upload File.

| Field | Value |
|---|---|
| File | `dist/AltCrafter-0.2.1.zip` |
| Display name | AltCrafter 0.2.1 |
| Release type | **Alpha** |
| Game version | WoW Forever 1.60.1 |
| Changelog | paste `CHANGELOG.md` (type: Markdown) |

## 3. Relations
None. AltCrafter has no dependencies.

## 4. Screenshots (recommended)
Project -> Images. Good ones to take in game:
- the **Gear for** tab with an alt selected, showing upgrades
- the **Sets by level** tab with a set expanded
- an item tooltip showing "AltCrafter: made by ..."
- the minimap button tooltip

## 5. After it's approved
- Alpha files aren't shown to people who only take Release files. Friends need to set
  AltCrafter to "Alpha" in the CurseForge app (right-click -> Release Type -> Alpha), or you can
  send them the zip directly.
- Watch the comments for a class being shown the wrong gear. Stat weights per class are in
  `WEIGHTS` in `AltCrafter/Gear.lua`. Bump the version when you change them.

## Automatic packaging

Set up the same way as MurlocTracker and AuctionSuite.

**Locally:** `python tools/package.py` checks everything (Lua compiles with LuaJIT, the TOC has a
version, no BOMs, every file the TOC lists exists), then writes `dist/AltCrafter-<version>.zip`.
`--check-only` skips the zip.

**On GitHub** (`.github/workflows/release.yml`, using the BigWigs packager and `.pkgmeta`):
1. Bump `## Version` in `AltCrafter/AltCrafter.toc` (and `AC.VERSION` in `Core.lua`), add the
   release notes at the top of `CHANGELOG.md`, and commit.
2. Tag and push the tag, for example `git tag v0.2.1` then `git push origin v0.2.1`.
3. The workflow runs the checks, builds the zip and attaches it to a GitHub release, with only the
   newest `CHANGELOG.md` section as the release notes.

To upload to CurseForge automatically as well, add `## X-Curse-Project-ID: <id>` to
`AltCrafter/AltCrafter.toc` (the ID is on the project page once it is approved), and add a
repository secret `CF_API_KEY` with an API token from curseforge.com -> My Profile -> API Tokens.
Without it that upload is skipped.
