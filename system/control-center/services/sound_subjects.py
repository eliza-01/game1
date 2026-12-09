"""Sound authoring reads the effective registered animation catalog, not a second registry."""

class SoundSubjects:
    def __init__(self, characters, animations, npcs, npc_animations):
        self.characters, self.animations = characters, animations
        self.npcs, self.npc_animations = npcs, npc_animations

    def entries(self):
        for character in self.characters.list():
            ident = character['id']
            snapshot = self.animations.snapshot(ident)
            clips = [r for r in snapshot['items'] if not r.get('overriddenByCommon')]
            clips += snapshot['inherited']
            if character.get('visual_mode') == 'assembly':
                model = (character.get('assembly_resolved') or {}).get('rig', {}).get('asset_id', '')
            else:
                model = character.get('model_asset_id', '')
            if clips:
                yield dict(slug='character__'+ident, subjectId=ident, subjectType='characters',
                           name=character.get('display_name') or ident, filePrefix=ident, modelAssetId=str(model or ''), clips=len(clips)), clips
        for npc in self.npcs.list():
            ident = npc['slug']
            clips = self.npc_animations.list_for_monster(ident)
            if clips:
                yield dict(slug='npc__'+ident, subjectId=ident, subjectType='npcs', name=npc.get('name_en') or ident,
                           filePrefix='npc_'+ident, modelAssetId=str(npc.get('model_asset_id') or ''), clips=len(clips)), clips
