"""Inicializa os dois bancos. Só o Job schema pode consultar a senha administrativa."""
import json
import os
import secrets
import urllib.parse
from pathlib import Path

import boto3
import psycopg2
from psycopg2 import sql

sm = boto3.client("secretsmanager")
host = os.environ["DB_HOST"]
master = json.loads(sm.get_secret_value(SecretId=os.environ["MASTER_ID"])["SecretString"])
def connect(db):
    return psycopg2.connect(host=host, dbname=db, user=master["username"],
                            password=master["password"], sslmode="require", connect_timeout=10)

admin = connect("postgres")
admin.autocommit = True
for app in ("ngo", "donation"):
    database = app + "_db"
    secret = os.environ[app.upper() + "_ID"]
    try:
        url = sm.get_secret_value(SecretId=secret)["SecretString"]
        password = urllib.parse.urlsplit(url).password
    except sm.exceptions.ResourceNotFoundException:
        password = secrets.token_hex(32)
        url = f"postgresql://{app}:{password}@{host}:5432/{database}?sslmode=require"
        sm.put_secret_value(SecretId=secret, SecretString=url)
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
