# Strategic Resources — Production & Combat Integration Design

> **Status:** Design freeze v2 (1900–2100) + soft-shortage integration slice  
> **Scope:** 1900–2100 campaigns; low-micro strategic stockpiles  
> **Does not claim:** full engine rewrite, trade UI, or Vic3 goods market

## 1. Design goals

| Goal | Implication |
|------|-------------|
| Resources **matter** | Shortages change production speed/reliability; fuel hits ops mobility |
| **No micro** | Province *sources* vary; player sees few stockpiles, not daily goods assignment |
| **Era honesty** | WWI/WWII players never see late unlocks (He-3, antimatter, etc.) |
| **Tech-driven** | Plastics = tech modifiers; energy plant *types* scale with tech/size, all feed Energy |

## 2. Player-facing majors (8 strategic inputs)

| # | Major | Player sees | Province / tech sources (hidden detail) | Production | Combat / ops | Scarcity lever |
|---|--------|-------------|------------------------------------------|------------|--------------|----------------|
| 1 | **Steel** | Always | Iron, steel industry | Hulls, armor, guns, ships, infantry eq | Repair / rebuild tempo | Mines + industry |
| 2 | **Aluminum** | Always (ramps interwar+) | Bauxite, light industry | Airframes, light structure | Air generation | Control + trade |
| 3 | **Energy** | Always (primary “power” meter) | Coal, natural gas, oil-as-power, biomass/wood (early), hydro, nuclear plants, fusion (late) | Industry throughput; conversion into Fuel | Home-front tempo | Sources + plant tech/size |
| 4 | **Fuel** | Always (mobility meter) | Oil fields, synthetics from Energy, gas-to-liquid (tech) | Motor/air/naval/rocket **lines** | **All vehicles burn Fuel**; jets & rockets burn more; ships/logistics | Oil + Energy→Fuel conversion |
| 5 | **Rubber** | Always | Tropical rubber, synthetics (tech; plastics age buffs efficiency) | Tires, seals, air/ground | Mobility readiness | Tropics + synthetics |
| 6 | **Electronics** | Always (critical weight) | Copper → radio → computers → semiconductors | Sensors, FC, high-end air/naval/space | Detection, accuracy, C3 | Advanced industry |
| 7 | **Specials** | Always (critical weight) | Chromium, tungsten, nickel, rare earths, explosives chain | High-end alloys, special ammo, quality modules | Quality edge | Sparse deposits |
| 8 | **Fissiles** | **Unlocked ~1940s+** | Uranium (map), enrichment projects | Reactors, nuclear propulsion, warhead programs | Strategic power / late navy | Sparse + tech gates |

**Aliases** fold map/province tags into these eight (see `production_cost_rules.json` → `major_resources`).

### Energy: many plants, one meter

- Province deposits stay **typed** (coal / oil / gas / uranium / etc.) for realism and plant icons.
- Each **energy plant** (or province extraction node) has a **type icon** (coal plant, oil burner, gas, hydro, fission, fusion…).
- All types contribute to national **Energy income** (and oil-class sources can also contribute to **Fuel** feedstock via refining).
- **Scale without micro:** plant output = base(province) × tech_efficiency × size_tier × doctrine. Player upgrades **size/tech/doctrine**, not daily fuel mix clicks.
- Wood/dung/biomass: early/low-dev **Energy** sources only; not separate majors.

### Fuel burn (ops + production)

| Consumer | Relative Fuel burn (design intent) |
|----------|-------------------------------------|
| Early trucks / armor | Baseline |
| Jets | Higher than prop |
| Rockets / missiles / space launch | Very high |
| Naval steaming | High continuous |
| Production lines (motor/air/naval/rocket) | Daily **Fuel** cost on the line |

Fuel is **one stockpile**, drawn by factories *and* operations.

## 3. Four goods (SIM-14 v2) — confirmed 31 Dec 2026

Mike's decision: food folds into sustainment, fuel stays its own good, and operations use the four goods below. This replaces the earlier ops triad, which listed a separate Supplies pool ("ground sustainment; food/logistics abstraction feeds this") plus manpower and fuel.

