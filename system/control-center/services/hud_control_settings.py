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
    'desktop': _launchers(100, 100),
    'mobile': {
        **_launchers(84, 64),
        'Aim': ('Auto attack', 88, True, 61),
        'Attack': ('Attack', 144, None, 100),
        'Jump': ('Jump', 88, None, 100),
    },
}


# Fixed source values: WalletHud.COIN_SIZE and the inventory launchers.
FIXED_FRAME_AUTO_PX = {'Coins': 56, 'InventoryToggle': 44, 'QuestToggle': 44}
# Settings Auto follows the Core top bar; 58 px strip minus 12 px gives 46 px.
TOPBAR_REFERENCE_FRAME_PX = 46
MOBILE_AUTO_REFERENCE_VIEWPORT = {'width': 390, 'height': 750}
# MobileLayout.Resolve(390, 750) yields attack=95 and secondary=43.
# InventoryPanel.Resize uses a UIScale near .5554; the 72 px local quest button
# renders at ~39.99 px for the same safe area. These are examples, not clamps.
MOBILE_REFERENCE_FRAME_AUTO_PX = {'Attack': 95, 'Jump': 43, 'Aim': 43, 'QuestToggle': 40}


class HudControlsConflict(ValueError):
    """The selected device profile changed since the editor loaded it."""


def _validate_size(value, low, high, label):
    if type(value) is not int or (value != 0 and not low <= value <= high):
        raise ValueError(f'{label} must be 0 (Auto) or an integer from {low} to {high}')
    return value


def normalize_device(device, change):
    if not isinstance(device, str) or device not in HUD_CONTROL_ROWS:
        raise ValueError('Unknown HUD device')
    controls = HUD_CONTROL_ROWS[device]
    if not isinstance(change, dict) or change.keys() - controls.keys():
        raise ValueError(f'Unsupported HUD control for {device}')
    result = {}
    for key, (label, max_px, frame_default, _) in controls.items():
        if key not in change:
            continue
        row = change[key]
        fields = {'framePx', 'iconPct', 'frameEnabled', 'backgroundOnly', 'offsetXPx', 'offsetYPx'}
        if key == 'Settings':
            fields.add('robloxStyle')
        if not isinstance(row, dict) or row.keys() - fields:
            raise ValueError(f'Invalid HUD settings for {label}')
        settings = {}
        if 'framePx' in row:
            size = _validate_size(row['framePx'], MIN_FRAME_PX, max_px, f'{label} frame size')
            if size:
                settings['framePx'] = size
        if 'iconPct' in row:
            size = _validate_size(row['iconPct'], MIN_ICON_PCT, MAX_ICON_PCT, f'{label} icon size')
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
            if frame_default is None:
                raise ValueError(f'{label} frame is part of the icon art')
            if type(row['frameEnabled']) is not bool:
                raise ValueError(f'{label} frameEnabled must be boolean')
            settings['frameEnabled'] = row['frameEnabled']
        if 'backgroundOnly' in row:
            if frame_default is None:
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
            and (rows := normalize_device(device, change[device]))}


def authoring_view(control_settings):
    devices = {}
    for device, controls in HUD_CONTROL_ROWS.items():
        responsive = {'Settings': TOPBAR_REFERENCE_FRAME_PX}
        if device == 'mobile':
            responsive.update(MOBILE_REFERENCE_FRAME_AUTO_PX)
        devices[device] = [
            {'id': key, 'label': label, 'maxFramePx': max_px,
             'frameDefault': frame_default, 'iconDefaultPct': icon_pct,
             'frameAutoPx': responsive[key] if key in responsive else FIXED_FRAME_AUTO_PX[key],
             'frameResponsive': key in responsive, 'frameAffectsHitArea': key != 'Coins',
             **({'frameLabel': 'Black background', 'frameAutoSource': 'topbar',
                 'classicStyle': {'frameLabel': None, 'frameAutoSource': 'fixed', 'frameAutoPx': 44,
                                  'frameDefault': False, 'frameResponsive': False, 'iconDefaultPct': 100}}
                if key == 'Settings' else {})}
            for key, (label, max_px, frame_default, icon_pct) in controls.items()
        ]
    return {'hudControls': control_settings, 'devices': devices,
            'mobileAutoReferenceViewport': MOBILE_AUTO_REFERENCE_VIEWPORT.copy(),
            'limits': {'minFramePx': MIN_FRAME_PX, 'minIconPct': MIN_ICON_PCT, 'maxIconPct': MAX_ICON_PCT,
                       'maxOffsetPx': MAX_OFFSET_PX}}
