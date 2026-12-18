"""Canonical DB read view for registered stock, without creating a second table."""
REGISTERED_SCHEMA = 2


def registered_rows(db, item_ids=None):
    """Same effective registered revision for runtime export and ownership writes.

    A wallet reference is not inventory. Approved effects stay on the published
    revision; accepting a registered template in a bag is not approving its use.
    Retired definitions are retained for existing inventory display.
    """
    qualifier = ' AND i.item_id = ANY(%s)' if item_ids is not None else ''
    return db.execute("""
        SELECT r.*, i.sku, i.retired_at, u.item_id IS NOT NULL AS usable, u.restore_hp
        FROM economy_items i JOIN economy_catalog_revisions r
          ON (r.item_id,r.revision) =
             (i.item_id,COALESCE(i.draft_revision,i.published_revision))
        LEFT JOIN economy_item_use_revisions u
          ON (u.item_id,u.revision) = (i.item_id,i.published_revision)
        WHERE (r.kind,r.subtype) IS DISTINCT FROM ('currency'::text,'wallet'::text)
        """+qualifier+' ORDER BY i.item_id', (list(item_ids),) if item_ids is not None else ()).fetchall()
