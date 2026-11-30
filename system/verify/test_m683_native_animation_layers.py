"""M683 authoring/validation; native Studio pose acceptance remains open."""
from pathlib import Path
import sys
import shutil
import subprocess
import unittest

ROOT = Path(__file__).resolve().parents[2]
sys.path.insert(0, str(ROOT / 'system/tools'))
from native_layer_trial import catalog_profiles, upper_mask, published_clip, plugin_profiles, read_manifest


class NativeAnimationLayerTrial(unittest.TestCase):
    def test_live_catalog_candidates(self):
        rows = catalog_profiles()
        male = next(r for r in rows if r['identity'] == 'human_male' and r['attack']['clipId'] == 'human_male__weapon__1hs__attack__01' and r['locomotionSlot'] == 'run')
        gremlin = next(r for r in rows if r['identity'] == 'gremlin' and r['locomotionSlot'] == 'run')
        self.assertEqual((male['identity'], male['bridge']), ('human_male', 'spine_02'))
        self.assertEqual((gremlin['identity'], gremlin['bridge']), ('gremlin', 'spine.001'))
        self.assertEqual((male['sourceCarrier'], gremlin['sourceCarrier']), ('human_male_armature', 'metarig'))
        for profile in (male, gremlin):
            self.assertIn(profile['bridge'], profile['upper'])
            self.assertFalse(any('foot' in n.lower() for n in profile['upper']))
            self.assertTrue(any('hand' in n.lower() for n in profile['upper']))
            self.assertNotEqual(profile['run']['assetId'], profile['attack']['assetId'])

    def test_catalog_covers_registered_bindings_without_inventing_locomotion(self):
        from native_layer_batch import inventory
        rows = catalog_profiles()
        targets = inventory()['targets']
        self.assertEqual({(r['kind'], r['identity'], r['bindingId']) for r in rows},
                         {(r['kind'], r['identity'], r['bindingId']) for r in targets})
        self.assertEqual(len(rows), 34)
        missing = [r for r in rows if r.get('coverageBlock')]
        self.assertEqual({(r['identity'], r['weaponSet'], r['locomotionSlot']) for r in missing},
                         {('human_female', 'hands', 'walk'), ('human_male', '2hs', 'run'),
                          ('human_male', '2hs', 'walk'), ('human_male', 'dualswords', 'run'),
                          ('human_male', 'dualswords', 'walk')})
        self.assertTrue(all('run' not in r for r in missing))
        self.assertEqual({r['identity'] for r in rows}, {'human_male', 'human_female', 'gremlin', 'guard_01', 'guard_02', 'warsmith'})
        for row in rows:
            if row['identity'] == 'guard_02':
                self.assertTrue(row['run']['clipId'].startswith('npc__guard_01__'))
                self.assertEqual(row['runCarrier'], 'helmet_guard.armature')

    def test_catalog_gate_aggregates_all_cases_and_uses_runtime_npc_binding(self):
        adapter = (ROOT / 'system/studio-plugin/modules/StudioNativeLayerValidation.luau').read_text()
        trial = (ROOT / 'system/tools/native_animation_layers/StudioTrial.luau').read_text()
        for marker in ('NpcAnimationRigBinding', 'tracks.PublishedRows', 'equipment.weaponSet',
                       '#reports == #selected', 'row.bridgeCorrectionPass == true', 'row.actorParity.pass == true',
                       'request("verify", verified)'):
            self.assertIn(marker, adapter)
        self.assertIn('profile.kind == "character"', trial)
        self.assertIn('row.status = "MISSING_LOCOMOTION"', trial)

    def test_female_mask_uses_current_topology(self):
        female = next(a for a in read_manifest(ROOT, 'character-archetypes')['archetypes'] if a['id']=='human_female')
        parents, upper, bridge = upper_mask(female['skeleton']['bones'])
        self.assertIn(bridge, upper)
        self.assertNotIn(parents[bridge], upper)

    def test_reject_ambiguous_cycle_and_lower_branch(self):
        base = [dict(name='spine', parent=''), dict(name='spine.001', parent='spine'), dict(name='foot', parent='spine')]
        for bad in (base+[base[0]], [dict(name='spine',parent='spine')],
                    [dict(name='spine',parent='missing')],
                    base+[dict(name='foot2',parent='spine.001')]):
            with self.assertRaises(ValueError): upper_mask(bad)

    def test_unpublished_or_staged_revision_is_rejected(self):
        row=dict(id='attack', status='PUBLISHED', assetId='123', publishedSha256='old', sha256='new')
        with self.assertRaises(ValueError): published_clip({'clips':[row]}, 'attack')
        row['sha256']='old';row['status']='LOCAL_ONLY'
        with self.assertRaises(ValueError): published_clip({'clips':[row]}, 'attack')

    def test_compiler_tree_behavior(self):
        lua=shutil.which('texlua') or shutil.which('lua')
        if not lua: self.skipTest('Lua CLI unavailable')
        subprocess.run([lua, 'system/verify/native_layer_compiler_m683.lua'], cwd=ROOT, check=True, timeout=15)

    def test_plugin_is_edit_only_and_has_cleanup(self):
        trial = (ROOT / 'system/tools/native_animation_layers/StudioTrial.luau').read_text()
        adapter = (ROOT / 'system/studio-plugin/modules/StudioNativeLayerValidation.luau').read_text()
        for marker in ('RunService:IsStudio()', 'not RunService:IsRunning()', 'RegisterAnimationClip',
                       'folder:ClearAllChildren()', 'folder:Destroy()', 'localChannelsPass', 'bridgeWorld', 'legWorld', 'track.Length', 'StepAnimations'):
            self.assertIn(marker, trial)
        self.assertIn('Preview.LoadSequence', adapter)
        self.assertIn('migrationApproved = false', (ROOT / 'system/studio-plugin/modules/StudioCommonLowerTrial.luau').read_text())
        self.assertNotIn('FireServer(', trial + adapter)
        self.assertNotIn('NativeLayerProfiles', (ROOT / 'system/studio-plugin/plugin.project.json').read_text())
        self.assertIn('pcall(request, "claim", {workerProtocol = WORKER_PROTOCOL})', adapter)

    def test_native_trial_uses_verified_live_root_and_independent_bridge_curve(self):
        trial = (ROOT / 'system/tools/native_animation_layers/StudioTrial.luau').read_text()
        self.assertIn('local bones, liveParents = verifiedBones(rig, profile)', trial)
        self.assertIn('Compiler.UpperBody(attack, liveParents, upper', trial)
        self.assertIn('profile.sourceCarrier, false)', trial)
        self.assertIn('bridgeCurveSamples', trial)
        self.assertIn('correctedBridgePositionStuds', trial)
        self.assertIn('correctedLegDegrees', trial)
        self.assertIn('bridgeCorrectionPass', trial)
        self.assertIn('curve[index + 1]:Lerp', trial)
        self.assertIn('0.137, 0.463, 0.817', trial)
        self.assertLess(trial.index('bump(report, "upper"'), trial.index('correctBridge(attackPhase)'))


    def test_mnpc_native_lower_overlay_uses_real_policy_and_reference(self):
        trial = (ROOT / 'system/tools/native_animation_layers/StudioActorTrial.luau').read_text()
        adapter = (ROOT / 'system/studio-plugin/modules/StudioNativeLayerValidation.luau').read_text()
        project = (ROOT / 'system/studio-plugin/plugin.project.json').read_text()
        for marker in ('ResolveLowerBodyPaths(visual)', 'ResolveIndependentLowerBodyRoots(visual, paths)',
                       'Compiler.UpperBody(ctx.run', 'Enum.AnimationPriority.Action3', 'AlignToMovement',
                       'Game1RuntimeAnimationRoot', '{0, 90, 180}', '{0.5, 1}', 'report.samples == #basePhases * 18',
                       'report.localDegrees <= 0.5', 'report.worldDegrees <= 0.5'):
            self.assertIn(marker, trial)
        self.assertIn('ActorLowerBodyPose', adapter)
        self.assertIn('row.actorParity.pass == true', adapter)
        self.assertIn('migrationApproved = false', (ROOT / 'system/studio-plugin/modules/StudioCommonLowerTrial.luau').read_text())
        self.assertIn('StudioActorTrial.luau', project)
        self.assertNotIn('Instance.new("Animator")', trial)

    def test_batch_clip_cache_ownership(self):
        lua = shutil.which('texlua') or shutil.which('lua')
        if not lua: self.skipTest('Lua CLI unavailable')
        subprocess.run([lua, 'system/verify/native_layer_clip_cache_m685a.lua'], cwd=ROOT, check=True, timeout=15)

    def test_provider_results_are_borrowed_and_cases_use_owned_copies(self):
        preview = (ROOT / 'system/studio-plugin/modules/StudioTimelinePreview.luau').read_text()
        loader = preview.split('local function loadTimelineSequence(', 1)[1].split('local function timelineSequenceDuration(', 1)[0]
        self.assertIn('return assert(clip:Clone()', loader)
        self.assertNotIn('clip:Destroy()', loader)
        adapter = (ROOT / 'system/studio-plugin/modules/StudioNativeLayerValidation.luau').read_text()
        self.assertIn('return cache:Copy(assetId)', adapter)
        self.assertIn('cache:Destroy()', adapter)
        self.assertIn('local cache = newCache()', adapter)
        self.assertIn('ClipSessionCache.lua', (ROOT / 'system/studio-plugin/plugin.project.json').read_text())
        trial = (ROOT / 'system/tools/native_animation_layers/StudioTrial.luau').read_text()
        self.assertIn('detached roots=', trial)
        self.assertIn('error(topologyError', trial)

    def test_player_bridge_curve_is_independently_validated_and_adaptive(self):
        trial = (ROOT / 'system/tools/native_animation_layers/StudioTrial.luau').read_text()
        for marker in ('bridgeCurveTrials', 'bridgeCurveValidationPhases', '{60, 120, 240, 480}',
                       'errors.rotationDegrees <= 0.1', 'report.bridgeCurvePass and report.correctedBridgeDegrees <= 0.5',
                       'references[phase], interpolateBridge(phase)', 'correctedBridgePositionStuds',
                       'correctedLegDegrees'):
            self.assertIn(marker, trial)
        self.assertNotIn('tracks.full.Length * 60)', trial)

    def test_face_topology_diagnostic_copy_and_fail_closed_gate(self):
        lua = shutil.which('texlua') or shutil.which('lua')
        if not lua: self.skipTest('Lua CLI unavailable')
        subprocess.run([lua, 'system/verify/native_layer_face_topology_m685b.lua'], cwd=ROOT, check=True, timeout=15)
        trial = (ROOT / 'system/tools/native_animation_layers/StudioTrial.luau').read_text()
        for marker in ('FaceTrial.IsKnownSource(profile)', 'FaceTrial.Normalize(attack, liveParents)',
                       'sample({"full"}, 0, phase)', 'sample({"normalized"}, 0, phase)',
                       'if normalizedAttack then "BLOCKED"', 'normalizedAttack:Destroy()'):
            self.assertIn(marker, trial)
        self.assertIn('artifact.role ~= "source_repair"', (ROOT / 'system/studio-plugin/modules/StudioNativeLayerValidation.luau').read_text())

    def test_publication_draft_ownership_and_fail_closed(self):
        lua = shutil.which('texlua') or shutil.which('lua')
        if not lua: self.skipTest('Lua CLI unavailable')
        subprocess.run([lua, 'system/verify/native_layer_publication_draft_m686.lua'], cwd=ROOT, check=True, timeout=15)

    def test_publication_draft_uses_validated_clips_not_recompiled_assets(self):
        trial = (ROOT / 'system/tools/native_animation_layers/StudioTrial.luau').read_text()
        adapter = (ROOT / 'system/studio-plugin/modules/StudioNativeLayerValidation.luau').read_text()
        actor = (ROOT / 'system/tools/native_animation_layers/StudioActorTrial.luau').read_text()
        self.assertIn('stageCandidate(profile, report, actorArtifact)', trial)
        self.assertIn('sequence = masked', trial)
        self.assertIn('sequence = normalizedAttack', trial)
        self.assertIn('sequence = derived', actor)
        self.assertIn('oneArtifact(draft)', adapter)
        self.assertIn('draft:Destroy()', adapter)
        self.assertIn('request("publish", payload)', adapter)
        self.assertIn('StudioPublicationDraft.lua', (ROOT / 'system/studio-plugin/plugin.project.json').read_text())

    def test_mnpc_travel_reference_and_curve_are_separate_gates(self):
        trial = (ROOT / 'system/tools/native_animation_layers/StudioActorTrial.luau').read_text()
        for marker in ('{60, 120, 240, 480}', 'curveValidationPhases', 'curveTrials',
                       'errors.rotationDegrees <= 0.1', 'report.curvePass', '"withoutTravel"',
                       '"travelEffect"', 'report.travelEffectDegrees > 1', '"exactWorld"',
                       'report.exactWorldDegrees <= 0.5', 'return interpolate(path, basePhase)'):
            self.assertIn(marker, trial)
        self.assertLess(trial.index('"uncorrectedWorld", beforeWorld'), trial.index('"withoutTravel", expected'))
        self.assertEqual(trial.count('ctx.policy.LowerBody.AlignToMovement('), 1)


if __name__ == '__main__': unittest.main()
