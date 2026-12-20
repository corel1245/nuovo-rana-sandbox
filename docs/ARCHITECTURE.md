# Architettura `rana-sandbox-2°`

## Regole non negoziabili
- **Jolt unica verita fisica**: nessuna simulazione parallela in GDScript; la fisica decide posizioni e contatti.
- **Tipizzazione statica strict** (`untyped_declaration=2`, `unsafe_*=1`): ogni var, parametro, ritorno e `for` ha un tipo esplicito.
- **Logica != visuals/UI**: simulazione in `src/world` e `src/systems`; mesh, materiali e HUD separati e non influenzano lo stato.
- **Data-driven `.tres`**: oggetti in `data/items/*.tres` (`ItemData`), legami in `data/bonds/*.tres` (`BondDef`), scena in `.tscn`.
- **Tick 8 Hz**: termica ed elettrica girano a `tick_hz = 8.0` in `PhysicsTickManager`, non a 60 Hz.
- **ID interi stabili (Opzione B, Co-op-friendly)**: `IdPool` assegna body/part/bond ID interi; nessun puntatore di nodo nei dati persistenti.

## Struttura cartelle
- `scenes/`: `player.tscn`, `test_arena.tscn`, `ui/minimal_hud.tscn`.
- `data/items/`, `data/bonds/`: risorse editabili `.tres`.
- `src/core/`: `physics_layers.gd`, `id_pool.gd`, `input_bootstrap.gd`.
- `src/data/`: `item_data.gd` (`ItemData`, `PartRole`), `bond_def.gd` (`BondDef`).
- `src/player/`: `player_controller.gd`, `grab_controller.gd`, `grab_visuals.gd`.
- `src/systems/`: `assembly_graph.gd`, `snap_solver.gd`, `wire_system.gd`, `physics_tick_manager.gd`, `quest_zone.gd`.
- `src/ui/`: `minimal_hud.gd`.
- `src/world/`: `contraption_body.gd`, `part_unit.gd`, `part_marker.gd`, `bond_visuals.gd`, `world_registry.gd`, `test_arena.gd`.
- `tests/`: `test_core_pure.gd` (test puri senza scena).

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
- **Termica**: rilassamento verso `ambient_temp_c`, calore da `heat_output_w`/oggetti in fiamme con falloff e convezione verticale (plume), conduzione lungo i legami con `conducts_heat`; accensione sopra `ignition_temp_c`; fusione colla sotto `melt_temp_c` via `collect_failed_bonds_for_temp`.
- **Freddo attivo**: con `heat_output_w < 0` e `temperature_c < 10C` il ghiaccio si mantiene verso `-22C` e raffredda gli altri pezzi entro `2.4 m`; sopra `+10C` si ferma.
- **Sensore termico**: `THERMAL_SWITCH` chiude/riapre con isteresi `5C` attorno a `trigger_temp_c` (default `55C`), prima del calcolo elettrico.
- **Elettrica BFS**: la batteria e sorgente; propagazione su fili `WireSystem`, legami con `conducts_electricity`, contatto fisico tra pezzi conduttivi (`electrical_conductivity >= 0.5`); `SWITCH` e `THERMAL_SWITCH` propagano solo se `is_switch_on`.
- **Ventole 20/70/135%**: spinta elettrica piena (100%), contributo termico da plume (+35%, fino a clamp 135%), falloff vento minimo 20%; applica forza a corpi e player nella direzione `-Z` della ventola.
- **Impatti**: `_step_impacts` mappa ogni legame con `maxf(last_impact_impulse)` delle parti e chiede `request_break_bond` oltre `max_linear_impulse`; poi azzera l'impulso su tutte le parti.
- `WireSystem.set_powered_parts()` colora i cavi e spezza fili oltre `max_wire_length`.

## Visuals diegetici (`BondVisuals`)
- Solo lettura di registry/grafo/temperature: nessuna logica simulativa.
- Sfere a meta tra le parti; per la colla (`melt_temp_c > 0`) il colore vira da `preview_color` a rosso-arancio con pulsazione sopra il 50% verso la fusione; chiodi ambra fissi.

## Quest Black-Box (`QuestZone`)
- `Area3D` su layer sensori; valuta ogni 0,25 s i corpi in overlap.
- Conta parti con `part_role == CARGO` non in fiamme e sotto `max_allowed_temp_c`; completa a `required_count` e aggiorna `status_text` (letto dall'HUD).

## Regole AI
- Fare commit prima di ogni task Deepseek.
- Lanciare `check.bat` a fine modifica.
- Aggiornare `docs/TASKS.md` con stato e prossimi passi.
