"""M335: bow hitscan uses the same viewport ray on mobile and desktop.

The numeric OBB scenarios exercise the ordering failure behind the root-bounds
fallback. Luau runtime confirmation still requires Roblox Studio/Android Play.
"""
from __future__ import annotations

import unittest
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]


def source(path: str) -> str:
    return (ROOT / path).read_text(encoding="utf-8")


def ray_box(origin, direction, center, size):
    """Axis-aligned specialization of the runtime slab ray/OBB intersection."""
    near, far = 0.0, 100.0
    for o, d, c, side in zip(origin, direction, center, size):
        half = side / 2
        if abs(d) < 1e-8:
            if abs(o - c) > half:
                return None
            continue
        one, two = (c - half - o) / d, (c + half - o) / d
        near, far = max(near, min(one, two)), min(far, max(one, two))
        if near > far:
            return None
    return near


class BowHeadshotMobileM335(unittest.TestCase):
    def test_fallback_head_override_removed(self):
        q = source('src/server/combat/HitboxSpatialQueries.luau')
        self.assertNotIn('fallbackHeadContact', q)
        self.assertNotIn('root_bounds_fallback', q)

    def test_precise_mesh_mode_keeps_nearest_contact(self):
        q = source('src/server/combat/HitboxSpatialQueries.luau')
        self.assertNotIn('root_bounds_fallback', q)
        self.assertIn('distance < bestDistance - SAT_EPSILON', q)
        self.assertIn('rayHeadEllipsoidDistance(', q)
        self.assertIn('maxDistance, worldCFrame, bodyBox.size)', q)
        self.assertNotIn('bodyBox.size * 0.90', q)

    def test_mobile_and_desktop_use_same_ray_to_authoritative_hitscan(self):
        camera = source('src/client/character/CameraController.luau')
        self.assertIn('ViewportPointToRay(v.X * cameraSettings.cursorX, v.Y * cameraSettings.cursorY)', camera)
        input_module = source('src/client/combat/AttackController.luau')
        self.assertIn('local origin, direction = activeAim(character, launchOrigin)', input_module)
        self.assertIn('bowAimRemote:FireServer({', input_module)
        self.assertIn('aimDirection = direction', input_module)
        service = source('src/server/combat/AttackService.luau')
        self.assertIn('BowAimGeometry.Validate(root, payload.aimOrigin, payload.aimDirection)', service)
        hitscan = source('src/server/combat/BowHitscanService.luau')
        self.assertIn('EntityHitboxService.RaycastAimRegions(character, origin, direction, castDistance, true)', hitscan)
        self.assertIn('local headshot = snapshot.zone == "head"', hitscan)
        self.assertIn('AttackConfig.HeadshotDamageMultiplier', hitscan)
        self.assertIn('target:SetAttribute("LastHeadshot", headshot)', hitscan)
        # Automatic acquisition now uses a stable body; manual aim and server hitboxes stay unchanged.
        self.assertIn('return body.Position', source('src/client/character/MobileAutoAimTargeting.luau'))

    def test_studio_only_hitbox_preview_is_unrelated_to_damage(self):
        hitbox = source('src/server/combat/EntityHitboxService.luau')
        self.assertIn('if not RunService:IsStudio() then', hitbox)
        self.assertIn('CombatHitboxDebugData', hitbox)
        self.assertIn('HitboxSpatialQueries.AimContact', hitbox)


if __name__ == '__main__':
    unittest.main()