**Confirmed.** The four goods are the SIM-14 v2 set. Shipped code still has a supplies path and `compute_food_cohesion_delta` (§8). Whether civilian food keeps any separate stability or cohesion effect is open (v2.10 item 3). This section does not decide it.

### v2.1 Confirmed goods

| # | Good | Contents |
|---|---|---|
| 1 | **Sustainment** | One bulk good: food, uniforms, helmets, basic ammo, grenades, tools, medical supplies, clothing, utensils and knives. No separate munitions or food good. |
| 2 | **Fuel** | Separate. Motorized and armored units, aircraft and ships. Industrial fuel use stays as in §2. |
| 3 | **Equipment replacements** | Weapons, vehicles and guns. |
| 4 | **Manpower** | Soldiers, crews and their replacements. |

### v2.2 Supply rules

Rules R1–R7 are the Dec 30 decisions, recorded with their sources. Items marked **proposal** or **open** are not decided.

| Rule | Source | Meaning for all four goods |
|---|---|---|
| **R1** Cut-off units | Dec 30, 7:45 PM ET | No new goods over land. Only actual sea (working port and convoy route) or air delivery, and only what that delivery carries. The unit keeps using its own on-hand stock and any friendly local depot or fort stock. |
| **R2** Gradual refill | Dec 30, 7:45 PM ET | Units in combat refill gradually, never all losses at once. They recover faster once out of combat and connected. |
| **R3** Real stockpile | Dec 30, 7:45 PM ET | Every delivery is debited from real stock and travels the supply network. No free refills. |
| **R4** Growing penalties | Dec 30, 7:51 PM ET | Penalties to organization, combat strength, morale and readiness grow the longer a unit stays cut off. |
| **R5** Routes and time | Dec 30, 7:51 PM ET | Goods trace a real route from front depot, factory or capital and take travel time. |
| **R6** Capture | Dec 30, 7:51 PM ET | Front stock can be captured when the depot's province falls. |
| **R7** Reconnection | Dec 30, 8:02 PM ET | Breaking an encirclement by any means, including land units opening a route, reconnects the unit. Penalties stop growing, recovery resumes, and goods arrive by normal travel time. |
| **Dec 31 additions** | `EOA_MASTER_DESIGN.md`, Dec 31, 12:30 PM ET | Show supplied, partial, or cut off/encircled on the unit itself. Forts may hold a partial local stock that lets cut-off defenders hold out longer (idea stage, not locked). The Dec 31 mod load order (8:19 AM) and the Dec 30 rule that new features keep numbers in documented data files apply to any new rates. |

Rules from AI-STALL-1 exist today only behind `EOA_AI_STALL_FIX` (default off). **Proposal:** put v2 behind a switch as well.

**Shared transport (proposal, from SIM-11 supply transit plan):**

- **Medium transit** for all four goods: 0.5 day per rail hop, 1 per land hop, 1.5 per mountain hop, 2 per sea hop, plus a 1-day hand-off. SIM-11 adds the hand-off once per leg: source to front depot, and front depot to unit.
- **Sources:** provinces with **active factories**, plus the capital. Do not use `factories > 0`: SIM-11 found that on 421 of 421 GER and 320 of 320 FRA provinces, which would make every front province its own source. SIM-11's second measurement pass used the capital, scenario `key_provinces` and `industrial_hub` provinces as stand-ins. The active-factory definition here replaces those stand-ins and has not been re-measured.
- **Flow:** factory or capital → transit → front depot → transit → unit. A directly reachable factory or capital may also serve a unit through the same transit queue. Debit the source when the shipment leaves, and count in-transit shipments against the destination's gap so the same gap is not shipped twice (R3, R5).
- **Cut routes:** if a shipment's route is cut, it does not arrive over land. Reroute it, or hold it at the last friendly depot. After reconnection, send it again at normal travel time (R1, R7).
- **Known limits:** SIM-11 found no rail data in the `world_accurate` layers, and a broken sea graph (sea adjacency is covered by SIM-12). Overseas legs need a sea fix or an explicit overseas rule. SIM-11 set no Medium air value, so air delivery time remains open. Air delivery still carries only what the mission actually carries.

