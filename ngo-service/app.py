import os
import sys
import psycopg2
from psycopg2.extras import RealDictCursor
from psycopg2.pool import SimpleConnectionPool
from flask import Flask, request, jsonify
from dotenv import load_dotenv
import logging

logging.basicConfig(level=logging.INFO, format='%(asctime)s - %(levelname)s - %(message)s')
log = logging.getLogger(__name__)

load_dotenv()

app = Flask(__name__)

DATABASE_URL = os.getenv("DATABASE_URL")
if not DATABASE_URL:
    log.critical("Erro: DATABASE_URL não definida.")
    sys.exit(1)

try:
    pool = SimpleConnectionPool(1, 10, dsn=DATABASE_URL)
    log.info("Pool de conexões com o PostgreSQL (ngo-service) inicializado.")
except Exception as e:
    log.critical(f"Erro ao conectar ao PostgreSQL: {e}")
    sys.exit(1)

@app.route('/ready')
def ready():
    conn = None
    try:
        conn = pool.getconn()
        with conn.cursor() as cur:
            cur.execute("SELECT id FROM ngos LIMIT 0")
        conn.rollback()
        return jsonify(status="ready")
    except psycopg2.Error:
        if conn is not None:
            pool.putconn(conn, close=True)
            conn = None
        return jsonify(status="unavailable"), 503
    finally:
        if conn is not None:
            pool.putconn(conn)


@app.route('/health')
def health():
    return jsonify({"status": "ok", "service": "ngo-service"})

@app.route('/ngos', methods=['POST'])
def create_ngo():
    data = request.get_json()
    if not data or not all(k in data for k in ('name', 'email', 'cause', 'city')):
        return jsonify({"error": "Campos obrigatórios ausentes"}), 400
    
    conn = pool.getconn()
    try:
        with conn.cursor(cursor_factory=RealDictCursor) as cur:
            cur.execute(
                "INSERT INTO ngos (name, email, cause, city) VALUES (%s, %s, %s, %s) RETURNING *",
                (data['name'], data['email'], data['cause'], data['city'])
            )
            new_ngo = cur.fetchone()
            conn.commit()
            return jsonify(new_ngo), 201
    except psycopg2.IntegrityError:
        conn.rollback()
        return jsonify({"error": "E-mail já cadastrado"}), 409
    except Exception as e:
        conn.rollback()
        log.error(f"Erro ao criar ONG: {e}")
        return jsonify({"error": "Erro interno"}), 500
    finally:
        pool.putconn(conn)

@app.route('/ngos', methods=['GET'])
def get_ngos():
    try:
        limit = int(request.args.get('limit', 100))
        before = int(request.args.get('before_id', 2**31 - 1))
        if not (1 <= limit <= 500 and 1 <= before < 2**31):
            raise ValueError
    except ValueError:
        return jsonify({"error": "limit deve estar entre 1 e 500 e before_id deve ser positivo"}), 400
    conn = pool.getconn()
    try:
        with conn.cursor(cursor_factory=RealDictCursor) as cur:
            # Busca um registro a mais para saber se existe próxima página.
            cur.execute("SELECT * FROM ngos WHERE id < %s ORDER BY id DESC LIMIT %s", (before, limit + 1))
            rows = cur.fetchall()
            conn.rollback()
            response = jsonify(rows[:limit])
            if len(rows) > limit:
                response.headers['Link'] = f'</ngos?limit={limit}&before_id={rows[limit - 1]["id"]}>; rel="next"'
            return response, 200
    except Exception as e:
        log.error(f"Erro ao buscar ONGs: {e}")
        return jsonify({"error": "Erro interno"}), 500
    finally:
        pool.putconn(conn)

if __name__ == '__main__':
    port = int(os.getenv("PORT", 8081))
    app.run(host='127.0.0.1', port=port)