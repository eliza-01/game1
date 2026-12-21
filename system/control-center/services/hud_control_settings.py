"""Canonical sparse frame/icon settings and authoring metadata for live HUD controls."""

MIN_FRAME_PX = 16
MIN_ICON_PCT = 20
MAX_ICON_PCT = 150
MAX_OFFSET_PX = 300

# Only buttons consumed by the device HUD. A baked rim cannot be toggled.
def _launchers(limit, journal_limit):
    return {
        'Coins': ('Gold', limit, True, 61),
        'Settings': ('Settings', limit, True, 61),
        'InventoryToggle': ('Inventory', limit, False, 100),
        'QuestToggle': ('Quest journal', journal_limit, False, 100),
    }


HUD_CONTROL_ROWS = {
    'desktop': {
        **_launchers(100, 100),
        'SkillsToggle': ('Skills', 100, False, 100),
        'EmotesToggle': ('Emotes', 100, False, 100),
        'HotbarPage': ('Quickbar page', 72, False, 100),
        'QuickbarSlots': ('Quickbar slots', 72, None, 100),
        'QuestTracking': ('Quest tracking eye', 64, False, 60),
        'NpcTalk': ('Talk to NPC', 96, True, 54),
        'WorldDoors': ('Doors', 112, False, 100),
        'WorldLocks': ('Locks', 112, False, 100),
        'WorldInteractions': ('Other world buttons', 112, False, 100),
    },
    'mobile': {
        **_launchers(84, 64),
        'SkillsToggle': ('Skills (inventory tab)', 64, False, 88),
        'EmotesToggle': ('Emotes (inventory tab)', 64, False, 88),
        'HotbarPage': ('Quickbar page', 72, False, 100),
        'QuickbarSlots': ('Quickbar slots', 72, None, 100),
        'ActionShortcuts': ('Action shortcuts above Attack', 72, None, 100),
        'QuestTracking': ('Quest tracking eye', 64, False, 60),
        'NpcTalk': ('Talk to NPC', 96, True, 54),
        'WorldDoors': ('Doors', 112, False, 100),
        'WorldLocks': ('Locks', 112, False, 100),
        'WorldInteractions': ('Other world buttons', 112, False, 100),
        'Aim': ('Auto attack', 88, True, 61),
        'Attack': ('Attack', 144, None, 100),
        'Jump': ('Jump', 88, None, 100),
    },
}


POSITION_ONLY = {'WorldButtonGroup': 'World buttons position'}
OFFSET_FIELDS = frozenset(('offsetXPx','offsetYPx'))


GROUPS = (
    ('navigation', 'Navigation', ('InventoryToggle','SkillsToggle','EmotesToggle','QuestToggle','Settings')),
    ('quickbar', 'Quickbar', ('QuickbarSlots','ActionShortcuts','HotbarPage')),
    ('combat', 'Combat', ('Attack','Aim','Jump')),
    ('quests', 'Quest journal', ('QuestTracking',)),
    ('world', 'World interactions', ('WorldButtonGroup','NpcTalk','WorldDoors','WorldLocks','WorldInteractions')),
    ('resources', 'Resources', ('Coins',)),
)
BAKING_AWARE = frozenset(('Attack','Jump'))
LAYOUT_ONLY = frozenset(('QuickbarSlots','ActionShortcuts'))
WORLD = frozenset(('NpcTalk','WorldDoors','WorldLocks','WorldInteractions'))
FIELDS = frozenset(('framePx','iconPct','frameEnabled','backgroundOnly','offsetXPx','offsetYPx'))


def fields_for(key):
    if key in POSITION_ONLY:
        return OFFSET_FIELDS
    if key in LAYOUT_ONLY:
        return {'framePx','offsetXPx','offsetYPx'}
    if key in WORLD:
        return {'framePx','iconPct','frameEnabled','backgroundOnly'}
    return FIELDS | {'robloxStyle'} if key == 'Settings' else FIELDS


