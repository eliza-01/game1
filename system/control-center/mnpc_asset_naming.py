"""One model filename prefix for monsters and NPCs; never a gameplay key."""
from __future__ import annotations
import re

_MODEL_SUFFIX = re.compile(r"_(\d{2,})$")


def species_slug(slug: str) -> str:
    return _MODEL_SUFFIX.sub("", slug)


def model_variant(slug: str) -> int:
    match = _MODEL_SUFFIX.search(slug)
    return int(match.group(1)) if match else 1


def species_name(name: str, slug: str) -> str:
    # Strip only the exact technical suffix, never digits within a species name.
    suffix = f"{model_variant(slug):02d}"
    return re.sub(r"[ _-]+" + re.escape(suffix) + r"$", "", str(name or "")).strip()


def model_slug(slug: str) -> str:
    if not slug:
        return ''
    return slug if _MODEL_SUFFIX.search(slug) else slug + '_01'


def studio_template_parts(kind: str, slug: str) -> tuple[str, str, str, str]:
    """Storage layout only: keep the persistent actor key unchanged."""
    if kind not in ('monster', 'npc') or not re.fullmatch(r'[a-z0-9][a-z0-9_]*', slug):
        raise ValueError('invalid MNPC template identity')
    species, model = species_slug(slug), model_slug(slug)
    if not species or not 1 <= model_variant(slug) <= 999:
        raise ValueError('invalid MNPC model variant')
    return (kind + 's', species, 'model', model)


def animation_body(stem: str, slug: str) -> str:
    """Strip the exact selected model prefix, or its old unnumbered actor key.

    Never accept another numbered model's file as this model's animation.
    Old bare state names remain valid inputs, not canonical output names.
    """
    for prefix in dict.fromkeys((model_slug(slug), slug)):
        if prefix and stem.startswith(prefix + '_'):
            return stem[len(prefix) + 1:]
    return stem


def monster_filename(slug: str, slot: str, variant: int, extension: str = '.rbxm') -> str:
    prefix = model_slug(slug)
    return f"{prefix + '_' if prefix else ''}{slot}{'_%02d' % variant if variant else ''}{extension}"
