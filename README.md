# forever-suite

One addon suite for WoW Forever (Interface 16001), plus a companion desktop app.

- `addon/ForeverSuite/` shared core: settings, session log, TSM access, UI style. Always loaded.
- `addon/ForeverSuite_Disenchant/` disenchant sniper module (LoadOnDemand, depends on the core).
- `addon/ForeverSuite_Planner/` leveling planner module (later, LoadOnDemand).
- `app/` companion desktop app (Python, Windows).
- `docs/` checklists and notes.

Install: copy each `addon/ForeverSuite*` folder into `World of Warcraft\_forever_\Interface\AddOns\`.
See CONTRIBUTING.md for the workflow. Licence: MIT (see LICENSE); third-party notices in LICENSE-THIRD-PARTY.