def control_description(key, device):
    details = {
        'QuickbarSlots': ('Slot size (px)', 'One size for every bottom slot. Offsets move the whole quickbar.'),
        'ActionShortcuts': ('Slot size (px)', 'One size and offset for the four mobile slots above Attack.'),
        'QuestTracking': ('Button size (px)', 'Both eye states share these settings inside the journal.'),
        'NpcTalk': ('Prompt height (px)', 'Applies to the NPC talk prompt above the character in the world.'),
        'WorldDoors': ('Icon button size (px)', 'Open and close use the same door control settings.'),
        'WorldLocks': ('Icon button size (px)', 'Lock and unlock use the same lock control settings.'),
        'WorldInteractions': ('Icon button size (px)', 'Other world icon actions share this style. Text prompts keep their own layout.'),
    }
    if device == 'mobile':
        details.update({key:('Tab size (px)','Applies inside Inventory. Size is limited by the tab lane.')
                        for key in ('SkillsToggle','EmotesToggle')})
        details['QuestToggle'] = ('Button size (px)', 'The journal shortcut inside Inventory.')
    size_label, help_text = details.get(key,(None,None))
    return {'sizeLabel':size_label,'help':help_text,'fields':sorted(fields_for(key)),
            'maxIconPct':100 if key in WORLD else MAX_ICON_PCT,
            'keepIconPct':key in WORLD or key=='QuestTracking' or (device=='mobile' and key in ('SkillsToggle','EmotesToggle'))}


# Fixed source values: WalletHud.COIN_SIZE and the inventory launchers.
FIXED_FRAME_AUTO_PX = {'Coins':56,'InventoryToggle':44,'QuestToggle':44,'SkillsToggle':44,'EmotesToggle':44,
                       'QuestTracking':44,'NpcTalk':52,'WorldDoors':44,'WorldLocks':44,'WorldInteractions':44}
# Settings Auto follows the Core top bar; 58 px strip minus 12 px gives 46 px.
TOPBAR_REFERENCE_FRAME_PX = 46
MOBILE_AUTO_REFERENCE_VIEWPORT = {'width': 390, 'height': 750}
# MobileLayout.Resolve(390, 750) yields attack=95 and secondary=43.
# InventoryPanel.Resize uses a UIScale near .5554; the 72 px local quest button
# renders at ~39.99 px for the same safe area. These are examples, not clamps.
MOBILE_REFERENCE_FRAME_AUTO_PX = {'Attack':95,'Jump':43,'Aim':43,'QuestToggle':40,'SkillsToggle':18,'EmotesToggle':18,
                                 'ActionShortcuts':43,'WorldDoors':52,'WorldLocks':52,'WorldInteractions':52}


class HudControlsConflict(ValueError):
    """The selected device profile changed since the editor loaded it."""


def _validate_size(value, low, high, label):
    if type(value) is not int or (value != 0 and not low <= value <= high):
        raise ValueError(f'{label} must be 0 (Auto) or an integer from {low} to {high}')
    return value


def normalize_device(device, change, *, allow_stored_backing=False):
    if not isinstance(device, str) or device not in HUD_CONTROL_ROWS:
        raise ValueError('Unknown HUD device')
    controls = HUD_CONTROL_ROWS[device] | {
        key: (label, None, None, None) for key, label in POSITION_ONLY.items()
    }
    if not isinstance(change, dict) or change.keys() - controls.keys():
        raise ValueError(f'Unsupported HUD control for {device}')
    result = {}
    for key, (label, max_px, frame_default, _) in controls.items():
        if key not in change:
            continue
        row = change[key]
        fields = fields_for(key)
        if not isinstance(row, dict) or row.keys() - fields:
            raise ValueError(f'Invalid HUD settings for {label}')
        settings = {}
        if 'framePx' in row:
            size = _validate_size(row['framePx'], MIN_FRAME_PX, max_px, f'{label} frame size')
            if size:
                settings['framePx'] = size
        if 'iconPct' in row:
            size = _validate_size(row['iconPct'],MIN_ICON_PCT,100 if key in WORLD else MAX_ICON_PCT,f'{label} icon size')
            if size:
                settings['iconPct'] = size
        for field, axis in (('offsetXPx', 'horizontal'), ('offsetYPx', 'vertical')):
            if field in row:
                offset = row[field]
                if type(offset) is not int or not -MAX_OFFSET_PX <= offset <= MAX_OFFSET_PX:
                    raise ValueError(f'{label} {axis} offset must be an integer from -{MAX_OFFSET_PX} to {MAX_OFFSET_PX} px')
                if offset:
                    settings[field] = offset
        if 'frameEnabled' in row:
            if frame_default is None and not allow_stored_backing:
                raise ValueError(f'{label} frame is part of the icon art')
            if type(row['frameEnabled']) is not bool:
                raise ValueError(f'{label} frameEnabled must be boolean')
            settings['frameEnabled'] = row['frameEnabled']
        if 'backgroundOnly' in row:
            if frame_default is None and not allow_stored_backing:
                raise ValueError(f'{label} background is part of the icon art')
            if type(row['backgroundOnly']) is not bool:
                raise ValueError(f'{label} backgroundOnly must be boolean')
            if row['backgroundOnly']:
                if settings.get('frameEnabled') is True:
                    raise ValueError(f'{label}: show frame and only background cannot both be enabled')
                settings['backgroundOnly'] = True
        if 'robloxStyle' in row:
            if type(row['robloxStyle']) is not bool:
                raise ValueError('Settings robloxStyle must be boolean')
            settings['robloxStyle'] = row['robloxStyle']
        if settings:
            result[key] = settings
    return result


