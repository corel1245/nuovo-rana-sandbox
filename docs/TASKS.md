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

## [NEXT] Slice 3B
- Fluidi numerici in tubi/serbatoi + globi `FluidBlob` macroscopici per sversamenti.
- Corde.
- Zaino RE4 senza adiacenze.

## [LATER] Slice 4+
- Regioni Normali/Anomale.
- Strutture Rinnovabili.
- Caos leggibile/preannunciato.
- Eventuale Co-op host-authoritative V2.
