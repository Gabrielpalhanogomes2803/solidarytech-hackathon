# FinOps

João e Gabriel • Frente 04 • SolidaryTech

## Projeção mensal

Gerada por `python3 finops/forecast.py`, com preços sob demanda das listas públicas da AWS para us-east-1, consultadas em 29/12/2026. Tráfego e LCU são premissas declaradas no script. Não é uma fatura: o custo real do ensaio de 19/12 não foi apurado.

| Item | US$/mês |
|---|---:|
| EKS, plano de controle em suporte padrão | 73.00 |
| 2 nós t3.medium | 60.74 |
| Volumes dos nós, 2 x 20 GB gp3 | 3.20 |
| NAT Gateway e 20 GB processados | 33.75 |
| IPv4 públicos, 1 do NAT e 2 do ALB | 10.95 |
| ALB e média de 1 LCU | 22.27 |
| RDS db.t4g.micro, 20 GB, uma zona | 13.98 |
| Secrets Manager (3) e KMS (2 chaves) | 3.20 |
| ECR 1 GB e 20 GB entre zonas | 0.50 |
| **Total** | **221.58** |

| Cenário | US$/mês | Diferença |
|---|---:|---:|
| Atual, 24x7 com t3.medium | 221.58 | +0.00 |
| Nós t3a.medium | 215.74 | -5.84 |
| Nós t4g.medium (exige imagens ARM) | 209.90 | -11.68 |
| HPA no teto, com terceiro nó | 253.55 | +31.97 |
| Versão do EKS em suporte estendido | 586.58 | +365.00 |
| Só janelas de integração, 12 h no mês | 3.64 | -217.94 |

Laboratório da Academy sem a camada de entrega: US$ 0.2512/h, US$ 6.03/dia. Dez dias esquecido: US$ 60.29.

GET /volunteers/{ngo_id} com Scan: 100000 itens de 200 bytes custam US$ 305 por milhão de consultas.

## Recomendações

1. **Não manter a plataforma ligada.** Criar para a janela e destruir ao final é a maior economia disponível para o projeto.
2. **Manter o EKS em versão com suporte padrão.** O suporte estendido sozinho custa mais que toda a plataforma. Conferir a data da 1.35 antes da entrega.
3. **Trocar o Scan de voluntários por um índice em `ngo_id`** se a tabela crescer. Exige mudar Terraform, permissão e código.
4. **Migrar os nós para t4g.medium** só depois de publicar imagens ARM. A economia é pequena perto do custo fixo de EKS, NAT e ALB.

Reduzir `requests` não diminui a fatura por si só. A economia aparece quando os pods passam a caber em menos nós. Também não há autoscaler de nós: o HPA cria pods até o teto, mas o terceiro nó depende de ação manual.

## Tags obrigatórias

`Project=SolidaryTech`, `Environment=Production`, `CostCenter=NGO-Core`. Conferência feita no código, não na AWS.

| Origem | Cobertura |
|---|---|
| Recursos criados pelo Terraform | `default_tags` em todas as raízes |
| Instâncias e volumes dos nós | Launch template. Na Academy faltava e foi incluído |
| ALB da plataforma | `defaultTags` do controlador e anotação do Ingress |
| Segredo mestre do RDS e grupo de segurança do cluster | Criados pela AWS. Conferir na janela |

Para agrupar custos por tag, ativar as três como *cost allocation tags* no Billing. Elas só aparecem lá depois que existe recurso marcado e podem levar até 24 horas.

O `bootstrap` cria um AWS Budget quando recebe `budget_email`, com alerta em 50% do gasto real e em 100% do previsto.

## Rightsizing

Medição de 29/12/2026 no GitHub Actions, com uma réplica por serviço e os mesmos limites dos pods. As duas versões rodaram em sequência no mesmo runner: [execução](https://github.com/Gabrielpalhanogomes2803/solidarytech-hackathon/actions/runs/52613379773). A carga é dividida em 60% doações, 20% ONGs e 20% voluntários.

| Serviço | Memória máxima | CPU média a 60 rps | CPU média a 120 rps | requests antes → depois | limite de memória |
|---|---|---|---|---|---|
| ngo | 35 MiB | 15m a 17m | 26m a 29m | 100m/128Mi → 50m/64Mi | 384Mi → 128Mi |
| donation | 25 MiB | 44m a 53m | 141m a 149m | 100m/128Mi → 100m/32Mi | 384Mi → 128Mi |
| volunteer | 57 MiB | 36m a 41m | sem medida válida | 100m/128Mi → 50m/96Mi | 384Mi → 192Mi |

| p95 | 60 rps antes | 60 rps depois | 120 rps antes | 120 rps depois |
|---|---|---|---|---|
| ngo | 2,9 ms | 2,9 ms | 3,0 ms | 2,8 ms |
| donation | 1,5 ms | 1,5 ms | 1,6 ms | 1,5 ms |
| volunteer | 17,7 ms | 17,7 ms | inválido | inválido |

Não houve falha HTTP, reinício nem falta de memória. A 120 rps o Moto atingiu 1 CPU e virou o gargalo de voluntários, com p95 acima de 4 s antes e depois. Esse valor mede o simulador, não o serviço.

**Efeito no cluster:** com duas réplicas por serviço, a reserva cai de 600m e 768Mi para 400m e 384Mi. No teto do HPA, de 1200m e 1536Mi para 800m e 768Mi. **A fatura não muda enquanto forem dois nós t3.medium**: o ganho é espaço para as ferramentas de observabilidade.

**Efeito no HPA:** o alvo de 70% é calculado sobre `requests.cpu`. ONGs e voluntários passam a escalar com 35m por réplica, antes 70m. Doações mantém 100m por ser o caminho crítico.

### O que falta confirmar no EKS

- Consumo com `kubectl top pods` e disparo real do HPA. O Compose aplica os limites, mas não usa `requests`.
- Voluntários acima de 12 requisições por segundo, com o DynamoDB real.
- As listagens ficaram fora da carga. `GET /donations` devolve a tabela inteira e, com muitos registros, pode ultrapassar os 128Mi. Paginar antes de carregar dados em volume.

### Como repetir

O workflow **Carga** roda em PRs que mudam `finops/` ou o chart da Academy e compara a base com a proposta. Localmente, em máquina ociosa e com as imagens construídas: `bash finops/medir.sh nome`. Alterar os valores em `gitops/*/values.yaml`.
