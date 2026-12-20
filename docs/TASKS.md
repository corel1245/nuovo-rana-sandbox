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
2. Ghiaccio che raffredda attivamente: `ice_slab` e `sled_ice` con `heat_output_w` negativo, mantenimento verso `-22C` e raffreddamento entro `2.4 m`.
3. Sensore Termico (`THERMAL_SWITCH`, `trigger_temp_c=55C`, isteresi `5C`): chiude il circuito elettrico nel BFS; colore/status dedicati; marker in arena.
4. Indicatori visivi sui giunti (`BondVisuals`): sfera a meta tra le parti, colla che vira a rosso-arancio con pulsazione vicino alla fusione, chiodo ambrato fisso.

## [NEXT] Slice 2C (rifinitura)
- Differentiare meglio al tatto le due gomme nei `.tres` dopo il test.
- Eventuali ritocchi a soglie urto/fusione e feedback HUD.

## [LATER] Slice 3+
- `AirGrid3D` sparsa.
- Fluidi numerici nei tubi + globi `FluidBlob` solo per sversamenti.
- Corde.
- Agganci telaio + Zaino RE4 senza adiacenze.
- Regioni Normali/Anomale.
- Strutture Rinnovabili.
- Caos leggibile/preannunciato.
- Eventuale Co-op host-authoritative V2.
