"""
Run analysis.sql top to bottom on a fresh in-memory DuckDB database
and print each query result with its comment heading.

Usage (from d:\\assignment_data):
    python run.py
"""

from pathlib import Path
import sys
import duckdb
from tabulate import tabulate

SQL_FILE = Path(__file__).parent / (sys.argv[1] if len(sys.argv) > 1 else "analysis.sql")


def split_sql_statements(sql_text: str) -> list[tuple[str, str]]:
    """
    Split SQL text into (heading, statement) pairs.
    - Ignores blank lines and separator lines.
    - Keeps the comment line immediately above a statement as its heading.
    - Does not split on semicolons that appear inside `--` line comments.
    """
    statements: list[tuple[str, str]] = []
    comments: list[str] = []
    buf: list[str] = []

    for line in sql_text.splitlines():
        stripped = line.strip()

        # Collect comment lines as potential heading before a SQL statement starts
        if stripped.startswith("--"):
            if not buf:
                text = stripped.lstrip("-").strip()
                if text.startswith("="):
                    comments = []
                elif text:
                    comments.append(text)
            else:
                buf.append(line)
            continue

        # Skip blank lines between statements (and drop banner comments not attached to SQL)
        if not stripped and not buf:
            comments = []
            continue

        buf.append(line)

        if stripped.endswith(";"):
            stmt = "\n".join(buf).strip()
            heading = " | ".join(comments) if comments else "Query"
            statements.append((heading, stmt))
            buf = []
            comments = []

    # Catch a trailing statement without a semicolon
    if buf:
        stmt = "\n".join(buf).strip()
        if stmt:
            heading = " | ".join(comments) if comments else "Query"
            statements.append((heading, stmt))

    return statements


def main() -> None:
    sql_text = SQL_FILE.read_text(encoding="utf-8")
    statements = split_sql_statements(sql_text)

    # Fresh in-memory database every time
    con = duckdb.connect(database=":memory:")

    print(f"Running {SQL_FILE.name} on DuckDB {duckdb.__version__} (in-memory, fresh start)\n")

    for heading, stmt in statements:
        cur = con.execute(stmt)
        first_word = stmt.lstrip().split(maxsplit=1)[0].upper()
        if cur.description is None or first_word in {"CREATE", "DROP", "ALTER", "INSERT", "UPDATE", "DELETE", "COPY"}:
            print(f"[OK] {heading}")
            continue

        headers = [col[0] for col in cur.description]
        rows = cur.fetchall()

        print("\n" + "=" * 72)
        print(heading)
        print("=" * 72)
        print(tabulate(rows, headers=headers, tablefmt="github"))
        print(f"({len(rows)} rows)")


if __name__ == "__main__":
    main()
