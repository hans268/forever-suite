Persona: <Keel | Rook | Ledger | Sage | Warden | Forge | Tally | LO>

## What changed
<!-- One feature per PR. Link the design doc section if relevant. -->

## ToS check (required)
- [ ] Every auction purchase needs its own hardware key press or click. Nothing buys more than one auction per press (no loops, timers or queues).
- [ ] No purchase can go past the session gold cap or the session item cap (~200).
- [ ] Caps reset only when a new sniping session starts, never on a timer.
- [ ] No automation outside the game client acts on the game (the desktop app only reads/writes files).

ToS impact: none / yes, because ...

## WoW API calls added or changed
<!-- List them. Mark any that may return Secret Values or empty realm data on Forever (Interface 16001). -->

## How it was tested
- [ ] `luacheck` and specs pass locally
- [ ] In-game steps (see docs/in-game-checklist.md section):

## Changelog
<!-- One line for CHANGELOG.md under [Unreleased]. -->
