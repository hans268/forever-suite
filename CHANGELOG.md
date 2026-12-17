# Changelog

All notable changes are listed here. Format: [Keep a Changelog](https://keepachangelog.com/en/1.1.0/).
Versions follow [SemVer](https://semver.org/) and stay at 0.x until the first in-game test with LO passes.

## [Unreleased]
### Added
- Disenchant button and mail: a big spam-safe Disenchant button (secure, one cast per click, aims at the next unbound green armor/weapon; aims at nothing while casting, while loot is open, with full bags or, by default, without the Arcane Salvager buff read from aura 1283701, showing its time left); each disenchant's materials logged to `deResults` with Salvager on/off; Open AH mail takes won auctions' items from the inbox. Sniper: Start session asks for a second click when the session has purchases, no searches after the AH closes before the first round, at most 20 item searches per round (best margin first).
- Disenchant sniper: browses green armor and weapons per band every 60 s, item-searches keys under the live buy cap, keeps a deal book (30 s life, top 3 refreshed every 15 s), sniper panel beside the AH with session line and Buy top deal (core buy button: one purchase per click, session gold/item caps), `/fs de session [gold] [items]`, `/fs de deals`; purchases, sessions and item info logged for Ledger; `liveScans` trimmed to 14 days / 20k rows at load.
- Disenchant live material prices: every material searched through the AH queue on open and every 45 s, unit value = min(depth price at one session's output per material kind (dust 300, essence 80, shard 10), TSM DBMarket), thin markets flagged (x0.9 without TSM) x sell ratio x soldPerDay haircut, stale after 60 s, `liveScans` log rows, `/fs de prices`; bands priced live and labelled with the Salvager assumption; a missing shard price counts as 0 ("partial").
- Disenchant module skeleton: `ForeverSuite_Disenchant` TOC (load with the AH, on the Salvager buff, at a mailbox or on `/fs de`), versioned `ForeverDE_Log` (Ledger contract), disenchant table and value model (Salvager bonus, AH cut, buy cap = value -8% and >= 2s profit), `/fs de bands` priced from TSM as a check against the community sheet.
- Suite layout: core `ForeverSuite` + LoadOnDemand `ForeverSuite_Disenchant`.
- PR template with ToS check, CI (luacheck, TOC check, busted, ruff, pytest), in-game test checklist.
- Core skeleton: `ForeverSuite:Require`, module registry, event bus, saved-data versions and migrations, settings profiles, load-on-demand triggers (`X-FS-LoadOn`), `/fs` and `/fs selftest`.
- TSM wrapper `FS.TSM:Value/Rate/Available`: optional, never errors, tells "TSM absent" from "no value", 5 min hit / 30 s miss cache, TSM price sources in `/fs selftest`.
- Shared AH request queue `FS.AH` (ported from Salvager, MIT): one request in flight, refresh instead of repeat searches, all addons' sends counted toward a 60 s budget, priorities, coalescing, cache with `maxAge`, click gap for Buy, stuck-lock watchdog.
- Buy choke point `FS.AH:CreateBuyButton`: one purchase per click, only from that button's OnClick; per-session gold and item caps (`FS.AH:StartSession`, `SetSessionLimits`) checked before every purchase incl. ones on their way, counted on the game's purchase-success events (never on money changes), released only on a purchase-failure error, kept across /reload; commodity Start/quote/Confirm with ceiling, cap and 2 s checks.
- Item cache `FS.Items:Info/Load/IsCommodity`: instant answers once the client has the item, a callback when it loads (or "unknown"), commodity status learnt from AH answers and saved.
- Cross-character store `FS.Chars:Key/Get/Set/List/Snapshot` keyed by name + faction, with a core snapshot (level, class, XP, money, played time, last seen) refreshed at login, level-up and logout.
- UI kit `FS.UI`: style tokens, `FormatMoney`, movable `Panel` with saved position, `Text`, `Button`, `StatusLine`, `MoneyText`, scroll `List`, and `SecureButton`/`SetSecureAttributes` that wait for combat to end.

### Changed
- CI: `pr-rules` fails when a PR does not target `main`, so a stacked PR can't be merged into its base branch by mistake.
- CI: Dependabot version-bump PRs skip the persona, PR-title and changelog rules; Warden reviews them.
- Loader queues one load per module while in combat, however often the Salvager buff event fires.
- `/fs` subcommands keep their owner: a module cannot replace a core command or another module's command (warns instead).
- TSM wrapper logs only the first error per price source (counts the rest in `/fs selftest`) and drops expired cache entries every 500 writes.
- `/fs` command owners: a module's commands are owned by its addon (filled in during `onEnable`, required elsewhere), and a loader placeholder can only be taken over by the addon it loads.