**Shared depot capture (proposal, from SIM-11 §4; R6):**

- **After a battle:** 50% captured by the attacker, 25% destroyed, 25% evacuated to the nearest friendly depot if a route exists, otherwise destroyed.
- **Undefended province:** 70% captured, 10% destroyed. SIM-11 does not assign the remaining 20%. **Proposal:** evacuate it the same way as the battle remainder, otherwise destroy it. Confirm this.
- **Scorch:** the defender may choose to scorch. Captured: 0%. Destroyed: 75%, per SIM-11. The province loses infrastructure or development. SIM-11 also leaves the remaining 25% of a scorched depot unassigned; **proposal:** treat it as evacuated if a route exists, otherwise destroyed. AI scorches only when retreating and the depot is above a threshold still to be set.
- **Recapture:** a province recaptured within 30 days gives no second capture payout.
- Captured goods go into the **depot**, not straight to units, and move on with normal transit. Captured foreign equipment is usable at a penalty or only in part. Depot stock stays capped. Capture applies only when the control change is applied, not when a light capture is queued.
- Goods carried by a unit stay with that unit. This capture rule covers depot stock.

### v2.3 Sustainment

Rows are **proposal unless a rule or the confirmed-goods table already fixes them.**

| Aspect | v2 | Rules |
|---|---|---|
| **Who needs it** | Every unit in every nation: infantry, garrisons, motorized and armored divisions, engineers, marines, parachute and mountain troops, aircraft crews and ships. Needs scale with people present. For land units, derive need from live formation composition using the existing template formula (`ceil(infantry headcount × 0.8 + specialized bonus)`). Air and naval sustainment need was not measured. Specialized kits remain variants of this one good, with basic as the fallback if the specialized kit is missing (fallback is a proposal). | R3 |
| **Daily upkeep by mode** | Units consume their own on-hand sustainment every day. Reuse the existing `data/supply/supply_rules.json` `consumption_rates` as relative weights: `stored_at_hub` 0.08, `readied` 0.35, `training` 0.75, `combat` 1.0. These are weights, not kit counts per day. Multiply by a base daily rate **still to be set** after measuring kit output per factory. | R3 |
| **Combat** | Combat uses the `combat` rate. This single charge covers food and basic ammo, grenades and medical supplies. Do not add a second ammunition charge. | R3 |
| **Movement** | Moving units use extra sustainment above their base mode, with more in bad terrain or weather. Amount to be set. There is no movement mode in `consumption_rates` today. | R3 |
| **Losses** | Sustainment carried by lost soldiers is lost with them. Surrendered or destroyed units' remaining sustainment is not a new automatic payout; only depot stock uses the depot capture rule. | R3, R6 |
| **Refits** | Upgrading basic to improved or specialized kits draws the new kits from real stock and delivers them by route. The unit keeps using old kits until the new ones arrive. Whether unused old kits return to the depot or are consumed by the refit is open. | R2, R3, R5 |
| **Storage: unit on-hand** | Each live unit carries sustainment up to its need, and consumes only from this stock. | R1, R3 |
| **Storage: depot** | One sustainment entry per depot, replacing general depot supplies and munitions. Forts may hold a smaller sustainment stock for defenders (Dec 31 idea). | R5, R6 |
| **Storage: national** | Country stockpile receives factory output. **Proposal:** locate that stock at the factory province that made it, or at the capital, so every shipment has a real origin. The national total becomes the sum of located stock, not a second pool. | R3, R5 |
| **Travel** | Shared Medium transit. Units request only the gap not already covered by incoming shipments. In-combat receipt is gradual. Cut-off units use on-hand stock, then friendly local depot or fort stock. | R1, R2, R5, R7 |
| **Shortage stages** | Keep the v1 stages as proposals: **partial**, kits below 80%, lowers readiness; **severe**, below 50%, also lowers organization recovery; **exhausted**, 0%, adds attrition. The existing template path uses readiness ×0.75 and supply consumption ×1.15 for any sustainment shortage. Apply one penalty per stat, not stacked copies. Encirclement penalties grow separately over time. Show the Dec 31 unit indicator: supplied, partial, or cut off/encircled. On reconnection, penalties stop growing; actual stock recovers only as deliveries arrive. | R4, R7, Dec 31 |
| **Capture** | Shared 50/25/25 battle split, 70/10 undefended, scorch, 30-day recapture rule. Captured sustainment is usable by the attacker without a foreign-equipment penalty (**proposal**), because it is bulk gear. Apply the same split to fort stock if forts are added. | R6 |
| **Production and AI** | Sustainment lines produce into real stock. The existing `ProductionCostCalculator.gd:285-293` costs sustainment as `infantry_equipment`. Starting lines are listed in v2.8. **AI:** same rules as the player. Keep at least one sustainment line while national, depot and in-transit sustainment together are below the army's outstanding need plus its expected use over the delivery time. Add lines from free factories if that gap persists, and pause extra lines when the target is met. The target itself is to be set after measuring output. Use the AI's existing priority areas to send stock to fronts; no clicking of individual shipments. | R3, R5 |
| **Starting stock** | Keep v1: each nation starts with sustainment of about **1.0 × the army's kit need**, so 1936 armies start supplied. **Proposal:** fill units first, and put any remainder at the capital and active factories or initial front depots before day 0. Today units carry none, so filling units and also giving a full national reserve would double the stock; count the 1.0× as the total national amount. Confirm whether Mike wants 1.0× in addition to filled units. | R3 |
| **Today vs new** | **Today:** sustainment is a one-time requirement in division-template data. Nothing drains it per day. Live 1936 formations have no sustainment TOE key. ITA and GER country stockpiles held no sustainment on days 0, 30, 90 and 180, at peace and at war. No 1936 starting lines (§1, §2). **New:** live-unit need from composition, daily and mode-based drain, unified depot stock, routed refill, live shortage stages, capture, AI lines and starting stock. | — |

