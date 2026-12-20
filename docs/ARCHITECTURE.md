# Architettura `rana-sandbox-2°`

## Regole non negoziabili
- **Jolt unica verita fisica**: nessuna simulazione parallela in GDScript; la fisica decide posizioni e contatti.
- **Tipizzazione statica strict** (`untyped_declaration=2`, `unsafe_*=1`): ogni var, parametro, ritorno e `for` ha un tipo esplicito.
- **Logica != visuals/UI**: simulazione in `src/world` e `src/systems`; mesh, materiali e HUD separati e non influenzano lo stato.
- **Data-driven `.tres`**: oggetti in `data/items/*.tres` (`ItemData`), legami in `data/bonds/*.tres` (`BondDef`), scena in `.tscn`.
- **Tick 8 Hz**: termica, elettrica e aria girano a `tick_hz = 8.0` in `PhysicsTickManager`, non a 60 Hz.
- **ID interi stabili (Opzione B, Co-op-friendly)**: `IdPool` assegna body/part/bond ID interi; nessun puntatore di nodo nei dati persistenti.

## Struttura cartelle
- `scenes/`: `player.tscn`, `test_arena.tscn`, `ui/minimal_hud.tscn`.
- `data/items/`, `data/bonds/`: risorse editabili `.tres`.
- `src/core/`: `physics_layers.gd`, `id_pool.gd`, `input_bootstrap.gd`.
- `src/data/`: `item_data.gd` (`ItemData`, `PartRole`), `bond_def.gd` (`BondDef`).
- `src/player/`: `player_controller.gd`, `grab_controller.gd`, `grab_visuals.gd`, `chassis_mounts.gd`.
- `src/systems/`: `assembly_graph.gd`, `snap_solver.gd`, `wire_system.gd`, `physics_tick_manager.gd`, `quest_zone.gd`, `air_grid_math.gd`, `air_grid_3d.gd`.
- `src/ui/`: `minimal_hud.gd`.
- `src/world/`: `contraption_body.gd`, `part_unit.gd`, `part_marker.gd`, `bond_visuals.gd`, `world_registry.gd`, `test_arena.gd`.
- `tests/`: `test_core_pure.gd`, `test_systems_pure.gd` (test puri senza scena, lanciati da `check.bat`).

## Layer fisici (`PhysicsLayers`)
- Layer: `LAYER_WORLD=1` (mask 1), `LAYER_PLAYER=2` (2), `LAYER_PARTS=3` (4), `LAYER_FLUID=4` (8), `LAYER_SENSORS=5` (16).
- `PLAYER_MASK = MASK_WORLD | MASK_PARTS` = 5.
- `PART_MASK_SOLID = MASK_WORLD | MASK_PARTS | MASK_PLAYER | MASK_FLUID` = 15.
- `RAY_AIM_MASK = MASK_WORLD | MASK_PARTS` = 5.
- Jolt valuta la collisione in modo simmetrico: player su layer 2/mask 5, parti su layer 4/mask 15, mondo layer 1/mask 14, sensori layer 16/mask 4.

## Flusso batch `WorldRegistry`
- Le richieste (`request_merge`, `request_detach_part`, `request_break_bond`, `request_toggle_anchor`) sono accodate.
- `commit_topology_changes()` gira in `_physics_process` (priorita 10) o esplicitamente; mai dentro `_integrate_forces`.
- Il merge silenzia il donor (`layer/mask = 0`, `freeze = true`), unisce i grafi in `AssemblyGraph`, sposta le parti sul survivor e chiama `recompute_properties()`.
- Detach/rottura dividono per isole con `compute_islands()`; il corpo in uscita nasce al centro di massa dell'isola con velocita coerente.
- Mai mutare shape o nodi dentro `_integrate_forces` di `ContraptionBody`.

## Tick 8 Hz (`PhysicsTickManager`)
- Ogni tick raccoglie parti, posizioni e corpi.
- **Termica (2ª legge)**: rilassamento verso `ambient_temp_c`; sorgenti calde (`heat_output_w > 0` o `is_burning`) convergono verso `max(base_temp_c, 180C)` e scaldano solo pezzi piu freddi della sorgente, proporzionalmente al salto termico; convezione verticale (plume); conduzione lungo i legami con `conducts_heat`; accensione sopra `ignition_temp_c`; fusione colla a `melt_temp_c`.
- **Freddo attivo**: con `heat_output_w < 0` e `temperature_c < 10C` il ghiaccio converge a `base_temp_c` e raffredda solo pezzi piu caldi entro `2.4 m`, proporzionalmente al salto; mai sotto la sorgente.
- **Sensore termico**: `THERMAL_SWITCH` chiude/riapre con isteresi `5C` attorno a `trigger_temp_c` (default `55C`), prima del calcolo elettrico.
- **Elettrica BFS**: la batteria e sorgente; propagazione su fili `WireSystem`, legami con `conducts_electricity`, contatto fisico tra pezzi conduttivi (`electrical_conductivity >= 0.5`); `SWITCH` e `THERMAL_SWITCH` propagano solo se `is_switch_on`.
- **Ventole 20/70/135%**: spinta elettrica piena (100%), contributo termico proporzionale al plume se `plume >= 0.10`: `clamp(plume*0.45, 0.15, 0.45)` (almeno `0.25` se la cella ventola ha aria >= ambiente+20C), clamp 135%; falloff vento minimo 20%; forza a corpi e player lungo `-Z`.
- **Taratura termica**: `ice_slab` base `-32C` output `-220W`, `sled_ice` `-22C`/`-90W`, `brazier_fire` `250C`/`340W`; rigenerazione interna del ghiaccio `0.85*dt` verso `base_temp_c` finche `temperature_c < 10C` e non brucia.
- **Impatti**: `_step_impacts` mappa ogni legame con `maxf(last_impact_impulse)` e chiede `request_break_bond` oltre `max_linear_impulse`; poi azzera l'impulso su tutte le parti.
- `WireSystem.set_powered_parts()` colora i cavi e spezza fili oltre `max_wire_length`.

