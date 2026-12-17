"""Connections and ordered schema migrations for the economy database."""
import os
from pathlib import Path


class EconomyDatabase:
    def __init__(self, root):
        self.migrations = Path(root) / 'system/control-center/migrations/economy_postgres'

    def connect(self):
        try:
            import psycopg
            from psycopg.rows import dict_row
        except ImportError as exc:
            raise RuntimeError('Install the Control Center host dependencies') from exc
        dsn = os.environ.get('GAME1_ECONOMY_DATABASE_URL')
        try:
            if dsn:
                return psycopg.connect(dsn, connect_timeout=3, row_factory=dict_row)
            return psycopg.connect(host='127.0.0.1', port=43824, dbname='game1_economy',
                                   user='game1_economy', connect_timeout=3, row_factory=dict_row,
                                   password=os.environ.get('GAME1_ECONOMY_PASSWORD', 'game1_local_economy'))
        except psycopg.OperationalError as exc:
            raise RuntimeError('Economy PostgreSQL unavailable') from exc

    def migrate(self):
        files = sorted(self.migrations.glob('*.sql'))
        if not files:
            raise RuntimeError('Economy migrations missing')
        with self.connect() as db:
            db.execute('SELECT pg_advisory_xact_lock(1748021)')
            db.execute('CREATE TABLE IF NOT EXISTS economy_schema_versions (name text PRIMARY KEY)')
            installed = {row['name'] for row in db.execute('SELECT name FROM economy_schema_versions')}
            if installed - {file.name for file in files}:
                raise RuntimeError('Economy schema is newer than this application')
            for file in files:
                if file.name not in installed:
                    db.execute(file.read_text(encoding='utf-8'))
                    db.execute('INSERT INTO economy_schema_versions VALUES (%s)', (file.name,))
