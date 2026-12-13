# M813 · Detailed Sound Mixer

Sounds → Mixer. Main buses: Master, Music, Ambience, Combat, Characters, Objects, Interface. Event trims 0–100%:

- Movement: Footsteps, Jump, Landing, Swimming, Water enter/exit.
- Combat: Weapon swings/attacks, Projectile release, Impacts/gathering, Damage, Equip animation, Weapon switch.
- Actors: Idle, Combat idle, Aggro, Spawn, Voice, Death, Fall.
- Environment: Wind, Dawn, Nightfall, Random ambience. Continuous zone ambience uses Ambience, music uses Music.

Event keys come from canonical sound events; Random ambience uses `random` internally. No inference from filenames. Same event trim applies across original buses, even if a gameplay cue and an animation marker of the same event use different original buses. For example, hit controls confirmed melee/arrow/gathering contacts and authored hit cues. The Sound.Volume still contains original asset/binding/zone gain. Native group volume = Master × original bus × event trim (unity for unmapped/missing event). The 3D rolloff is unchanged. For example Master 100%, Characters 100%, Footsteps 30% → 30% of authored step volume. Combat 70% × Impacts 50% → 35% of authored hit volume for combat contacts. No gain applied twice. Bus and event changes update existing local groups only when settings change.

## Migration / authoring

`assets/manifests/sound-mixer.json` is the canonical user configuration. Schema 1 still loads all seven saved gains exactly, new event gains are 100%. Schema 2 with all 30 gains is saved only by the existing Save mix / revision contract. Project install must export `SoundMixerData` using `SoundMixer(root, lock).export()` before verify.py; generated file intentionally omitted from the patch to avoid overwriting user gains. Existing WAV, binding, impact profiles and permissions unchanged. Reset and Reload preserve their old semantics. Studio/Library resource preview remains independent. Settings apply to a new Studio Play / rebuilt published Runtime, not live authoring edits in an already running game.

## Runtime

One existing SpatialSoundPool; Mixer.Group(bus,event) lazily caches native SoundGroup by bus/event combination. Pool takes event from the cue, or explicit mixEvent for old event-only producers (monster server cues, wind/dawn/nightfall, random zone ambience). This routing parameter does not alter event timing, preload or priority. Existing root bus membership preserved; no new Sound objects, remote, scheduler or per-frame updates. Playback cap remains 24+6+2. No gain changes affect combat or gathering gameplay.

## Tests / acceptance

Run test_m813_event_mixer.py and test_m796_sound_engine.py; existing Chromium fixture checks saving independent Step/Hit values, actual Lua doubles check independent native group products, cross-bus event trim, reused voices, explicit event routing and pool cap. Legacy non-unity gains, migration, validation and CAS tested. Native Studio: set Characters=100%, Combat=100%, Master=100%, Footsteps=0%, attacks=100%, impacts=100%, Save and fresh Play; walking silent, attacks and successful tree hits unchanged. Set Footsteps=100% and Impacts=0%; swings remain audible, tree impact and other confirmed contacts silent. Repeat for Weapon switch, Water enter/exit, Death. Restore desired mix. Native Studio and Published DEV not executed here.
