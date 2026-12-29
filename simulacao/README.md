# Simulação do que a Academy não permite

João e Gabriel • Frente 01 • SolidaryTech

**Nada aqui roda na AWS.** O workflow **Simulação** sobe um cluster temporário no GitHub Actions e o apaga ao final. As saídas ficam no resumo da execução e no artefato `simulacao`.

| Tema | O que é real | O que é simulado |
|---|---|---|
| Infraestrutura | O código de `terraform/platform` | A AWS, com Moto. Add-ons e associações do EKS ficam só no plano |
| OIDC | Token emitido pelo GitHub, assinatura e campos | A decisão da AWS: comparamos as condições da role |
| Pod Identity | Chart, SDKs, roles e políticas do Terraform, token do Kubernetes validado | O webhook, o agente e a cobrança das permissões |
| Release e rollback | Argo CD, Kubernetes e o chart `gitops/apps` sem mudança | O Git é local, o banco é um PostgreSQL no cluster e não há ALB |
| HPA | Kubernetes e metrics-server | O hardware: os números de CPU não valem para o t3.medium |

**Não coberto:** publicação no ECR, ALB, Multi-AZ, rede da VPC, KMS e limites do RDS.

## Arquivos

- `plataforma.sh`: aplica o Terraform no Moto. Recusa qualquer endereço que não seja local.
- `oidc.py`: confere o token do GitHub com a role `publisher`. Não imprime o token.
- `pod_identity.py`: webhook, agente e porteiro das permissões.
- `cluster.sh` e `cluster.yaml`: cluster, release, defeito, rollback e HPA.
- `git_http.py`: Git local, só leitura, para o Argo CD.

## Como repetir

Em **Actions → Simulação → Run workflow**, depois do merge na `main`. Em PRs, roda sozinho quando muda serviço, chart ou Terraform da plataforma. Leva cerca de oito minutos.
