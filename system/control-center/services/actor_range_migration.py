"""One-time data correction; subsequent author edits are never clamped."""
def apply(*stores):
    for store in stores:
        with store.connect() as conn:
            conn.execute('CREATE TABLE IF NOT EXISTS actor_data_migrations (id TEXT PRIMARY KEY)')
            inserted = conn.execute('INSERT OR IGNORE INTO actor_data_migrations VALUES (?)', ('m725_sword_reach',)).rowcount
            if inserted:
                conn.execute('UPDATE monster_behavior SET attack_radius_studs=10 WHERE attack_radius_studs<9')
        if inserted:
            store.export()