### v2.4 Fuel

Fuel stays separate from sustainment (**confirmed**). The rows below are **proposal unless marked**.

| Aspect | v2 | Rules |
|---|---|---|
| **Who needs it** | Motorized and armored units, aircraft and ships. Pure foot units use sustainment only. A mixed unit uses fuel for its motorized or armored part. Some factories also use fuel as an input (§2); keep that industrial use, and decide whether it shares the same pool (open question). | R3 |
| **Daily upkeep by mode** | Stationary fuel use is low. Use the existing `consumption_rates` only as a starting reference for stored, readied, training and combat modes; fuel weights may need their own values. No new daily rate is set here. | R3 |
| **Combat** | Burn fuel in combat for motorized and armored units, for aircraft sorties, and for ships in battle. | R3 |
| **Movement** | Main fuel use: moving on land, flying, sailing. Charge actual movement or operation. | R3 |
| **Losses** | Fuel carried by a destroyed vehicle, aircraft or ship is lost. | R3 |
| **Refits** | A refit that adds motorized or armored elements gives the unit a fuel need. A refit does not create free fuel. Excess fuel when converting to a unit that needs less is returned to a reachable depot only by normal transport, or remains with the unit up to its capacity (choice open). | R3, R5 |
| **Storage: unit on-hand** | Keep the formation's `fuel_level`. Extend the same idea to aircraft and ships where they already have their own fuel or endurance. | R1 |
| **Storage: depot** | Keep `ProvinceDepotState.fuel_stockpile`. Ports and airports are the natural fuel depots for ships and aircraft. Forts may hold some fuel if the Dec 31 fort idea is adopted. | R5, R6 |
| **Storage: national** | Keep national `fuel` resource stock. Oil remains a feedstock for fuel. | R3 |
| **Travel** | Shared Medium transit from active source provinces and the capital to depots, ports and airports, then to units. A fuel source province would need to count as a supply source for fuel even without an active military factory (**proposal**); otherwise fuel first moves to the capital. | R1, R2, R5, R7 |
| **Shortage stages** | **Proposal:** partial fuel lowers movement; severe fuel also lowers combat effectiveness of the motorized, armored, air or naval part; no fuel stops offensive movement and sorties and reduces those parts to a defensive state. Thresholds and magnitudes to be set; do not copy sustainment thresholds without testing. The unit indicator names fuel as the reason when fuel is the limiting good. | R4, R7, Dec 31 |
| **Capture** | Shared 50/25/25 battle split, 70/10 undefended, scorch, 30-day recapture rule. SIM-11 §4 item 7 explicitly named general and munitions tons; extending the same split to fuel is a new proposal, consistent with v1. | R6 |
| **Production and AI** | Keep existing sources: oil fields, synthetics from Energy, and gas-to-liquid. Imports by trade remain possible. **AI:** pre-position fuel at fronts, ports and airports used by fuel-consuming units, based on their recent use, and prefer fuel-supplied units for offensives. Credit every depot fuel gain to real production or a real transfer. | R1, R3, R5 |
| **Starting stock** | Keep existing scenario fuel and oil values. Fill starting units to their existing starting levels. Starting fuel per nation was not measured in §1–§3; measure it before adding any new starting amount. | R3 |
| **Today vs new** | **Today:** `refuel_formation_from_stockpile:5282` raises formation `fuel_level` directly from national fuel, then oil. Foot units are skipped, and empty stock invents nothing. Oil refineries add local depot fuel (`SupplyManager.gd:2426`, `8.0 × days`). Naval fuel has a separate path (`SupplyManager.gd:_process_naval_fuel_endurance_and_repair`). **New:** one fuel chain through depots with travel time, cut-off checks, shortage stages and capture. Whether refuelling may still substitute oil is open; **proposal:** convert oil to fuel only through production. | — |

