# SolidaryTech · FIAP · Grupo 5

Laboratório da Fase 5 para cadastro de ONGs, doações e voluntários. Base adaptada de [dougls/hackathon-DCLT](https://github.com/dougls/hackathon-DCLT/tree/79f5c20de1f039ae9c43c3ef4c09ad89362f5f1a). Consulte o [README original](README-FIAP.md).

## Executar em Linux com Docker Compose v2

Na raiz de uma cópia nova, com OpenSSL instalado, execute

```sh
test -f .env || (umask 077 && printf 'DB_PASS=%s\n' "$(openssl rand -hex 20)" > .env)
for s in donation ngo volunteer; do
  docker build -t solidarytech-fiap5-$s:lab $s-service || break
done
docker compose up -d
docker compose exec -T volunteer python /scripts/test.py
docker compose ps
docker compose stop
```

O teste cria registros fictícios e confere as três rotas de saúde, escrita e leitura das APIs e o evento assíncrono de doação. Execute apenas no laboratório. A rede interna não publica portas. O PostgreSQL mantém ngo_db e donation_db em volume próprio. O Moto simula SQS e DynamoDB em memória e perde os dados quando para. Use compose up novamente para inicializar. Mantenha o .env privado e preserve a senha do volume.

| Serviço | Endereço interno | Persistência |
|---|---|---|
| ONGs | ngo:8081/ngos | PostgreSQL |
| Doações | donation:8082/donations | PostgreSQL e evento SQS |
| Voluntários | volunteer:8083/volunteers | DynamoDB |

## Escopo

Frente 01 de Gabriel e João. Esta etapa prepara os contêineres e o laboratório. Terraform, Kubernetes, CI/CD, GitOps e validação em nuvem seguem pendentes. Antes de criar recursos AWS, revisar custo e plano. Ao concluir cada teste, destruir somente a infraestrutura dedicada com o mesmo estado Terraform e conferir se restam recursos faturáveis.

## Trabalho em equipe

Consulte o [fluxo de PRs e os testes na VPS](docs/fundacao.md), o [planejamento Terraform](terraform/) e a [entrega GitOps](gitops/).

## Plataforma

Veja o [guia da Frente 01](docs/operacao.md) para contratos, revisão de custos, operação GitOps e encerramento do ambiente. Os diretórios terraform e gitops contêm código para revisão. Nenhum ambiente AWS está ativo nesta entrega.

[Resultados do ensaio da Academy e passagem para o grupo](docs/ensaio-academy.md)
