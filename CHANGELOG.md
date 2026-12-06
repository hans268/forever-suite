# Changelog

All notable changes are listed here. Format: [Keep a Changelog](https://keepachangelog.com/en/1.1.0/).
Versions follow [SemVer](https://semver.org/) and stay at 0.x until the first in-game test with LO passes.

## [Unreleased]
### Added
- Suite layout: core `ForeverSuite` + LoadOnDemand `ForeverSuite_Disenchant`.
- PR template with ToS check, CI (luacheck, TOC check, busted, ruff, pytest), in-game test checklist.
- Core skeleton: `ForeverSuite:Require`, module registry, event bus, saved-data versions and migrations, settings profiles, load-on-demand triggers (`X-FS-LoadOn`), `/fs` and `/fs selftest`.
- TSM wrapper `FS.TSM:Value/Rate/Available`: optional, never errors, tells "TSM absent" from "no value", 5 min hit / 30 s miss cache, TSM price sources in `/fs selftest`.
- Shared AH request queue `FS.AH` (ported from Salvager, MIT): one request in flight, refresh instead of repeat searches, all addons' sends counted toward a 60 s budget, priorities, coalescing, cache with `maxAge`, click gap for Buy, stuck-lock watchdog.
- Buy choke point `FS.AH:CreateBuyButton`: one purchase per click, only from that button's OnClick; per-session gold and item caps (`FS.AH:StartSession`, `SetSessionLimits`) checked before every purchase incl. ones on their way, counted on the game's purchase-success events (never on money changes), released only on a purchase-failure error, kept across /reload; commodity Start/quote/Confirm with ceiling, cap and 2 s checks.

### Changed
- CI: Dependabot version-bump PRs skip the persona, PR-title and changelog rules; Warden reviews them.
- Loader queues one load per module while in combat, however often the Salvager buff event fires.
- `/fs` subcommands keep their owner: a module cannot replace a core command or another module's command (warns instead).
- TSM wrapper logs only the first error per price source (counts the rest in `/fs selftest`) and drops expired cache entries every 500 writes.
