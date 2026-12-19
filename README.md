# SolidaryTech

**FIAP POSTECH · DevOps e Arquitetura Cloud · Hackathon Fase 5 · Grupo 5**

Plataforma de ONGs, doações e voluntários. Na Frente 01, Gabriel e João cuidam da infraestrutura, da automação da entrega e da integração dos três serviços.

[Relatório técnico em PDF](docs/SolidaryTech-Frente-01.pdf) · [Código do ensaio](https://github.com/Gabrielpalhanogomes2803/solidarytech-hackathon/tree/5109e5a5f36617c54c1283b2d6c77ceeedacaa92) · [PR da Academy](https://github.com/Gabrielpalhanogomes2803/solidarytech-hackathon/pull/3) · [CI do rollback](https://github.com/Gabrielpalhanogomes2803/solidarytech-hackathon/actions/runs/50537299181) · [Guia de operação](https://github.com/Gabrielpalhanogomes2803/solidarytech-hackathon/blob/5109e5a5f36617c54c1283b2d6c77ceeedacaa92/docs/operacao.md)

## O que funcionou no ensaio de 19/12/2026

O Argo CD sincronizou a aplicação no EKS 1.35. Cada API atingiu **2 de 2 réplicas prontas**. O teste passou pelos seis alvos saudáveis do ALB via HTTPS. Após voltar à imagem anterior de ONGs, o PostgreSQL continuou com **quatro doações aprovadas**.

> O ambiente da AWS Academy foi temporário. O encerramento foi iniciado e não há endpoint permanente para o grupo. Use o Compose para desenvolvimento. As alterações de infraestrutura estão na branch `codex/frente01-academy`, em revisão no [PR #3](https://github.com/Gabrielpalhanogomes2803/solidarytech-hackathon/pull/3).

## Como a aplicação funciona

```mermaid
flowchart TD
    Client["Teste HTTPS da VPS"] --> ALB["ALB restrito ao IP da VPS"]
    subgraph EKS["Amazon EKS · dois nós privados"]
      NGO["ONGs · Flask"]
      DON["Doações · Go"]
      VOL["Voluntários · Flask"]
      M["Moto · SQS e DynamoDB simulados"]
      DON -->|evento| M
      VOL -->|cadastro| M
    end
    ALB -->|/ngos| NGO
    ALB -->|/donations| DON
    ALB -->|/volunteers| VOL
    NGO --> DB[("RDS PostgreSQL · ngo_db e donation_db")]
    DON --> DB
    G["GitHub · chart Helm"] --> A["Argo CD"]
    A -.-> NGO
    A -.-> DON
    A -.-> VOL
```

| API | Endereço no Compose | Operações testadas | Dados |
|---|---|---|---|
| ONGs | `ngo:8081` | `POST /ngos` e `GET /ngos` | PostgreSQL · `ngo_db` |
| Doações | `donation:8082` | `POST /donations` e `GET /donations` | PostgreSQL · `donation_db` e evento assíncrono |
| Voluntários | `volunteer:8083` | `POST /volunteers` e `GET /volunteers/{ngo_id}` | DynamoDB simulado no Moto |

Cada serviço da branch da Academy expõe `/health` para verificar o processo e `/ready` para testar o acesso à tabela. O ALB usa `/ready`. A confirmação da doação e a publicação do evento são verificações separadas.

### Onde cada integração foi testada

| Componente | Resultado | Limite da evidência |
|---|---|---|
| RDS PostgreSQL 18.3 | Banco privado, criptografado, acessado pelos pods | Instância temporária em uma zona |
| SQS e DynamoDB reais | Envio e recebimento de mensagem, gravação e leitura de item pela VPS | A Academy não forneceu a função de Pod Identity necessária. Dentro do EKS usamos Moto e verificamos quatro eventos. |
| ECR | Três imagens privadas publicadas pela VPS | Publicação via OIDC do GitHub Actions ainda precisa de validação |
| Argo CD e Helm | Sincronização, mudança de imagem e rollback via Git | O Terraform selecionou o SHA. O fluxo de promoção automática da plataforma ainda precisa de teste. |
| ALB | HTTPS com certificado de laboratório e origem restrita a um IPv4 /32 | O Terraform ligou grupos de destino a NodePorts. O Ingress da arquitetura principal não foi exercitado. |

## Rodar os testes sem AWS

Use Linux, Git, Docker com Compose v2 e OpenSSL. Rode em um diretório novo. Se já existe uma cópia do projeto, preserve o arquivo `.env` e o volume correspondente.

```bash
git clone --branch codex/frente01-academy https://github.com/Gabrielpalhanogomes2803/solidarytech-hackathon.git
cd solidarytech-hackathon
(
  set -eu
  umask 077
  test -e .env || printf 'DB_PASS=%s\n' "$(openssl rand -hex 20)" > .env
  for service in ngo donation volunteer; do
    docker build -t "solidarytech-fiap5-$service:lab" "$service-service"
  done
  docker compose config --quiet
  docker compose up -d
  docker compose ps
  docker compose exec -T volunteer python /scripts/test.py
)
```

O teste cria dados fictícios. Procure três respostas de saúde e a mensagem `OK PostgreSQL, DynamoDB e evento SQS`. Se algo falhar, consulte `docker compose logs --tail 60` localmente e remova informações sensíveis antes de compartilhar.

Para parar somente este projeto, execute `docker compose stop` na raiz. O PostgreSQL preserva os dados no volume do projeto. O Moto perde os dados em memória. Para iniciar novamente, use `docker compose up -d`. O Compose não publica portas no host.

## Entrega, segurança e reversão

O [workflow](https://github.com/Gabrielpalhanogomes2803/solidarytech-hackathon/blob/5109e5a5f36617c54c1283b2d6c77ceeedacaa92/.github/workflows/ci.yml) valida o Terraform sem backend, renderiza Helm, executa Bandit e gosec, analisa dependências e configurações com Trivy, constrói imagens e roda o teste integrado. O scan de imagens bloqueia vulnerabilidades críticas com correção disponível. A publicação em nuvem exige execução manual na `main` com `AWS_ENABLED=true` e a role OIDC apropriada. Esses controles pertencem à branch em revisão.

| Etapa | Revisão | Imagem de ONGs | Evidência |
|---|---|---|---|
| Versão inicial | [ac174f6](https://github.com/Gabrielpalhanogomes2803/solidarytech-hackathon/commit/ac174f6) | `55d70e0` | Doações 1 e 2 aprovadas |
| Dois workers | [92d10a6](https://github.com/Gabrielpalhanogomes2803/solidarytech-hackathon/commit/92d10a6) | `ac174f6-w2` | Doação 3 aprovada |
| Reversão por Git | [ad72566](https://github.com/Gabrielpalhanogomes2803/solidarytech-hackathon/commit/ad72566) | `55d70e0` | Doação 4 aprovada e anteriores preservadas |

Consulte o [registro do ensaio](https://github.com/Gabrielpalhanogomes2803/solidarytech-hackathon/blob/5109e5a5f36617c54c1283b2d6c77ceeedacaa92/docs/ensaio-academy.md), o [Terraform do cluster](https://github.com/Gabrielpalhanogomes2803/solidarytech-hackathon/tree/5109e5a5f36617c54c1283b2d6c77ceeedacaa92/terraform/academy-eks), a [camada de entrega](https://github.com/Gabrielpalhanogomes2803/solidarytech-hackathon/tree/5109e5a5f36617c54c1283b2d6c77ceeedacaa92/terraform/academy-delivery) e o [chart da Academy](https://github.com/Gabrielpalhanogomes2803/solidarytech-hackathon/tree/5109e5a5f36617c54c1283b2d6c77ceeedacaa92/gitops/academy). O código inicial foi adaptado do [repositório da FIAP](https://github.com/dougls/hackathon-DCLT/tree/79f5c20de1f039ae9c43c3ef4c09ad89362f5f1a). O [README original](README-FIAP.md) foi preservado.

### Encerramento e segurança

O piloto removeu os 17 recursos criados. No ensaio EKS foram criados 26 recursos de infraestrutura e 17 de entrega. A remoção dos 17 de entrega foi confirmada após repetir o comando com a revisão Git. A confirmação final dos 26 ficou pendente quando o acompanhamento foi interrompido. O cronômetro do Learner Lab não comprova exclusão.

Antes de novo uso, conferir conta, estado e recursos residuais. Reservar tempo para destruir a entrega antes da infraestrutura e validar o resultado nas APIs. Nunca publicar credenciais, arquivos de estado, planos, kubeconfig ou chaves privadas. Não reutilizar dados reais nos ensaios.

## Próximos passos do grupo

| Responsável | Entrega |
|---|---|
| Gabriel e João | Revisar [PR #1](https://github.com/Gabrielpalhanogomes2803/solidarytech-hackathon/pull/1), [PR #2](https://github.com/Gabrielpalhanogomes2803/solidarytech-hackathon/pull/2) e [PR #3](https://github.com/Gabrielpalhanogomes2803/solidarytech-hackathon/pull/3), combinar janela integrada e registrar deploy e rollback em vídeo. |
| Gustavo | Instrumentar métricas, definir SLI, SLO e SLA de doações, criar painel com orçamento de erro e alertas. |
| Heloísa | Implementar rastreamento distribuído em Flask e Go, AIOps e ciclo de incidentes até o pós-incidente. |
| João e Gabriel | Projetar custo mensal, medir CPU e memória sob carga e revisar requests e limits via GitOps. |
| Susana | Definir PCN, RTO e RPO de doações, executar recuperação e registrar tempos e integridade dos dados. |

**Entrega prevista para 29/01/2027.** Reunir evidências visuais, nomes, RMs, usuários do GitHub, links e vídeo de até 20 minutos. O relatório desta página cobre a Frente 01.
