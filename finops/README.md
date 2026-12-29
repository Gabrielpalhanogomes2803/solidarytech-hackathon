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

## Rightsizing: medição pendente

**Ainda não há medição, e por isso `requests` e `limits` continuam em 100m/128Mi e 500m/384Mi.** Agora eles são definidos por serviço em `gitops/*/values.yaml`.

O workflow **Carga** sobe os serviços com os mesmos limites dos pods e aplica 20, 60 e 120 requisições por segundo. Quando um PR muda os recursos do chart, ele mede a versão da base e a proposta no mesmo runner. O resultado sai no resumo do job. Localmente: `bash finops/medir.sh nome`, em máquina ociosa.

1. Abrir o PR e guardar a primeira medição.
2. Definir `requests.cpu` perto da média na carga esperada, `requests.memory` acima do máximo observado e `limits.memory` com folga.
3. Alterar `values.yaml` em novo commit e comparar p95, falhas e reinícios.
4. Confirmar no EKS com `kubectl top pods` durante a janela.

Limites do método: SQS e DynamoDB são simulados pelo Moto, que pode ser o gargalo de voluntários. Há uma réplica por serviço. O processador do runner não é um t3.medium. As listagens ficam fora da carga porque devolvem a tabela inteira, o que também precisa de paginação.
