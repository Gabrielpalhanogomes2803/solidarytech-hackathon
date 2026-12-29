# Relatório • Frentes 01 e 04

João e Gabriel • SolidaryTech • Grupo 5 • situação em 29/12/2026

Cada resultado traz sua origem: **AWS** (visto na AWS Academy em 19/12), **Medição** (executado no GitHub Actions) ou **Simulação** (sem conta AWS).

## Resumo

- A infraestrutura é toda Terraform e a aplicação chega ao cluster pelo Git, com Argo CD.
- Deploy e rollback foram feitos em um EKS real, na Academy.
- A Academy não libera a criação de roles nem Pod Identity. Essa parte foi construída e testada em simulação. **Não há prova dela na AWS.**
- A plataforma ligada o mês todo custaria cerca de US$ 221,58. Usada só em janelas, 12 horas por mês, US$ 3,64.

## Frente 01 • Arquitetura e entrega

| Requisito | Resultado | Origem |
|---|---|---|
| Cluster e banco | EKS 1.35, dois nós privados, PostgreSQL criptografado e sem acesso público | AWS |
| Entrada HTTPS | Os seis alvos do ALB saudáveis | AWS |
| Deploy e rollback por Git | Três revisões no Argo CD e quatro doações preservadas | AWS |
| SQS e DynamoDB | Escrita e leitura pela VPS. Os pods usaram Moto | AWS, em parte |
| Terraform da plataforma principal | 47 recursos aplicados no simulador | Simulação |
| OIDC do GitHub | Token real com assinatura válida. A role aceita a `main` e recusa pull request, outra branch, outro repositório e o formato antigo | Token real, decisão simulada |
| Pod Identity | Sem chave fixa nos pods. Voluntários não envia à fila, não apaga itens e não lê outra tabela | Simulação |
| Release e rollback da plataforma principal | Troca v1 → v2 e volta por `git revert`, 13 s cada, com 1.801 requisições e zero falhas em cada troca. Uma release com imagem inexistente não derrubou o serviço. v1 e v2 são a mesma imagem com tags diferentes | Simulação |
| Publicação das imagens por OIDC no ECR | Não executada | Pendente |

### Problemas encontrados e corrigidos

1. A role de publicação esperava um formato de identidade que o GitHub não usa neste repositório. A AWS recusaria o login.
2. A lista de voluntários devolvia só a primeira página: 19 de 60 no teste.
3. O evento da doação podia se perder em uma falha curta do SQS ou no desligamento do pod.
4. As listagens devolviam a tabela inteira. Agora são até 100 registros por página, com próxima página no cabeçalho `Link`.
5. Os nós da Academy não recebiam as tags de custo.

A lista completa, com o que segue aberto, está no [fechamento da Frente 01](fechamento-frente01.md).

## Frente 04 • FinOps

**Tags:** `Project`, `Environment` e `CostCenter` em todas as raízes do Terraform e, por launch template, nos nós. Conferidas na VPC em 19/12. As dos nós ainda precisam ser vistas na AWS.

| Cenário | US$/mês |
|---|---:|
| 24 horas por dia | 221,58 |
| Nós t4g.medium, com imagens ARM | 209,90 |
| HPA no teto, com terceiro nó | 253,55 |
| EKS em suporte estendido | 586,58 |
| Só janelas de integração, 12 h | 3,64 |

Estimativa com preços públicos da AWS de 29/12/2026. Não é fatura.

**Rightsizing (medição):** com duas réplicas por serviço, a reserva caiu de 600m e 768Mi para 400m e 384Mi. A latência não piorou e não houve falha HTTP. A fatura não muda com os mesmos dois nós: o ganho é espaço para a observabilidade.

**HPA (simulação):** com 450 requisições por segundo, ONGs foi de 2 para 4 réplicas e voluntários, de 2 para 3. Foram 45.003 requisições sem falha. Os números de CPU são do runner e não servem para dimensionar o t3.medium.

**Recomendações:** ligar só em janelas, manter o EKS em versão com suporte padrão e destruir o ambiente ao final. Detalhes em [FinOps](../finops/README.md).

## O que falta

| Item | Responsável |
|---|---|
| Confirmar a remoção dos 26 recursos de 19/12 | Gabriel |
| Revisar e integrar os PRs #3 a #6 e proteger a `main` | Gabriel |
| Ensaio na Academy para gravar telas, ver tags nos nós e medir consumo | Gabriel e João |
| Validar OIDC, Pod Identity e ECR em conta compatível, se houver | Grupo |

## Evidências

- [Ensaio na Academy](ensaio-academy.md), 19/12
- [Medição de carga](https://github.com/Gabrielpalhanogomes2803/solidarytech-hackathon/actions/runs/52613379773)
- [Execução da simulação](https://github.com/Gabrielpalhanogomes2803/solidarytech-hackathon/actions/runs/52620028374), com o que é real e o que é simulado explicado [aqui](../simulacao/README.md)
- [Roteiro de vídeo](roteiro-video.md)