### v2.5 Equipment replacements

| Aspect | v2 (proposal unless marked) | Rules |
|---|---|---|
| **Who needs it** | Every unit: rifles and other small arms, artillery and guns, trucks, tanks, aircraft and ships. Keep separate item types within this one category, using the live TOE keys (`infantry_equipment`, `trucks`, `artillery`, `support_equipment`, `tanks`, and so on). | R3 |
| **Daily upkeep by mode** | No routine daily consumption. v1 mentioned breakdowns without a measured rate; **proposal:** leave routine wear at zero for the first version, or measure it first. Feeding equipment as daily supplies is not needed. | R3 |
| **Combat** | Equipment is lost when damaged or destroyed in combat. Ammunition fired is sustainment, not equipment. | R3 |
| **Movement** | No equipment consumption by default. Optional breakdowns during movement remain open. | R3 |
| **Losses** | Keep removing lost equipment from the unit's on-hand stock through `apply_combat_equipment_loss`. Replacement creates a request for real stock. | R1, R3 |
| **Refits** | Replacing old models with new ones draws new items from real stock and sends them by route. Return replaced usable items to a friendly depot by the same network, or retire them. Do not swap the whole unit instantly. | R2, R3, R5 |
| **Storage: unit on-hand** | Existing unit equipment stock by TOE key. | R1 |
| **Storage: depot** | **New:** per-depot equipment stock by item type, as SIM-11 §4 requires. Depots today hold only abstract tons. | R5, R6 |
| **Storage: national** | Existing country equipment stockpile, loaded from scenario `starting_equipment_stockpile`. **Proposal:** give each quantity an origin at an active factory province or the capital. | R3, R5 |
| **Travel** | Replace instant TOE refill with the shared Medium transit queue. Reserve and debit stock at dispatch. Keep gradual receipt in combat and faster recovery out of combat. Every refill path must use this queue. | R1, R2, R3, R5, R7 |
| **Shortage stages** | **Proposal:** show partial when the unit is under-equipped. SIM-11 reports units as under-equipped at TOE fill < 0.8; that is a measurement threshold, not a new penalty. Keep existing equipment combat effects for live formations (`get_formation_equipment_combat_stats:1362-1429`: a shortage of the design gives soft ×0.62, hard ×0.58, readiness ×0.68, organization 0.82) until a staged version is tested. Encirclement adds growing penalties. No equipment attrition beyond normal losses. | R4, R7, Dec 31 |
| **Capture** | Shared 50/25/25 battle split, 70/10 undefended, scorch, 30-day recapture rule. Captured items enter the attacker's depot. Foreign equipment is usable at a penalty or only as a fraction (SIM-11). | R6 |
| **Production and AI** | Keep existing rifle, armor, fighter and naval lines. The additional sustainment lines come from free factories, so these stay. **AI:** assign production to the equipment its units and depots actually lack, counting in-transit stock. Use the same rules for player and AI. | R3, R5 |
| **Starting stock** | Keep existing scenario stock (for example GER 12,000 `infantry_k98` and 800 armor; ITA 8,000 carcano and 600 cv33) and existing starting unit fill. The §1 audit used `initialize_starting_unit_equipment_fill(0.91)`. | R3 |
| **Today vs new** | **Today:** `daily_formation_reinforce_from_stockpile:2920` → `reinforce_unit_toe_from_stockpile:2820` → `auto_reinforce_unit_from_stockpile:1537` → `request_equipment_for_unit:1498` → `take_toe_equipment_from_country_stockpile:1470` moves equipment instantly from the country stockpile. **New:** depot equipment stock, located sources, routed delay for all refill paths, routed refits and capture. | — |

