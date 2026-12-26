# PatchLens Forever

**For Me** counts cards by type. A combined sequence counts once under Changes. Tab badges count individual unread notes for this character before filtering. The list button marks all listed notes, including those below the scroll area, while preserving filtered-out notes and collapsed history groups. Class filters include general notes.

[Читать на русском](README-RU.md)

A WoW Forever addon that shows which Blizzard hotfixes affect your character's spells and talents.

On first use, PatchLens shows the latest available update. After that, **Since Last Login** brings unviewed releases together in one window for each character. Click a change to see the official sources and any intermediate values. Use **All Changes** to browse the full list. You can turn off automatic opening in **Settings**.

## Install

1. Download the addon ZIP from this repository's **Releases** tab (not the “Source code” ZIP).
2. Extract it into `World of Warcraft\_forever_\Interface\AddOns`. The `PatchLensForever` folder should contain `PatchLensForever.toc`.
3. Enable **PatchLens Forever** on the character selection screen. In game, type `/patchlens` or click the spyglass by the minimap.

## Preliminary changes

The **For Me** tab separates client observations from Blizzard notes. A new build can show a preview on the first login with comparable data. The build number is shown on each preliminary card. A question mark by the minimap indicates an unseen preview when there is no unread official count. PatchLens does not download notes. When you install an update with a matching official entry, it replaces the corresponding observation. Other fields remain provisional. A server fix without a visible client change cannot be detected from snapshots.

## Automatic comparison

Open **For Me** with `/patchlens`. On login, PatchLens compares the first complete reading against the last saved state, even on the same client build. Same-build comparisons require the same level, talents, language, spell IDs and ranks. Expand the neutral observation cards to inspect fields. Gear, auras and wording changes can affect these values. Observations alone never trigger the login window.

## Hotfix data

The addon ships with a selection of [official Blizzard hotfixes](https://us.forums.blizzard.com/en/wow/t/wow-forever-hotfixes-december-18-2026/2403040), not the full changelog. New entries come with addon updates; PatchLens does not download them in game.

To report a bug or suggest a missing hotfix, open an issue and include your game build and addon version. Hotfix data is in `Data/Hotfixes.lua`.

## Priority and history

For Me lists selected talents first, then spells on visible standard action bars, followed by other learned abilities. Priority reflects your selections and bar layout. Open a card to read it. The minimap counter counts individual unread hotfixes, including each step of a combined card. Opening the combined card clears all its steps.

History keeps the matches from the first presentation of each release. Older notes marked **Current build** are matched against your character now. Click the unread count to filter the list. You can mark all changes read there.

Outside combat, a green, red or gold corner marker identifies unread buffs, nerfs or other changes on standard action buttons. Hover for details. Mixed changes use gold. Macros and items are skipped. Disable the markers in Settings.

## Spellbook and talents

Learned spells affected by the current update have a gold mark. Hover over a spell to see the date and any confirmed values. In **All Changes**, click a release heading to mark that release's spells for this session. Expand a hotfix card to open its spell or talent in the game UI when the exact entry is available. The card keeps the details if the game cannot show the entry.

## Favorites

Click the star on a spell or talent in **All Changes** to follow it, including abilities you have yet to learn. Favorites are saved per character. Click the star again in **All Changes** or **Favorites** to remove it. If a change already appears in **For Me**, Favorites shows a short entry for managing the star.

## Check My Build

Open **Check My Build** from **For Me** or expand a relevant hotfix card. The report lists official changes that apply to your current spells and talents, rank differences from your plan, and any action the addon can verify. The plan covers the current class talent tree. Choose Leveling, Dungeons, Raids, or PvP as its goal.

Each character has four plan slots, one per goal. Select a goal and save your current talents, or paste a plan in **View or paste a PLF1 plan** and choose **Import plan**. The imported goal determines which slot gets replaced. You can copy a saved plan from the same text box.

```text
PLF1
class=HUNTER
goal=leveling
client=1.60.1/71346
release=client:1.60.1/71346
date=2026-12-10
source=My guild's leveling notes
ranks=101:2,202:1
order=101,101,202
```

`class`, `goal`, and `ranks` are required. The goal codes are `leveling`, `dungeons`, `raids`, and `pvp`. Use trait **entry IDs**, not spell IDs. The numbers above only illustrate the syntax. Save and copy your character's talents to get actual IDs. Use one field per line and commas between the entries. An empty `ranks=` describes a plan with zero selected ranks. The optional `client` uses version/build, `release` is the release ID from `Data/Hotfixes.lua`, `date` uses YYYY-MM-DD, and `source` names or links to the plan's author or reference. `source=character` identifies a saved in-game baseline.

When provided, `order` lists each point in sequence from zero, including repeated IDs when a talent has multiple ranks. The addon checks class, IDs, rank limits, costs and the prerequisites it can establish from the Forever client. A plan for a different build or release is flagged, and a plan without a matching build is unverified. A next-point suggestion requires a sourced order matching the current release and the ranks already spent. The client must confirm that the next rank can be purchased. A plan that calls for removing ranks shows a separate refund or reset message. PatchLens does not apply the plan.

## Add a hotfix

1. Copy a row in `PL.hotfixes` in `Data/Hotfixes.lua`. Give the row a unique `id`, select an existing `release`, and enter its date, class, type and official Blizzard HTTPS link. Use spell or talent IDs for matching. Add `before` and `after` where the source confirms them.
2. Add the `summaryKey` to each file in `Locales` with a translation. Add `titleKey` only if you supply a localized title. For a genuinely new update, add it above older entries in `PL.releases`. Keep release IDs and order when editing text or translations so the journal keeps its view history.
3. From the addon folder, run `lua tools/validate-hotfixes.lua`. Fix any duplicate IDs, missing releases, missing translations or invalid source links it reports.

To let the recap combine confirmed values, set `metric` with a canonical `target` such as `spell:25780`, a localized `parameter` key such as `metricThreatBonus`, and a stable `unit` such as `percent`. Reuse them only for the exact same measurement and scope. Use consistent formatting for absolute values in `before` and `after`. Relative notes such as `+25%` and changes without a complete chain stay as separate cards.
