# Roteiro de vídeo • Frentes 01 e 04

João e Gabriel • cerca de 6 minutos dentro dos 20 do grupo

**Regra:** toda cena simulada leva na tela a tarja **“Simulação: Moto e kind, sem conta AWS”**, e quem narra diz isso. O enunciado e a banca podem perguntar, e a resposta honesta já está pronta no relatório.

| # | Cena | Tipo | O que mostrar | Fala sugerida | Tempo |
|---|---|---|---|---|---|
| 1 | Arquitetura | Explicação | Diagrama e pastas `terraform/` e `gitops/` | “A infraestrutura nasce do Terraform e a aplicação, do Git. Ninguém publica pelo console.” | 0:45 |
| 2 | Cluster na Academy | **Real** | `kubectl get nodes`, `top pods` e tags das instâncias | “Este é o EKS no laboratório da AWS, com as três tags de custo nos nós.” | 0:50 |
| 3 | Deploy e rollback na Academy | **Real** | Argo CD, commit novo, `git revert` e doação aprovada depois | “A versão muda com um commit e volta com outro.” | 1:00 |
| 4 | Por que simulamos | Explicação | Trecho do ensaio com a recusa da LabRole | “A Academy não libera Pod Identity nem criação de roles. Construímos e testamos em simulação.” | 0:25 |
| 5 | OIDC | **Token real**, decisão simulada | Resumo do job `oidc` no workflow **Simulação** | “O token é emitido pelo GitHub e a assinatura é conferida. A regra da role aceita a main e recusa pull request, outra branch e outro repositório.” | 0:45 |
| 6 | Pod Identity | Simulação | `pod-identity.txt`: credencial temporária e três acessos negados | “Nenhum pod tem chave fixa. O serviço de voluntários não consegue usar a fila.” | 0:45 |
| 7 | Release, defeito e rollback | Simulação | `release-rollback.txt` | “Trocamos a versão com tráfego e sem falhas. A versão com defeito não derrubou o serviço.” | 0:45 |
| 8 | HPA e FinOps | Simulação e medição | `hpa.txt`, tabela de rightsizing e projeção | “Reduzimos a reserva de memória pela metade. A maior economia é não deixar o ambiente ligado.” | 0:45 |

## Antes de gravar

- Cenas 2 e 3: seguir o [próximo ensaio na Academy](fechamento-frente01.md#próximo-ensaio-na-academy). Se o ensaio não ocorrer, usar o registro de 19/12 e dizer a data.
- Cenas 5 a 8: em **Actions → Simulação**, abrir a execução mais recente. O resumo da página já traz as saídas. Para gravar ao vivo, usar **Run workflow** depois do merge na `main`.
- Esconder número da conta, credenciais, e-mails e abas pessoais.
