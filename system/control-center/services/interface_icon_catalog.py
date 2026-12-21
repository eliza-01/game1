"""Read-only authored UI atlas projection. Publication belongs to AtlasRegistry."""
import base64
import hashlib

from services.atlas_source_review import AtlasSourceReview


GAMEPLAY_ATLAS = 'interface_actions_01_1024x512_atlas'


def refresh_gameplay_moderation(registry, *, api_key, name=GAMEPLAY_ATLAS):
    data = gameplay_catalog(registry, name)
    publication = data.get('publication') or {}
    if not publication.get('current') or not publication.get('assetId'):
        raise ValueError('Gameplay atlas has no current published Image ID')
    registry.refresh_moderation(data['review']['existing']['id'],
        expected_asset_id=publication['assetId'], api_key=api_key)
    return gameplay_catalog(registry, name)


def gameplay_catalog(registry, name=GAMEPLAY_ATLAS):
    from services.gameplay_icon_library import read_map
    data = read_map(registry.root, name, presentation=True)
    image = registry.root / 'assets/authoring/ui' / data['image']
    review = AtlasSourceReview(registry).inspect(str(image))
    if data['image'] != image.name or (data['width'], data['height']) != (review['width'], review['height']):
        raise ValueError('Gameplay atlas image and rectangle map do not match')
    if review['filename'] != image.name:
        raise ValueError('Gameplay atlas filename is not canonical')
    png = image.read_bytes()
    # Do not send two downscaled copies along with the original preview.
    review.pop('oldPreview', None)
    review.pop('newPreview', None)
    if hashlib.sha256(png).hexdigest() != review['sha256']:
        raise ValueError('Gameplay atlas changed during review; refresh')
    existing = review['existing']
    variant = registry.get_variant(existing['id']) if existing else None
    conflict = bool(existing and existing['sha256'] != review['sha256'])
    return {
        'atlas': data, 'review': review,
        'preview': 'data:image/png;base64,' + base64.b64encode(png).decode('ascii'),
        'conflict': conflict,
        'publication': {'assetId': variant['published_id'] or '',
                        'moderationState': variant['moderation_state'] or '',
                        'current': bool(review['unchanged'] and not conflict)} if variant else None,
    }
