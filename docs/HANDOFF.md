# HANDOFF `rana-sandbox-2°` (Slice 3B chiusa)

## Engine e regole
- Godot 4.8, Forward+, D3D12, Jolt Physics. GDScript strict (`untyped_declaration=2`, `unsafe_*=1`).
- Opzione B Co-op-friendly: ID interi stabili (`IdPool`) + azioni discrete; zero netcode attivo ora.
- 1ª persona regina (`[V]` 3ª opzionale). Tutto editabile in `.tscn`/`.tres`.
- Logica separata da visuals/UI (`FluidRenderer`, `GrabVisuals`, `BondVisuals`, `minimal_hud`).
- Workflow: Architetto + Deepseek (Balanced/Powerful) + `check.bat`; commit prima di ogni task.
- Non toccare senza motivo: `physics_layers.gd`, `assembly_graph.gd`, `snap_solver.gd`, `contraption_body.gd`, `player_controller.gd`, `world_registry.gd`.

## Slice completate
- **Slice 1**: `PhysicsLayers`, `IdPool`, `ItemData`, `BondDef`, `AssemblyGraph` + `SnapSolver` (puri + test headless), `PartUnit`, `ContraptionBody` (attrito coulombiano per-contatto, gomma morbida a impulso singolo con `_prev_lin_vel`, `_step_off_grace`, `continuous_cd=true`), `WorldRegistry` (batch `commit_topology_changes()`), `scenes/player.tscn` (`PlayerController`, `GrabController` PD + 3ª legge 1:1 in volo + conservazione quantità di moto), `GrabVisuals`, `scenes/test_arena.tscn`, `PartMarker` `@tool`, `minimal_hud.tscn`.
- **Slice 2A/2B**: `PhysicsTickManager` (8 Hz), `WireSystem` A->B, Chiodi conduttivi vs Colla isolante, contatto ferro, Interruttore, `THERMAL_SWITCH` (isteresi 55C), Ventola (20/70/135%, spinta termica proporzionale + vento 60 Hz), rottura colla agli urti (`175 N*s`) e calore (`85C`), `BondVisuals`, ghiaccio asintotico (`-32C`), `QuestZone` Black-Box.
- **Slice 3A**: `AirGridMath` puro (spawn celle vicine, diffusione CFL-stabile) + `AirGrid3D` sparsa (occlusione muri, advection ventole 4 celle caldo/freddo, campionamento 7 punti, debug `[F3]`), `ChassisMounts` (`[1]`/`[2]` sul telaio con peso reale).
- **Slice 3B**: `FluidDef` (`water.tres`, `oil.tres`), `FluidGraphMath` (`TankState`, `transfer_pair`), `FluidBlob` (cap 36), `FluidRenderer`, `FluidSystem` (`ToolMode.PIPE` su `Q`, versamento da inclinazione `>65°` o `Dx/F`, reazioni acqua/fuoco/olio/evaporazione, fusione a riposo, galleggiamento, rientro in serbatoio).

## Controlli attuali
`WASD`, `Spazio`, `V`, `Q` (PINZA/CHIODO/CAVO/TUBO), `Sx/E`, `Dx/F`, `R`/`Shift+R`/`Alt`, `T`, `B`, `G`, `1`/`2`, `F3`, `Esc`.

## Problemi aperti / decisioni pendenti
1. **Fluidi**: i globi `FluidBlob` rotolano come biglie. Opzioni discusse:
   - (1) gocce viscose + coesione + squash/stretch;
   - (2) gocce in volo + pozzanghere piatte a terra (**consigliata 1+2**);
   - (3) Metaball/screen-space shader solo in `FluidRenderer`;
   - (4) SPH compute (sconsigliata).
2. **Invarianti da NON rompere**:
   - `PART_MASK_SOLID` include `MASK_PLAYER` (caduta in testa sicura) con `_step_off_grace` mentre si cammina sopra un blocco;
   - mutazioni topologiche solo in batch, fuori da `_integrate_forces`;
   - 2ª legge asintotica in termica e aria (mai oltre la sorgente);
   - sorgenti termiche con scambio aria->oggetto ridotto (`0.12x`);
   - fluidi: numeri puri in serbatoi/tubi, globi Jolt solo per versamenti (`max_blobs = 36`).
3. **Prossimi passi**: migliorare la resa dei fluidi (opzione scelta dall'utente), poi costruire 1 mini-sfida integrata `Andata != Ritorno` prima di aggiungere Corde, Zaino RE4 senza adiacenze, Regioni Anomale, Strutture Rinnovabili e Caos leggibile.

## File di verifica
- `check.bat` (import, `test_core_pure.gd`, `test_systems_pure.gd`, chiusura headless).
- `tests/test_core_pure.gd`, `tests/test_systems_pure.gd`.
- Comando (Git Bash): `export GODOT_BIN='D:\Download\Godot_v4.8-stable_win64.exe\Godot_v4.8-stable_win64_console.exe'; cmd //c "call .\check.bat"`.
- Smoke arena: `Godot_v4.8-stable_win64_console.exe --headless --path . res://scenes/test_arena.tscn --quit-after 80`.

## Riferimenti
- `docs/ARCHITECTURE.md` (dettaglio sistemi), `docs/TASKS.md` (stato e prossimi task).
- Remote: `https://github.com/corel1245/nuovo-rana-sandbox` (branch `main`).