## Griglia Aria 3D sparsa
- `AirGridMath` (puro, zero nodi): `AirCell {temp_c, blocked_mask}` con 6 bit faccia (+X,-X,+Y,-Y,+Z,-Z); diffusione `0.48` aperta, `0.75` verso `+Y` se piu calda dell'ambiente, `0.035` bloccata; dispersione `0.08` aperta fino a `0.015` con 4-6 facce chiuse; rimozione celle inattive vicine all'ambiente; `asymptotic_step` senza overshoot.
- `AirGrid3D`: dizionario sparso `Dictionary[Vector3i, AirCell]`, max `180` celle, un solo `_ray_query`/`_ray_hit` Jolt per i 6 bit di ogni cella; inietta caldo/freddo a rate `3.2` (caldo verso `clamp(max(base_temp_c, 220C), ambient, 320C)`), advetta le ventole per 3 celle lungo `-Z`, scambia temperatura con le parti (rate `0.08`, ridotto a `0.12x` sulle sorgenti attive: `HEAT_SOURCE`, `is_burning`, o `heat_output_w < 0` con `temperature_c < 10C`); debug `[F3]` con pool di cubi unshaded (blu <14C, nascosti 14-27C, ambra/rosso >27C).

## Fluidi giocattolo (Slice 3B)
- Regola: nei serbatoi e tubi girano SOLO numeri; i globi Jolt `FluidBlob` esistono solo per versamenti/ribaltamenti (`max_blobs = 36`, riciclo del piu vecchio).
- `FluidDef` (`src/data/fluid_def.gd`): `fluid_id`, `display_name`, `density`, `is_flammable`, `conducts_electricity`, `color`, `base_temp_c`, `boil_temp_c`, `cooling_power`. Risorse in `data/fluids/`.
- `FluidGraphMath` (puro): `TankState {fluid, amount_l, capacity_l, temp_c, world_y}`; `transfer_pair(a, b, flow_rate, dt)` ugualia `head = world_y + (amount/capacity)*0.8`, rifiuta miscele tra fluidi diversi se entrambi > 0.05L, conserva il volume e fa media pesata della temperatura; ritorna il volume mosso (positivo A->B).
- `FluidBlob` (`RigidBody3D`, zero mesh): layer `MASK_FLUID`, mask `MASK_WORLD | MASK_PARTS | MASK_FLUID`, `contact_monitor`, `max_contacts_reported=4`, `get_radius()` da `volume_l`.
- `FluidRenderer` (`Node3D`, sostituibile): una sfera traslucida lucida per globo, colore del fluido, schiarimento vapore vicino a `boil_temp_c`, emissione arancio se `is_burning`.
- `FluidSystem` (`Node3D`): `tanks: Dictionary[int, TankState]` inizializzati dai pezzi `FLUID_TANK` (`default_fluid`, `tank_capacity_l`, pieni), tubi A->B con preview gialla e mesh ciano (acqua) / ambra (olio), `pour_from_tank`, versamento automatico se `up.dot(UP) < 0.42` ogni `0.38s`, reazioni a 8 Hz (acqua raffredda/spegne/evapora, olio si accende e brucia `4s`, rientro in serbatoio dopo `0.65s`, fusione a riposo, galleggiamento olio/acqua). Il calcolo del flusso nei tubi gira in `_physics_process`, la grafica in `_process`.
- `ItemData`: `PartRole.FLUID_TANK = 7`, `tank_capacity_l`, `default_fluid`. `PartUnit.set_fluid_visual(color, ratio, text)` aggiorna il cilindro interno e il suffisso di stato. `GrabController.ToolMode.PIPE` nel ciclo `Q`.
- Chiamata in `PhysicsTickManager._run_tick()` dopo termica e raccolta ventole attive, prima di `_step_impacts`.

## Telaio (`ChassisMounts`) e HUD
- 2 slot (`MountLeft`/`MountRight` su `VisualRig`), `[1]`/`[2]`: accetta 1 pezzo, massa `<= 25 kg`, non ancorato/bruciante/tenuto.
- Montato: `FREEZE_MODE_KINEMATIC`, `freeze = true`, layer/mask `0` (vivo per termica/elettrica/visuali, escluso da `QuestZone`); sync transform ogni frame fisico.
- Smontato: ripristina layer/mask, `freeze = false`, riposiziona davanti alla rana, `recompute_properties()`.
- La massa montata si somma a `carried` in `PlayerController`; HUD mostra `get_slots_summary()` e `[F3] Aria`.

## Regole AI
- Fare commit prima di ogni task Deepseek.
- Lanciare `check.bat` a fine modifica.
- Aggiornare `docs/TASKS.md` con stato e prossimi passi.
