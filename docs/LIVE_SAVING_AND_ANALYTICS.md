# Live saving and analytics: Studio checklist

Saving is **on** (`Config/Game.SAVING_ENABLED = true`). Player data lives in the DataStore
`PlayerData_v1` through ProfileStore, with session locking, auto-save, save on leave and save on
server shutdown. This page says what to switch on in Studio and Creator Hub, how to test it, and
which analytics answer the plan's "numbers to watch".

## 1. One-time settings (do these first)

1. **Publish the place.** File → Publish to Roblox (or Save to Roblox As… for the Dev place).
   DataStores only exist for published places.
2. **Enable Studio access to API services.** Home → Game Settings → Security →
   *Enable Studio Access to API Services* → ON → Save. Without it, ProfileStore falls back to an
   in-memory store in Studio and nothing saves (Output says so).
3. **Leave HTTP requests off.** Saving and analytics don't need *Allow HTTP Requests*.
4. **Studio test players.** With API access on, Studio play tests read and write the **real**
   `PlayerData_v1` store (your own account's save, and `Player_-1`, `Player_-2` for local
   server test players). To keep test sessions away from real saves later, set
   `Config/Game.USE_MOCK_STORE_IN_STUDIO = true`.
5. **Never rename** `PROFILE_STORE_NAME` after launch: a new name is a new, empty store.

Nothing needs to be switched on for analytics: `AnalyticsService` events are sent from live
servers automatically.

## 2. Test saving (section 3 "Done when")

Do these in a **published** place, in a live server (Play from the website or Creator Hub),
not only in Studio.

- [ ] Join, earn cash, sell a car, place a build piece, leave. Rejoin: everything is still there.
      Output (F9 → Server) shows `[DataService] Loaded <name> (session N, data v2)`.
- [ ] Repeat leave/rejoin and server-hop 20 times in a row (section 3).
- [ ] Two servers can't load the same profile: join server A, then join server B from another
      device with the same account. Server A kicks with "Your garage was opened on another
      server"; B loads the up-to-date data.
- [ ] Close the game in the middle of selling a car: no duplicated or lost cash or parts.
- [ ] `[DataService] Saving ON (PlayerData_v1), data v2` is printed when a server starts.

What happens when data can't load: the player sees "Loading your garage…" (after 8 s a note
that a previous server may still be closing). After 45 s (`DATA_LOAD_TIMEOUT`) they see
"Couldn't load your garage" and are kicked with "Your progress is safe. Please rejoin in a
minute." Nothing is written in that case. A profile saved by a **newer** game version is never
loaded by an older server: the player is asked to rejoin to get the new version.

## 3. Test purchases (section 12 "Done when", with the shop thread's ShopService)

Developer product receipts go through `DataService.ProcessPurchase`, which grants once per
receipt id and only answers `PurchaseGranted` after the receipt id is saved.

- [ ] Buy each product 3 times in a row: exactly 3 grants.
- [ ] Leave during a purchase: delivered on the next join.
- [ ] Buy a product on the game page: delivered on join.
- Live purchases cost real Robux; test with the cheapest products.

## 4. Analytics: the numbers to watch

Creator Hub → your experience → **Analytics**. Charts take about 24 hours; use the **View Events**
button on the Economy, Funnel and Custom pages to see events within minutes.

| Plan metric (target) | Where to read it | What the code sends |
| --- | --- | --- |
| Day-1 retention (25%+) | Analytics → Retention | Built in. The **Onboarding** funnel shows *why*: the step with the biggest drop is the next fix. |
| Day-7 retention (8%+) | Analytics → Retention | Built in. Garage **progression** path shows where players stall. |
| Average session length (15 min+) | Analytics → Engagement | Built in. `Played10Min` onboarding step. |
| Share of players who buy (2%+) | Analytics → Monetization (paying users) | Built in, plus **Shop** funnel and custom `FirstPurchase`, `RobuxPurchase`. |
| Invites sent per player (rising) | Custom → `InviteSent` (count ÷ DAU) | Logged when the invite prompt opens. |
| New players from invites and Share Links (rising) | Custom → `JoinSource` (field: Invite / ShareLink / Teleport / Direct); Acquisition dashboard for Share Links | Logged once per new player. |

### Every event

| Type | Name | Steps or fields |
| --- | --- | --- |
| Onboarding funnel | (built-in `Onboarding`) | 1 Joined → 2 FirstPileSearched → 3 FirstPartFitted → 4 FirstVehicleSold → 5 FirstUpgrade → 6 Played10Min → 7 InvitedFriend. New players only; each step once per player, saved in the profile. |
| Funnel | `Shop` | 1 OpenedShop → 2 ViewedProduct → 3 PurchasePrompted → 4 PurchaseGranted (field 1: product key). ShopService logs 1–3; DataService logs 4. |
| Funnel | `CrewHaul` | 1 HeavyHaulSeen → 2 SecondPlayerJoined → 3 HaulDelivered |
| Progression | `Garage` | Level 2–5 completed |
| Economy | Cash sources and sinks | Sku names such as `VehicleSale_car_hatch`, `GarageUpgrade_Lv3`, `Build_shelf`, `TowTruck_flatbed`; field 1 = vehicle class where there is one. Transaction type `IAP` for skus starting `Shop_`/`Product_`, `TimedReward` for `Daily_`/`Timed_`. |
| Custom | `InviteSent`, `JoinSource`, `VehicleSold` (value = price, field = vehicle), `LegendaryFound` (field 1 item, field 2 Pile/Wreck/HeavyHaul), `HeavyHaulDelivered`, `RobuxPurchase`, `FirstPurchase` (value = Robux, field = product), `RebirthDone`, `TradeCompleted` (ready for when those ship) | |
| Custom (health) | `DataLoadFailed` (field: reason), `DataRepaired` (value = fixes, field = fields) | Should stay near zero. A spike means DataStore trouble or a bug writing bad values. |

Limits respected: 3 funnels of 10, 12 custom event names of 100, ≤ 3 custom fields per event,
low-cardinality field values, and a per-minute budget under 120 + 20 × players.

## 5. Before going public (plan section 16.2, the parts code can't do)

- [ ] Studio API access on and live saving tested (sections 2–3 above).
- [ ] Every analytics event seen in **View Events** at least once.
- [ ] Passes and products created in Creator Hub and their ids put in the shop config.
- [ ] Referral reward banner configured in Creator Hub (see Roblox's Friend Invite Reward System guide).
- [ ] Share Link created (Creator Hub → Share Links) and used in the game description and clips.
- [ ] Maturity & Compliance questionnaire submitted.
- [ ] Server size 8, automatic translation on.

## 6. Data erasure requests (GDPR / Right to Erasure)

Profiles are tagged with the player's user id. When Roblox forwards an erasure request, run
`python tools/erase_player.py <universeId> <userId>` (dry run), then add `--delete`. It needs
`ROBLOX_API_KEY` with DataStore read and delete permissions for this experience.

## 7. Changing the data shape later

See the header of `src/server/Lib/DataSchema.luau`: add the field to the template, raise
`VERSION`, add a migration from the old version, add a case to `Tests/DataTests`. Old servers
refuse data from newer versions, so a rollout never overwrites new fields with old code.