### v2.6 Manpower

| Aspect | v2 (proposal unless marked) | Rules |
|---|---|---|
| **Who needs it** | Every unit in every nation: soldiers and the crews of vehicles, guns, aircraft and ships. | R3 |
| **Daily upkeep by mode** | No routine daily manpower consumption while the unit is supplied. Training uses training-mode sustainment (and fuel where relevant), not a separate loss of people. | R3 |
| **Combat** | Casualties reduce the unit's people. | R3 |
| **Movement** | No manpower consumption by default. | R3 |
| **Losses** | Combat losses, and attrition when sustainment is exhausted, remove people. Replacements are drawn from the national manpower pool. Avoid counting the same casualty twice across strength and personnel. | R3, R4 |
| **Refits** | A refit to a template needing more people sends additional people. Surplus people return to the national pool through a friendly route, or stay with the unit until it can return them (open choice). | R3, R5 |
| **Storage: unit on-hand** | People currently in the unit, reflected in unit strength. | R1 |
| **Storage: depot** | **Proposal:** optional small replacement pool at rear and front depots, so reinforcements can wait near the front. Start without persistent depot manpower if a direct capital-to-unit trip is simpler; either way people must travel. | R5, R6 |
| **Storage: national** | National manpower pool. This pool is the only source of replacement people. | R3 |
| **Travel** | Shared Medium transit from the capital, or from the depot holding the replacements, labelled as crew cargo. Reuse `AttritionReplenishmentLedger` crew-ton calculations for cargo weight only; the actual people must be debited. Gradual integration in combat. | R1, R2, R3, R5, R7 |
| **Shortage stages** | **Proposal:** fewer people lowers the unit's strength. If the national pool is empty, the unit simply receives no replacements. No additional manpower-specific attrition. Encirclement penalties still apply. | R1, R4, Dec 31 |
| **Capture** | **Manpower is not captured as usable manpower.** People are not added to the attacker's manpower pool. If a depot holds replacement people, evacuate them where a friendly route exists; otherwise they are lost to the defender (for example as prisoners), without joining the attacker. No scorch payout and no recapture payout for people. This differs deliberately from the material 50/25/25 and 70/10 splits. | R6 |
| **Production and AI** | Manpower is not made on factory lines. It comes from the nation's existing manpower sources. The shipped food → cohesion path can soft-gate manpower recovery (§8); whether that separate civilian-food effect remains is open (v2.10 item 3). **AI:** keep enough manpower to replace losses, and prioritize connected front units. Never grant free strength. | R1, R3 |
| **Starting stock** | Keep each nation's existing starting manpower and starting unit strengths. Starting national manpower was not measured in §1–§3. | R3 |
| **Today vs new** | **Today:** `ProductionManager.apply_manpower_reinforce_with_experience:1919` handles strength reinforcement. With `EOA_AI_STALL_FIX` on, `stall_fix_pay_strength:1032` pays a strength step with a TOE **equipment** item; with it off, comments describe a historical free trickle. `SupplyManager.record_attrition:1370` and `AttritionReplenishmentLedger.compute_replenishment_cargo:77-109` compute abstract crew tons and remove nothing. Whether the manpower function itself debits a national pool was not verified here. **New:** separate manpower debit, routed travel, and decoupling personnel replacement from equipment payment. | — |

