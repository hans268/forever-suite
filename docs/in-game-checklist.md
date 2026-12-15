# In-game test checklist (WoW Forever, Interface 16001)

Label each client fact we rely on: [Seen] in game, [Code] from Blizzard's UI source (Gethe/wow-ui-source, branch forever), [Outside] from guides, [Unknown].

Run with LO before each release. Test on cheap items first. Keep `/console scriptErrors 1` on.

## 0. Load
- [ ] Core loads with no Lua errors; version shows in `/fsuite`.
- [ ] The disenchant module stays unloaded until opened (AddOns list shows it as load on demand), then loads with no errors.
- [ ] With the disenchant module disabled, the core still works.
- [ ] `/fs selftest` lists core version, API 1, character key, modules, and with TSM installed the Forever price source names (DBMarket, DBRegionSaleRate, ...). Paste the report into the result notes.
- [ ] No `ADDON_ACTION_BLOCKED` / `ADDON_ACTION_FORBIDDEN` in chat or the error log for the whole session.
- [ ] [Unknown] Played time: after login or `/reload`, no "Total time played" lines appear in chat, `/fs selftest` shows the character with a snapshot, and typing `/played` 15 s later still prints normally.

## 1. ToS: one press, one buy
- [ ] One key press buys at most one auction. Holding the key or pressing during a pending buy does nothing extra.
- [ ] Commodity buy: one press starts and confirms at most one purchase; a quote above the ceiling or the remaining cap is cancelled with a reason; no quote within 2 s cancels.
- [ ] Nothing is bought when no key is pressed (wait 60 s with the AH open).

## 2. Session caps
- [ ] Starting a session shows gold cap and item cap on screen.
- [ ] Set gold cap low (e.g. 1g): buying stops exactly at the cap, with a clear message.
- [ ] Set item cap low (e.g. 3): the 4th press buys nothing.
- [ ] Caps do not reset on a timer, /reload or relog mid-session; they reset only when a new session is started.

## 3. Prices
- [ ] Data age is shown; stale data (> 3 h) shows a warning.
- [ ] A deal shown matches a manual check of the AH price for 3 random items.

## 3b. AH watchdog
- [ ] After a long session (100+ searches), AH searches still answer. If the throttle never frees up (IsThrottledMessageSystemReady stays false), note it: only a full client restart fixes it, so the addon must stop and say so rather than retry.

## 4. Ledger
- [ ] Each buy is logged with item, price and time; totals match gold spent.
- [ ] After /reload the SavedVariables file holds the session (the app reads it with the game closed).

## 5. Disenchant model
- [ ] `/fs de` loads the module (AddOns list shows it loaded) and prints its help.
- [ ] With TSM: `/fs de bands` and `/fs de bands weapon` list every band with a value and a buy cap, labelled TSM / not live. Compare 3 armor bands with the community Arcane Salvager sheet using the same material prices: within ~5%.
- [ ] After /reload, `WTF/Account/<account>/SavedVariables/ForeverSuite_Disenchant.lua` exists with `ForeverDE_Log` and `schemaVersion = 1`.
- [ ] Open the AH: within ~30 s `/fs de prices` lists every material with its lowest price and an age under 60 s; ages stay under ~60 s while the AH is open. `/fs selftest` shows the queue under 80 sends per minute.
- [ ] `/fs de bands` now says "live AH prices, with Arcane Salvager". Spot-check one material's lowest price against the AH's own list.
- [ ] Close the AH: no more searches (selftest's 60 s count falls to 0 within a minute).
- [ ] Facts to confirm from the log, all [Outside] until seen: the Classic disenchant table by item level; green weapons ilvl 21-30 give Greater Magic Essence; blues ilvl <= 20 give one shard; Arcane Salvager adds +1 dust/essence about 50% of the time; materials are commodities (one price list per item).

## 6. Disenchant sniper
- [ ] Opening the AH shows the sniper panel to the right of it: session line, top deal, live price line ("with Arcane Salvager").
- [ ] About 20 s after opening, greens under their cap show as the top deal; compare one deal's item level and price with the AH's own list.
- [ ] Without a session, Buy top deal buys nothing and says "start a sniping session first".
- [ ] `/fs de session 1 3` (1g, 3 items) or Start session: each press of the button (or a key bound to a macro `/click ForeverDE_BuyTop`) buys at most one green; the 4th item or going over 1g is refused with the reason.
- [ ] Each bought green appears in `ForeverDE_Log.purchases` after /reload, with the session id, item level and price; `sessions` holds the session with its caps.
- [ ] During a session with purchases, one click on Start session does NOT reset the caps (it asks for a second click within 3 s); the second click starts a new session.
- [ ] Close the AH within 20 s of opening it: no searches go out afterwards (selftest's 60 s count falls to 0).
- [ ] Browse by required level (item level - 8) finds greens of the right bands [Outside]; note any band it misses.

## 7. Disenchant button and mail
- [ ] At a mailbox, Open AH mail (under the mail window) takes the items of won auctions only, one every 0.4 s; player letters and sale invoices stay; it stops and says so when bags are full.
- [ ] Without the Arcane Salvager buff the Disenchant button is grey and says "No Arcane Salvager buff"; clicking it casts nothing.
- [ ] With the buff it shows "Disenchant (N left)" and the buff's time left matches the buff tooltip [Outside: aura 1283701 readable].
- [ ] Spam-click fast: exactly one item is disenchanted per cast, never a second cast while casting or while the loot window is open; with Auto Loot on it moves to the next green by itself.
- [ ] It never targets soulbound gear, blues (unless turned on), or items on the ignore list.
- [ ] Open AH mail with an item that cannot be taken (e.g. a unique item you already carry): it stops within about 2 s with "could not be taken" or the game's error, and does not retry it.
- [ ] Cast Disenchant from the spellbook on some item: no `deResults` row is logged for it, and the button's next click still disenchants its own target.
- [ ] After /reload, `ForeverDE_Log.deResults` has one row per material looted, with the source item and Salvager on/off.
- [ ] No ADDON_ACTION_BLOCKED in `/fs selftest` after a full disenchanting session, including entering combat once.

## Result
Version: ____  Date: ____  Passed: yes / no  Notes:
