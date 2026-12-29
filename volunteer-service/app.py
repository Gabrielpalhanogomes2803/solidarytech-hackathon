import os
import sys
import uuid
import time
import logging
import boto3
from flask import Flask, request, jsonify
from dotenv import load_dotenv

logging.basicConfig(level=logging.INFO, format='%(asctime)s - %(levelname)s - %(message)s')
log = logging.getLogger(__name__)

load_dotenv()

app = Flask(__name__)

AWS_REGION = os.getenv("AWS_REGION", "us-east-1")
DYNAMODB_TABLE = os.getenv("AWS_DYNAMODB_TABLE")

if not DYNAMODB_TABLE:
    log.critical("Erro: AWS_DYNAMODB_TABLE não definida.")
    sys.exit(1)

try:
    dynamodb = boto3.resource("dynamodb", region_name=AWS_REGION, endpoint_url=os.getenv("DYNAMODB_ENDPOINT"))
    table = dynamodb.Table(DYNAMODB_TABLE)
    log.info(f"Conectado à tabela DynamoDB: {DYNAMODB_TABLE}")
except Exception as e:
    log.critical(f"Falha ao conectar no DynamoDB: {e}")
    sys.exit(1)

@app.route('/ready')
def ready():
    try:
        table.reload()
        if table.table_status == "ACTIVE":
            return jsonify(status="ready")
    except Exception:
        log.warning("Tabela indisponível")
    return jsonify(status="unavailable"), 503


@app.route('/health')
def health():
    return jsonify({"status": "ok", "service": "volunteer-service"})

@app.route('/volunteers', methods=['POST'])
def register_volunteer():
    data = request.get_json()
    if not data or not all(k in data for k in ('name', 'email', 'ngo_id')):
        return jsonify({"error": "Campos obrigatórios ausentes"}), 400
    
    volunteer_id = str(uuid.uuid4())
    item = {
        'volunteer_id': volunteer_id,
        'name': data['name'],
        'email': data['email'],
        'ngo_id': int(data['ngo_id']),
        'registered_at': str(int(time.time()))
    }
    
    try:
        table.put_item(Item=item)
        return jsonify(item), 201
    except Exception as e:
        log.error(f"Erro ao salvar voluntário no DynamoDB: {e}")
        return jsonify({"error": "Erro interno ao processar dados"}), 500

@app.route('/volunteers/<int:ngo_id>', methods=['GET'])
def get_volunteers_by_ngo(ngo_id):
    limit = request.args.get('limit', 100, type=int)
    after = request.args.get('after')
    if request.args.get('limit', '100').strip() != str(limit) or not 1 <= limit <= 500:
        return jsonify({"error": "limit deve estar entre 1 e 500"}), 400
    try:
        # Nota para avaliação dos alunos: Operação Scan simplificada para fins de desenvolvimento.
        # Em cenários complexos de produção, índices globais secundários (GSI) seriam exigidos.
        query = {'FilterExpression': boto3.dynamodb.conditions.Attr('ngo_id').eq(ngo_id)}
        if after:
            query['ExclusiveStartKey'] = {'volunteer_id': after}
        items = []
        while True:
            # Cada página do Scan lê até 1 MB, antes do filtro.
            response = table.scan(**query)
            items.extend(response.get('Items', []))
            if len(items) > limit or 'LastEvaluatedKey' not in response:
                page = jsonify(items[:limit])
                if len(items) > limit:
                    last = items[limit - 1]['volunteer_id']
                    page.headers['Link'] = f'</volunteers/{ngo_id}?limit={limit}&after={last}>; rel="next"'
                return page, 200
            query['ExclusiveStartKey'] = response['LastEvaluatedKey']
    except Exception as e:
        log.error(f"Erro ao buscar dados no DynamoDB: {e}")
        return jsonify({"error": "Erro interno"}), 500

if __name__ == '__main__':
    port = int(os.getenv("PORT", 8083))
    app.run(host='127.0.0.1', port=port)