<p align="left">
  <img src="assets/logo.jpg" alt="Crafting Intelligence logo" width="96" height="96" />
</p>

# Crafting Intelligence

Crafting profit calculator, auction house scanner, and gold journal for **WoW Forever 1.60.1** (Interface `16001`). Supports **English** and **German** automatically based on your game client locale.

---

## Features

- **Crafting Profit & Batch Calculator** (`/ci`):
  - Lists your active character's learned recipes (including smelting and intermediate products).
  - Calculate material needs, vendor vs. AH comparisons, and estimated profit for **1–10,000 crafts** even with profession windows closed.
  - Sub-craft comparison directly below craftable reagents, plus vendor pack awareness (e.g., vials, threads, fluxes).
  - Shift-left-click products or materials to search them directly in the open AH Buy tab.
- **Built-in Auction House Scanner** (**CI Scan** tab at the AH or `/ci ah`):
  - One-click full scan via `C_AuctionHouse.ReplicateItems()` with 30-day price history charts, price change tracking, and a 100-item Watchlist.
  - Works standalone (no Auctionator or external app required). Optionally supports **Auctionator** as a fallback price source and shares scans seamlessly with **Profession Optimizer** (`ProfessionOptimizer`).
- **Gold Journal** (click your name/level/balance in the top left or `/ci view 9`):
  - Tracks combined gold history across **all characters** (with a toggle for *All chars* / *This char*) over **24h**, **7 days**, and **30 days**.
  - Combines confirmed AH mail invoices across all characters (searchable by item or character name) with optional cost basis (`/ci basis N COPPER`) for realized profit.
- **Account-wide gold header**: top-left balance displays the combined gold across all known characters; hover to inspect per-character balances.
- **Regional `Sold/day (AH)` included automatically**:
  - Bundles twice-weekly updated regional **EU & US** `Sold/day` data in `SalesData.lua` (valid for 14 days).
  - If **TradeSkillMaster (TSM)** + TSM Desktop App is installed, live `DBRegionSoldPerDay` values are automatically preferred.

---

## Installation

### Via Addon Manager (Recommended)
Install **Crafting Intelligence** via CurseForge, Wago Addons, or WowUp (select **WoW Forever** as the game flavor). Updates to both addon code and twice-weekly `Sold/day` data arrive automatically.

### Manual Installation from GitHub Releases
1. Close World of Warcraft completely.
2. Download the latest `CraftingIntelligence-*.zip` from [GitHub Releases](https://github.com/hoelk-f/wow-forever-crafting-intelligence/releases).
3. Extract `CraftingIntelligence` into:
   ```text
   World of Warcraft\_forever_\Interface\AddOns\CraftingIntelligence
   ```
   Ensure `CraftingIntelligence.toc` sits directly inside that folder.
4. Start WoW and open **Crafting Intelligence** via the minimap menu or `/ci`.

---

## Quick Start

1. Open **Crafting Intelligence** with `/ci` (or `/craftingintelligence`) or via the minimap addon menu.
2. Click **Scan Professions** (`/ci scan`) and click **Next** for each profession to read your recipes.
3. Open **Settings → Auction house** to confirm your faction AH profile and sale fee (e.g. `5`%).
4. At your faction Auction House, click the **CI Scan** tab at the bottom right and click **Start full scan**.
5. Switch back to **Open CI**, pick a recipe, enter **Crafts** (1–10,000), and inspect material costs and profit.

---

## Kurzübersicht (Deutsch)

- **Öffnen:** Über das Minikarten-Menü oder `/ci` (auch `/craftingintelligence`).
- **Herstellung & Mengenrechnung:** 1 bis 10.000 Vorgänge kalkulieren inkl. Vorprodukten, Händlervergleich und Filter (`/ci filter`).
- **Eigener AH-Scanner:** Reiter **CI Scan** im Auktionshaus mit Vollscan, 30-Tage-Verlauf und Merkliste (100 Artikel).
- **Goldverlauf & Gesamtguthaben:** Oben links steht das Gesamtguthaben aller bekannten Charaktere (Hover zeigt Einzelstände). Ein Klick auf die Zeile öffnet das **Journal** mit Gesamtverlauf & Belegen aller Charaktere (umschaltbar zwischen *Alle Chars* und *Aktiver Char*).
- **Absatz/Tag (AH):** Regionale EU- und US-Daten werden zweimal wöchentlich automatisch mit dem Addon aktualisiert (14 Tage gültig). Ist **TSM** installiert, nutzt Crafting Intelligence automatisch dessen Live-Werte.

---

## Commands

All commands start with `/ci` (or `/craftingintelligence`):

| Command | Action |
|---|---|
| `ah`, `scanner`, `view 16` | Open AH scanner and saved price history |
| `scan`, `settings`, `diag`, `help` | Scan professions, settings, diagnostics, help |
| `view 9` | Open Gold Journal |
| `filter`, `preset`, `reset` | Open filter dialog, high-throughput preset, or reset filters |
| `auctionator on/off` | Enable or disable optional Auctionator fallback |
| `basis N COPPER` | Record cost basis for journal entry `#N` |

---

## Automated Publishing & Data Updates

- **CI (`.github/workflows/ci.yml`)**: checks TOC integrity and Lua 5.1 syntax on every push and pull request.
- **Sales Data Sync (`.github/workflows/update-sales.yml`)**: runs twice weekly (Tuesday & Friday 05:15 UTC) to refresh `SalesData.lua` (EU & US) and publish a new release when data changes.
- **Releases (`.github/workflows/release.yml`)**: builds clean ZIP packages via `BigWigsMods/packager` for GitHub Releases and CurseForge (and Wago Addons once `WAGO_API_TOKEN` and `X-Wago-ID` are configured).

---

## Data Credits & License

- **Code License:** [MIT License](LICENSE)
- **Regional Sales Data:** [Pricing data from TradeSkillMaster](https://tradeskillmaster.com) ([Public Data Terms](https://tradeskillmaster.com/public-data)).
- World of Warcraft game content belongs to Blizzard Entertainment.
