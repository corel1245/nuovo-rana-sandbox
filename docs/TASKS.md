# Task `rana-sandbox-2°`

## [DONE] Slice 1
- Rana (`PlayerController`) con salto carico, coyote time, rimbalzo su gomma.
- Presa PD (`GrabController`), massa trasportata, reazione Newton in volo.
- Snap magnetico e libero (`SnapSolver`), merge/detach con split per isole (`AssemblyGraph`, `WorldRegistry`).
- Attrito e rimbalzo per-contatto in `ContraptionBody` (impulso singolo per frame).
- Scena `player.tscn`, `test_arena.tscn`, HUD `.tscn`, oggetti e legami in `.tres` editabili.

## [DONE] Slice 2A
- `PhysicsTickManager` a 8 Hz per termica ed elettrica.
- `WireSystem` con modalita Cavo A->B, preview e rimozione cavi.
- Braciere (HEAT_SOURCE), Batteria 12V, Interruttore, Ventola 20/70/135%.
- `QuestZone` Black-Box (Carico Fragile nell'area verde) con stato live in HUD.
- Nuove risorse `.tres`: `brazier_fire`, `battery`, `power_switch`, `fan_unit`, `cargo_crate`.

## [DONE] Slice 2B
1. Rottura colla per urto reale: `_step_impacts` legge `last_impact_impulse` e usa `collect_failed_bonds_for_impulse`; `glue.tres` a `175.0`, chiodo resta `750.0`.
2. Ghiaccio che raffredda attivamente: `ice_slab` e `sled_ice` con `heat_output_w` negativo.
3. Sensore Termico (`THERMAL_SWITCH`, `trigger_temp_c=55C`, isteresi `5C`): chiude il circuito elettrico nel BFS; colore/status dedicati; marker in arena.
4. Indicatori visivi sui giunti (`BondVisuals`): colla che vira a rosso-arancio con pulsazione vicino alla fusione, chiodo ambra fisso.

## [DONE] Slice 3A
- **2ª legge termica**: sorgenti fredde convergono a `base_temp_c` e raffreddano solo chi e piu caldo; sorgenti calde convergono a `max(base_temp_c, 180C)` e scaldano solo chi e piu freddo, in modo asintotico.
- **`AirGridMath`** puro: celle sparse `Dictionary[Vector3i, AirCell]`, 6 bit `blocked_mask` (+X,-X,+Y,-Y,+Z,-Z), diffusione 0.48/0.75 (aria calda verso l'alto)/0.035 (faccia chiusa), dispersione 0.015-0.08, `asymptotic_step` senza overshoot.
- **`AirGrid3D`**: iniezione caldo/freddo, advettazione ventole 3 celle lungo `-Z`, scambio con le parti (rate 0.08), raycast Jolt riusato per i muri, `max_active_cells=180`, debug `[F3]` con pool di cubi traslucidi.
- **`ChassisMounts`**: slot `[1]`/`[2]` sul telaio (`MountLeft`/`MountRight`), corpo kinematico vivo con layer/mask 0, massa montata nel peso della rana, HUD con stato slot.
- **`tests/test_systems_pure.gd`**: 3 test puri in `check.bat`.

## [DONE] Slice 3B
- **Taratura termica**: `ice_slab` -32C / -220W, `sled_ice` -22C / -90W, `brazier_fire` 250C / 340W; iniezione aria 3.2 (caldo verso `max(base, 220C)` clamp 320C); scambio aria->parte ridotto a `0.12x` sulle sorgenti attive; spinta termica ventola proporzionale al plume (`clamp(plume*0.45, 0.15, 0.45)`, minimo 0.25 con aria calda in cella); rigenerazione ghiaccio `0.85*dt`.
- **`FluidDef`** (`src/data/fluid_def.gd`) + `data/fluids/water.tres` (`Acqua`, densita 1.0, conducibile, cooling 1.6) e `oil.tres` (`Olio`, densita 0.8, infiammabile, cooling 0.35).
- **`FluidGraphMath`** puro: `TankState` + `transfer_pair` con carico `world_y + ratio*0.8`, rifiuto miscele, volume conservato, media pesata temperatura.
- **`FluidBlob`** (`RigidBody3D` senza mesh, layer/mask fluido, `max_contacts_reported=4`) e **`FluidRenderer`** separato e sostituibile (mesh sfera traslucida, bagliore vapore, emissione arancio se in fiamme).
- **`FluidSystem`**: serbatoi `FLUID_TANK` (`water_tank` 12L, `oil_tank` 10L), tubi A->B (preview gialla, mesh ciano/ambra), versamento manuale e automatico oltre 65 gradi ogni 0.38s, `max_blobs=36`, reazioni 8 Hz (acqua raffredda/spegne/evapora, olio brucia 4s, rientro in serbatoio, fusione a riposo, galleggiamento olio/acqua).
- **`GrabController`**: `ToolMode.PIPE` nel ciclo `Q` (`PINZA -> CHIODO -> CAVO -> TUBO`), `[Sx/E]` collega A->B, `[Dx/F]` toglie tubi o versa; in `GRAB` a mani vuote `[Dx/F]` versa.
- **`PartUnit`**: cursore cilindrico interno colorato per livello e `get_status_suffix()` tipo `Acqua 9/12L`.
- **Test puri**: `transfer_pair` (conservazione, drenaggio, niente miscele, media termica, limiti) e ghiaccio -32C senza sotto-shoot.

## [NEXT] Miglioramento resa fluidi (priorita 1)
- I globi `FluidBlob` rotolano come biglie: scegliere e applicare l'opzione (1) gocce viscose + coesione + squash/stretch, (2) gocce in volo + pozzanghere piatte a terra (consigliata 1+2), (3) Metaball/screen-space shader solo in `FluidRenderer`, (4) SPH compute (sconsigliata).
- Nessuna modifica a `physics_layers.gd`, `assembly_graph.gd`, `snap_solver.gd`, `contraption_body.gd`, `player_controller.gd`, `world_registry.gd`.

## [NEXT] Mini-prova integrata *Andata != Ritorno* + rifinitura gameplay
- Mini-prova integrata end-to-end *Andata != Ritorno* (colla, ghiaccio, ventola, serbatoi/tubi) prima di Slice 4, dopo il fix resa fluidi.
- Rifinitura gameplay (controlli, prompt, tempi) prima di Slice 4.
- Poi: Corde e Zaino RE4 senza adiacenze, Regioni Anomale, Strutture Rinnovabili, Caos leggibile.

## [LATER] Slice 4+
- Regioni Normali/Anomale.
- Strutture Rinnovabili.
- Caos leggibile/preannunciato.
- Eventuale Co-op host-authoritative V2.
