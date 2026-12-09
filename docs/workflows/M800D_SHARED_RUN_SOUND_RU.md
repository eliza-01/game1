# M800d · Shared character Run sound timeline

## Scope and evidence

Ordinary player locomotion still selects an equipped-weapon full-body run through AnimationResolver.ResolveLocomotion. Native combat Lower uses a single canonical lower source per rig. In the 09.12 dump, NativePlayerLowerRegistry has human_male/human_female run sources from 1hs; registered base consumers are 1hs, hands and bow for both. Male base durations are 1.6667 s, female 1hs 1.6667 s and female bow/hands 2.0833 s. Native Lower parity proves the common combat leg layer, not equivalence of all ordinary full-body leg contact phases. The authoring simplification uses the owner's intended shared leg cycle and normalized phase, with Studio contact acceptance still required for every consumer.

## Authoring and runtime

- Sounds → Animations → Characters: one `Run · shared lower (1hs / bow / hands)` per character when current NativePlayerLowerRegistry identifies the published source and consumers. Male and female timelines remain independent. Open Studio uses the registered 1hs source clip and normal preview path. Actual asset IDs and weapon list come from the existing registry, not hardcoded in audio.
- Unverified/new published run clips remain independently editable; no guessing a weapon phase. Missing/incompatible or malformed Native Layers registry leaves ordinary sound authoring available. No change to NPCs, Monsters, walk, attack or other bindings.
- Source and aliases share a single marker array in SoundCueData; `runAliases` maps verified consumer asset IDs (and the native Lower asset ID) to the canonical row. ActorSoundController resolves the row from the actual selected track, uses actual TimePosition/Length and Speed. No new Animator, animation, clock, raycast, scheduler or Sound instances. Canonical row is warmed once; M799b immediate own-step playback stays intact.
- Source changes still require timeline review. Existing NativeLayerCatalog projection runs before/alongside sound export; successful native-layer verification refreshes the sound export, and ordinary animation mutations continue to trigger export.

## Existing authored timelines

If the canonical timeline exists, retain it. If only a current alias was authored, its normalized markers are projected onto the canonical source, retaining cue data, with canonical duration and identity. The authoring manifest is not rewritten on install/export/read. Semantically equivalent prior timelines consolidate on Save; different or stale ones keep their old runtime behavior until explicit confirmation of the canonical Run Save. Confirmation deletes only the displaced Run entries of the selected character. No material profile or WAV is changed. The material bank consolidation discussed separately is not part of this patch.

## Acceptance

Automatic: shared rows/API/browser, independent male/female phase, one runtime array with ID aliases, existing binding migration and confirmation, no loss when native proof unavailable, native handoff/reverse/phase/step pool regressions. Native Studio and published Runtime remain NOT_RUN. Verify male and female unarmed, 1hs and bow: run slowly/quickly, attack while moving, switch weapon while running, and observe actual foot contact. In particular female bow/hands source clips have different durations: normalized mapping is valid only if contact phases match the shared source. If actual leg phases differ, do not claim parity; review source animation or phase mapping before further audio work.