### v2.10 Open questions

1. How do abstract depot tons convert into sustainment kits? What is the base daily sustainment use? Both need measured kit output per factory.
2. Are missiles, drones and rockets equipment items, or do some of them also fold into sustainment?
3. Should civilian food keep its separate effect on stability and manpower recovery? Shipped code still applies `compute_food_cohesion_delta` (§8). Not decided here.
4. Should specialized sustainment kits (improved, engineer, marine) remain distinct variants, and can basic kits always substitute for them?
5. Is the 1.0× starting sustainment the total across units and stores (as proposed here), or a reserve on top of fully filled units?
6. What happens to sustainment, fuel and equipment left over after a refit?
7. Can units still refuel with oil when fuel is empty, and do factories and units share one fuel pool?
8. Does the existing manpower reinforcement path debit a national manpower pool? Should depots hold manpower, or should people travel directly from the capital?
9. Where do the unassigned shares go: 20% of an undefended capture, and 25% of a scorched depot?
10. Which exact factories count as active, and are fuel-producing provinces also direct sources?
11. Will the sea graph be fixed before this slice, and how long does air delivery take under Medium?
12. Should forts hold all three material goods or only sustainment, and how much? Forts are still an idea for Mike to decide after the playtest.

## 4. Tech modifiers & late unlocks (not always visible)

| Item | Treatment |
|------|-----------|
| **Plastics** | Tech modifier: improves **Rubber** and **Electronics** efficiency / shortage resilience (no separate stockpile) |
| **Helium-3** | Endgame/scenario unlock; feeds **Energy** or advanced Fuel conversion when visible |
| **Antimatter** | Endgame-only; not in WWI/WWII UI or resource browser |
| **Fissiles** | Major #8; hidden until nuclear-era unlock / scenario year |

**Visibility rule:** resource browser and mapmode only list majors with `unlocked_for_player` (era/tech/scenario). Locked icons never appear in 1918/1936 campaigns.

## 5. Peer-game review (unchanged recommendation)

| Game | Adopt | Avoid |
|------|--------|--------|
| **HOI4** | Few strategic resources; conquest/trade matter | Mandatory trade-click micro |
| **Stellaris** | Soft shortage empire-wide | — |
| **Vic3 market** | Goods *feel* real | POP/goods micro |

**Rejected:** full goods market · hard line halt · dozens of niche stocks · permanent He-3/antimatter majors.

**Model:** `strategic_stockpile_soft_shortage` — fill ratio, critical weighting, production continues slower/worse under shortage.

## 6. Shipped integration (first slice)

| Piece | Location |
|-------|----------|
| Major registry (8) | `data/production/production_cost_rules.json` → `major_resources` |
| Shortage math | `ProductionCostCalculator` (+ `ProductionManager` daily tick) |
| Pure product + tests | `tools/map_generation/lib/resource_production_shortage_product.py` |
| Dual package | `resource_production_primary` |

## 7. Shipped harvest / plants / tech (second slice)

| Piece | Location |
|-------|----------|
| Harvest rules | `data/production/resource_harvest_rules.json` |
| Calculator | `scripts/production/ResourceHarvestCalculator.gd` |
| Daily tick | `ProductionManager.daily_resource_harvest_tick` (before equipment lines) |
| Plant factory types | `factory_rules.json` + `FactoryManager.create_resource_plant_for_province` |
| Tech tree | `data/technology/trees/resource_industry.json` (+ uranium/fusion unlocks) |
| Pure + dual | `resource_harvest_economy_product` · `resource_harvest_primary_live` |

## 8. Shipped economy depth (third slice)

| Piece | Location |
|-------|----------|
| Food → supplies → cohesion | Shipped: `compute_food_cohesion_delta` + harvest tick → `apply_pillar_shift`. §3 folds food into Sustainment. Whether this civilian stability effect remains is open (§3 v2.10 item 3). |
| Production reliability → combat | stamped on complete; scales formation soft/hard/readiness |
| Plant auto-seed / upgrade | `FactoryManager.auto_seed_resource_plants` · scenario spawner · size tiers |
| Fuel ops burn | jets/rockets > trucks; `ProductionManager.burn_ops_fuel` |
| Dual package | `resource_economy_depth_primary_live` |

