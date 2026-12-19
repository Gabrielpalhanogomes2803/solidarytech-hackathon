# Frente 01 · Gabriel e João

## Fluxo de revisão

Partir de main atualizada. Criar uma branch curta por mudança, por exemplo feat/terraform-backend ou fix/healthcheck. Abrir PR para main com testes e reversão. Solicitar revisão ao outro responsável e integrar após aprovação e verificações. Esta convenção depende da equipe até a ativação das regras de proteção no GitHub.

## Registro do laboratório · 19/12/2026

Base 816ff0a. Docker Compose em Linux, sem portas publicadas. Cada serviço tem teto de 0,20 CPU e 240 MiB para o laboratório. Não usar esses valores como dimensionamento do EKS.

| Verificação | Resultado observado |
|---|---|
| Build das três imagens | Concluído. Go em dois estágios e Python com Gunicorn. |
| GET /health nos três serviços | HTTP 200 e status ok |
| POST e GET /ngos | Cadastro recuperado no ngo_db |
| POST e GET /donations | Doação 1 recuperada como APPROVED no donation_db |
| POST /volunteers e GET /volunteers/{ngo_id} | Identificador recuperado no DynamoDB simulado |
| Fila donations | Corpo do evento correspondeu ao doador de teste no SQS simulado |

Reproduzir com os comandos do README. A rotina scripts/test.py usa dados sintéticos. Depois do teste, executar docker compose stop na raiz do projeto. O volume PostgreSQL permanece. Não usar comandos de limpeza global em host compartilhado.

O código original referenciava pgx/v4/stdlib como módulo independente e importava fmt e strconv sem uso. Corrigimos a compilação, geramos go.sum e adicionamos endpoints opcionais para os emuladores. O laboratório não comprova IAM, RDS, disponibilidade ou recuperação de desastres.
