import os, runpy
from pathlib import Path
import psycopg2
from psycopg2 import sql

runpy.run_path("/schema/init.py")
def connect(db):
    return psycopg2.connect(host=os.environ["DB_HOST"], user="solidaryadmin", dbname=db, sslmode="require", connect_timeout=8)

admin = connect("postgres")
admin.autocommit = True
for app in ("ngo", "donation"):
    database = app + "_db"
    password = os.environ[app.upper() + "_PASSWORD"]
    with admin.cursor() as cur:
        cur.execute("SELECT 1 FROM pg_roles WHERE rolname=%s", (app,))
        if not cur.fetchone():
            cur.execute(sql.SQL("CREATE ROLE {} LOGIN PASSWORD %s").format(sql.Identifier(app)), (password,))
        cur.execute("SELECT 1 FROM pg_database WHERE datname=%s", (database,))
        if not cur.fetchone():
            cur.execute(sql.SQL("CREATE DATABASE {}").format(sql.Identifier(database)))
    with connect(database) as db, db.cursor() as cur:
        cur.execute(Path("/schema", app + ".sql").read_text().split("INSERT INTO")[0])
        for grant in ("SELECT, INSERT ON ALL TABLES", "USAGE ON ALL SEQUENCES"):
            cur.execute(sql.SQL("GRANT " + grant + " IN SCHEMA public TO {}").format(sql.Identifier(app)))