## 9. Shipped open-items surface (fourth slice)

| Piece | Location |
|-------|----------|
| Plant place / upgrade surface | `FactoryManager.place_resource_plant` · `get_plant_browser_for_province` · upgrade |
| He-3 / antimatter year deposits | `apply_endgame_deposits` · ScenarioLoader after factory spawn |
| Majors trade | `TradeManager.create_major_resource_trade` · `build_major_resource_trade_board` |
| Browser visibility | `build_resource_browser` (fissiles/endgame gated) |
| Dual | `resource_open_items_primary_live` |

## 10. Later phases (still open)

- Full graphical plant **mapmode panel** (surface APIs live; rich editor chrome later)  
- Dedicated Trade **screen** chrome (board/offer APIs live)  
- He-3/antimatter **authored** world_full deposit maps (injector covers year-gated bootstrap)  



## 11. Balance notes

- **Energy + Fuel** split: industry can run on coal-heavy Energy while Fuel stays oil-short (historical Axis problem).  
- **Critical:** electronics, rubber, specials, fissiles (when unlocked).  
- Soft floor ~55% production speed under empty stockpile keeps agency mid-war.

## 12. AI production planner (AI-PRODUCTION-1)

`EOA_AI_PRODUCTION` defaults off. Unset, empty, and `0` leave production, factory timers, retooling, and save bytes on the AI-ECON-1 path. `EOA_AI_PRODUCTION=1` builds an event-driven planner. It does not add a production tick and it does not run from the multi-AI decision seed.

`EOA_TECH_MINOR_IND` defaults off. Unset, empty, and `0` leave factories, agents, production, and save bytes unchanged. `EOA_TECH_MINOR_IND=1` gives each land-owning synthesized minor on a new `world_accurate` campaign starting standard factories and one agent. Save and load restore what was saved and do not add those factories or agents to an older campaign.

The planner queues `{who, action, targets}` and the simulation applies them at the next production-tick boundary. It rechecks owner, eligibility, design, hold, and cap at apply time. It plans one nation only when that nation has a trigger: a new unlocked design, a free or new factory, war or peace, a stock that crosses below 60% of need (re-armed only after recovery to 100%), or that nation's staggered monthly day. The first tick of a new campaign may plan once. Several triggers on the same day are one plan.

Idle and new factories are filled before any retool. A retool must beat 180 days of loss by 25%, including downtime and lost progress. A same-role upgrade to a newer design with equal or better combat stats or infantry generation can also qualify when the newer design is slower to build, provided downtime and lost progress leave time within that horizon. Same-family switches keep 70% of the line and factory time and 80% of tooling, and that discount is applied only on this AI step. The player retool path is unchanged. Lines hold 60 days and ships hold 180; a hull already in progress is not interrupted. Caps are 4 retools per rolling year, 2 when the nation has 1–4 lines, and 1 per month. Queued retools count. The human player's factories are never assigned or retooled.

A plan triggered by research or a newly unlocked design only retools a line from an older design to a newer design in the same role. A cross-role retool requires a surplus source role and a target role whose combined stock and projected existing output are below 60% of that role's need; the fallback demand is counted once per role. A cross-role retool may not move a line away from infantry if the nation's remaining infantry output would be below its infantry demand. These rules are rechecked when the command is applied.

Need is daily demand times 30 days, or 60 days at war. The shortage tracker has no per-design demand, so demand falls back to 1 unit per day. Fuel, manpower, refineries, and new shipyard construction have no paid tick-boundary command, so the planner records those gaps and does not write them. TECH-NATION-1 is not in this tree. Nation and year checks use `country_may_use_design` and `get_unlock_year` before `get_design_availability`, because the starting-recipe bypass returns available before the year check.

Factory retool timers advance once per production day, for AI-owned factories only, and only while the switch is on. Line timers were already advancing. With the switch on, a null scenario loader can place one shipyard on the lowest owned economy port. With the switch off, that loader still returns no shipyards.
