"""READ-ONLY export of the account tables (students, teachers).

Writes timestamped JSON copies into ``backups/`` so an operator has a restore
point before a risky change. The script only ever issues ``SELECT``: no
INSERT/UPDATE/DELETE, no DDL, no migrations.

SAFETY
------
* The database is opened read-only: a SQLite file with ``mode=ro`` and a
  Postgres session with ``SET TRANSACTION READ ONLY``.
* The exported files DO contain the password column (hashes, not plaintext)
  because the point is a faithful snapshot. They are gitignored - treat them as
  secrets and never paste them anywhere.
* Nothing is printed except the output path and row counts.

RUN
---
    python backend/backups/export_users.py

Do not run this against the live database unless you actually want a snapshot.
"""

from __future__ import annotations

import json
import sys
from datetime import datetime
from pathlib import Path

BACKEND_DIR = Path(__file__).resolve().parent.parent
sys.path.insert(0, str(BACKEND_DIR))

from sqlalchemy import create_engine, text  # noqa: E402
from sqlalchemy.engine import make_url  # noqa: E402

import database  # noqa: E402

TABLES = ("students", "teachers")
OUTPUT_DIR = Path(__file__).resolve().parent


def _read_only_engine():
    """An engine that cannot write: SQLite via mode=ro, Postgres via a flag."""
    url = make_url(database.DATABASE_URL)

    if url.get_backend_name() == "sqlite":
        path = url.database
        if path and path != ":memory:":
            return create_engine(
                f"sqlite:///file:{Path(path).as_posix()}?mode=ro&uri=true"
            ), True

    return create_engine(database.DATABASE_URL), False


def _fetch(connection, table: str) -> list[dict]:
    result = connection.execute(text(f'SELECT * FROM "{table}"'))
    return [dict(row._mapping) for row in result]


def main() -> int:
    engine, is_sqlite = _read_only_engine()

    snapshot: dict[str, object] = {
        "exported_at": datetime.utcnow().isoformat(timespec="seconds") + "Z",
        "tables": {},
    }

    with engine.connect() as connection:
        if not is_sqlite:
            # Belt and braces: the session itself rejects any write.
            connection.execute(text("SET TRANSACTION READ ONLY"))
        for table in TABLES:
            snapshot["tables"][table] = _fetch(connection, table)
        connection.rollback()

    stamp = datetime.now().strftime("%Y%m%d-%H%M%S")
    destination = OUTPUT_DIR / f"users-{stamp}.json"
    destination.write_text(json.dumps(snapshot, indent=2, default=str), encoding="utf-8")

    counts = ", ".join(
        f"{table}={len(rows)}" for table, rows in snapshot["tables"].items()
    )
    print(f"wrote {destination} ({counts})")
    return 0


if __name__ == "__main__":
    sys.exit(main())