def normalize_hud_controls(change):
    if not isinstance(change, dict) or change.keys() - HUD_CONTROL_ROWS.keys():
        raise ValueError('Invalid HUD control device profiles')
    return {device: rows for device in HUD_CONTROL_ROWS if device in change
            and (rows := normalize_device(device, change[device], allow_stored_backing=True))}


def validate_backing_changes(previous, desired, standalone):
    # A formerly approved icon may be reverted; don't erase the user's style
    # or reject edits to other settings just because these fields are dormant.
    for key in BAKING_AWARE - standalone:
        old, new = previous.get(key, {}), desired.get(key, {})
        for field in ('frameEnabled','backgroundOnly'):
            if field in new and new[field] != old.get(field):
                raise ValueError(f'{key}: an approved standalone icon is required to change its frame')


def authoring_view(control_settings, standalone=frozenset()):
    devices = {}
    for device, controls in HUD_CONTROL_ROWS.items():
        responsive = {'Settings':TOPBAR_REFERENCE_FRAME_PX,'HotbarPage':24,'QuickbarSlots':48}
        if device == 'mobile':
            responsive.update(MOBILE_REFERENCE_FRAME_AUTO_PX)
        rows = []
        for group, group_label, keys in GROUPS:
            for key in keys:
                group_fields = {'id': key, 'group': group, 'groupLabel': group_label}
                if key in POSITION_ONLY:
                    help_text = ('Moves doors, locks and other world actions together. '
                                 'Negative values move left or up. Zero uses automatic placement.')
                    if device == 'mobile':
                        help_text += ' Auto avoids the mobile shortcuts; custom offsets can overlap them.'
                    rows.append({**group_fields, 'label': POSITION_ONLY[key], 'fields': sorted(fields_for(key)),
                                 'help': help_text})
                    continue
                if key not in controls:
                    continue
                label, max_px, frame_default, icon_pct = controls[key]
                rows.append({**group_fields, 'label': label, 'maxFramePx': max_px,
                             'frameDefault': False if key in BAKING_AWARE and key in standalone else frame_default,
                             'iconDefaultPct': icon_pct, **control_description(key,device),
                             'frameAutoPx': responsive[key] if key in responsive else FIXED_FRAME_AUTO_PX[key],
                             'frameResponsive': key in responsive, 'frameAffectsHitArea': key != 'Coins',
                             **({'frameLabel': 'Black background', 'frameAutoSource': 'topbar',
                                 'classicStyle': {'frameLabel': None, 'frameAutoSource': 'fixed', 'frameAutoPx': 44,
                                                  'frameDefault': False, 'frameResponsive': False, 'iconDefaultPct': 100}}
                                if key == 'Settings' else {})})
        devices[device] = rows
    return {'hudControls': control_settings, 'devices': devices,
            'mobileAutoReferenceViewport': MOBILE_AUTO_REFERENCE_VIEWPORT.copy(),
            'limits': {'minFramePx': MIN_FRAME_PX, 'minIconPct': MIN_ICON_PCT, 'maxIconPct': MAX_ICON_PCT,
                       'maxOffsetPx': MAX_OFFSET_PX}}
