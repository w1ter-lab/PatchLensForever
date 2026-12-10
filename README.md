# PatchLens Forever

[Читать на русском](README-RU.md)

A WoW Forever addon that shows which Blizzard hotfixes affect your character's spells and talents.

PatchLens opens once per character after a supported update. Click a change to see the details and its official source. Use **All Changes** to browse the full list included with the addon. You can turn off automatic opening in **Settings**.

## Install

1. Download the addon ZIP from this repository's **Releases** tab (not the “Source code” ZIP).
2. Extract it into `World of Warcraft\_forever_\Interface\AddOns`. The `PatchLensForever` folder should contain `PatchLensForever.toc`.
3. Enable **PatchLens Forever** on the character selection screen. In game, type `/patchlens` or click the spyglass by the minimap.

## Hotfix data

The addon ships with a selection of [official Blizzard hotfixes](https://us.forums.blizzard.com/en/wow/t/wow-forever-hotfixes-december-9-2026/2403040), not the full changelog. New entries come with addon updates; PatchLens does not download them in game.

To report a bug or suggest a missing hotfix, open an issue and include your game build and addon version. Hotfix data is in `Data/Hotfixes.lua`.
