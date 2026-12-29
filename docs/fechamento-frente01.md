# Fechamento da Frente 01

Gabriel e João • situação em 29/12/2026 • entrega em 29/01/2027

## Revisão dos PRs

O [PR #3](https://github.com/Gabrielpalhanogomes2803/solidarytech-hackathon/pull/3) contém todos os commits do #1 e do #2 e entra na `main` sem conflito. O #1 e o #2, isolados, conflitam com a `main` no README. **Sugestão: apontar o #3 para a `main`, integrar só ele e fechar os outros dois.**

| # | Achado | Efeito | Situação |
|---|---|---|---|
| 1 | A role de publicação aceitava `repo:DONO/REPO:ref:...`, mas este repositório emite o subject com IDs (`DONO@244806121/REPO@1503376459`) | A AWS recusaria o login OIDC mesmo em conta compatível | Corrigido em `terraform/platform/iam.tf`. Falta testar na AWS |
| 2 | Os lockfiles do Terraform só tinham hashes de Linux | `terraform init` falhava em macOS e Windows | Corrigido e validado nas seis raízes em macOS |
| 3 | Na Academy, `default_tags` não alcança as instâncias e os volumes do grupo de nós | Recursos sem as tags obrigatórias | Corrigido com launch template. O plano passa de 26 para 27 recursos. Falta testar na Academy |
| 4 | A API do EKS da plataforma era só privada e não há executor na VPC | Sem acesso, a camada `addons` e o teste de Pod Identity não rodam | Variável opcional `admin_ip` libera um IPv4 /32 na janela. O padrão continua privado |
| 5 | `GET /volunteers/{ngo_id}` lia só a primeira página do Scan | Com 3 MB na tabela simulada, devolveu 19 de 60 voluntários | Corrigido. Devolve 60 de 60 |
| 6 | O serviço de doações não limitava conexões com o banco | Sob carga, poderia esgotar as conexões do RDS micro | Limite de 10 por réplica, 40 no teto do HPA |
| 7 | O evento da doação é enviado em segundo plano, sem nova tentativa nem encerramento gracioso | Uma doação aprovada pode ficar sem evento se o SQS falhar ou o pod parar | Reduzido: três tentativas, espera no desligamento e log `EVENTO_PERDIDO` com o id. Ainda há perda se o SQS ficar fora por mais tempo ou o pod morrer à força. Garantia total exige tabela de saída: decidir com Heloísa |
| 8 | `amount` não é validado e um `donor_name` com mais de 100 caracteres gera erro 500 | Aceita valor negativo. Erro do cliente consome o orçamento de erro do Gustavo | Corrigido. Entrada inválida recebe 400 |
| 9 | O PR de release criado pelo `GITHUB_TOKEN` não dispara a CI | A versão chega ao merge sem verificação própria | **Aberto.** Rodar a CI manualmente na branch de release |
| 10 | A `main` só tem proteção contra exclusão e force push | O Argo CD observa a `main`, então um push direto vira deploy | **Aberto.** Gabriel precisa exigir PR, revisão e o check `validate` |
| 11 | O pod parava de aceitar conexões antes de sair do balanceador | Risco de erro a cada deploy | Corrigido com pausa de 5 s e encerramento gracioso. Zero falhas nas trocas de versão da simulação |
| 12 | Se a imagem de uma release não existe, o Job de schema prende a sincronização por até 300 s | Os serviços seguem na versão anterior, mas a correção espera | Contornado: `argocd app terminate-op solidarytech` depois do revert |

## Antes de tudo: confirmar a limpeza de 19/12

A remoção dos 26 recursos nunca foi confirmada. Se ela falhou, o laboratório custa cerca de US$ 6 por dia e pode ter passado dos US$ 50 de crédito. No CloudShell da Academy, em us-east-1, com o arquivo enviado:

```bash
bash varredura.sh
```

O script só lê. Se listar algo, conferir o estado guardado na VPS e repetir o `destroy` por ele. Não apagar pelo console sem antes comparar com o estado.

## Próximo ensaio na Academy

Serve para confirmar as tags nos nós, medir o consumo no EKS e gravar evidências. Não cobre OIDC nem Pod Identity.

Regras do Learner Lab que afetam o plano: orçamento de US$ 50, com perda do ambiente se for ultrapassado; sessão de quatro horas; no fim da sessão só as instâncias EC2 param, e RDS, balanceador e NAT continuam cobrando. O gasto exibido no painel pode atrasar de 8 a 12 horas.

1. Rodar pela VPS usada em 19/12. Os scripts exigem Linux, e o estado do Terraform precisa sobreviver à sessão. O CloudShell não serve para isso: ele encerra por inatividade e pode perder o estado.
2. Construir as imagens com o código da `main` e rodar `scripts/lab-images.sh`, que publica com a `tag` de `gitops/academy/values.yaml`. Trocar a tag a cada mudança nos serviços.
3. Conferir 27 criações no plano e seguir o [roteiro do ensaio](ensaio-academy.md).
4. Com o cluster no ar, guardar as tags das instâncias e o consumo sob carga:

```bash
aws ec2 describe-instances --filters Name=tag:Project,Values=SolidaryTech --query 'Reservations[].Instances[].[InstanceId,Tags[?Key==`CostCenter`]|[0].Value]' --output table
kubectl -n solidarytech top pods
```

5. Reservar a última hora para o `destroy` e terminar com `bash finops/varredura.sh`.

## Janela de integração em conta compatível

Sem essa conta, OIDC, Pod Identity e o fluxo da plataforma principal ficam demonstrados pela [simulação](../simulacao/README.md), identificada como tal no relatório e no vídeo.

A Academy não serve para esta parte: no ensaio, ela não forneceu a função de Pod Identity e negou o uso da LabRole. Requisitos: conta com permissão para IAM, orçamento aprovado e cerca de quatro horas. A plataforma custa por volta de US$ 0,30 por hora.

1. **Preparar.** Integrar o PR. Definir `budget_email` e aplicar `bootstrap`. Aplicar `platform` com `admin_ip` do executor. Seguir o [guia de operação](operacao.md).
2. **OIDC.** Definir no GitHub as variáveis `AWS_PUBLISH_ROLE`, `AWS_REGION` e `AWS_ENABLED=true` e disparar a CI na `main`. Evidência: job `publish` verde e as três imagens no ECR com a tag do commit.
3. **Entrega.** Aplicar `addons` com `enable_sync=false`, integrar o PR de release com os identificadores do ambiente e então ligar `enable_sync=true`. Evidência: Argo CD `Synced` e `Healthy`.
4. **Pod Identity.** Fazer uma doação e um cadastro de voluntário pela API e conferir no serviço real:

```bash
aws eks list-pod-identity-associations --cluster-name solidarytech-fiap5 --query 'associations[].[namespace,serviceAccount]' --output table
kubectl -n solidarytech get deploy donation volunteer -o yaml | grep -cE 'AWS_ACCESS_KEY_ID|_ENDPOINT' # esperado: 0
aws sqs receive-message --queue-url "$QUEUE_URL" --wait-time-seconds 10
aws dynamodb scan --table-name SolidaryTechVolunteers --max-items 5
```

5. **Rollback.** Reverter o PR de release, aguardar o Argo CD e repetir a consulta das doações.
6. **Encerrar.** Seguir a ordem do guia e terminar com `AWS_ENABLED=false`. Conferir com `bash finops/varredura.sh solidarytech-fiap5`.

Na mesma janela cabem as evidências das outras frentes: painel e alertas (Gustavo), trace da doação (Heloísa) e restauração (Susana). O grupo precisa escolher data, conta e quem paga.
