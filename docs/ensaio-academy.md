# SolidaryTech • ensaio da Frente 01 em 19/12/2026

Gabriel e João • FIAP POSTECH • Grupo 5 • us-east-1

## O que o grupo pode usar

Para desenvolvimento, siga o [README](../README.md) em uma cópia nova. Para a entrega, veja o [guia de operação](operacao.md). A infraestrutura na Academy é temporária. O encerramento elimina inclusive dados sintéticos, réplicas e imagens no ECR. Não há URL permanente. Combine uma nova janela de uso para coleta de traces e dashboards.

| Responsável | Ponto de partida |
|---|---|
| Gustavo | Usar /health e /ready. Monitorar POST /donations. As leituras de CPU abaixo são de teste leve e não comprovam SLO. |
| Heloísa | Correlacionar a doação pelo id. Instrumentar Flask e Go antes do próximo ensaio. |
| João | Conferir tags Project=SolidaryTech, Environment=Production e CostCenter=NGO-Core, constatadas na VPC. Medir custos e carga antes de redimensionar. |
| Susana | Exercitar restauração em ambiente próprio. O banco descartável da Academy não retém snapshots. |

## Resultados observados

O piloto criou e removeu 17 recursos. No segundo ensaio, o Terraform criou 26 recursos de infraestrutura e 17 de entrega. O apply da infraestrutura começou às 20h14 UTC e terminou às 20h31. O EKS levou 14min40s e os nós, 1min56s. O RDS levou 4min55s. Iniciamos a limpeza às 20h43 UTC.

- EKS 1.35, dois nós privados t3.medium Ready, PostgreSQL 18.3 criptografado e sem acesso público, três repositórios ECR. Todos os seis alvos do ALB responderam healthy. TLS com certificado efêmero validado pelo cliente e origem limitada ao endereço /32 do executor. A API EKS também permitiu esse endereço. Por padrão os endpoints ficam privados, mas os scripts do ensaio habilitam a exceção de laboratório.
- As contas do Learner Lab não forneceram função para Pod Identity. A tentativa de assumir LabRole foi negada. Os testes diretos pela VPS confirmaram escrita e leitura reais em SQS e DynamoDB. Dentro do EKS, os pods usaram Moto para esses dois serviços e RDS real para ONGs e doações. Não foram distribuídas credenciais da Academy aos pods.
- O acesso ao ECR usou a sessão da Academy na VPS. O fluxo OIDC do GitHub Actions permanece sem validação real. O controlador de Ingress da arquitetura principal foi substituído no laboratório por ALB gerenciado pelo Terraform com grupos de destino nos NodePorts.
- Argo CD instalou a aplicação do Git e executou o Job de schema antes das APIs. Os testes passaram pela entrada HTTPS. Após o rollback ficaram quatro doações APPROVED no RDS e quatro eventos no Moto. Foram conferidos o cadastro e a consulta de voluntários. Os HPAs tinham duas réplicas por serviço, teto de quatro e alvo de CPU de 70%. A última leitura foi de 1% para doações, 1% para ONGs e 2% para voluntários.

| Revisão Git | Imagem de ONGs | Argo CD | Resultado via ALB |
|---|---|---|---|
| ac174f6 | 55d70e0 | Synced / Healthy | Doações 1 e 2 aprovadas |
| 92d10a6 | ac174f6-w2, dois workers | Synced / Healthy | Doação 3 aprovada |
| ad72566 | 55d70e0 após git revert | Synced / Healthy | Doação 4 aprovada |

A versão de teste foi construída com a mesma base de ONGs e GUNICORN_CMD_ARGS definido como --workers 2. O rollback reverteu o manifesto e preservou o banco. O Argo CD acompanhou o SHA indicado pelo Terraform, sem deploy manual por kubectl. A [CI da revisão de rollback](https://github.com/Gabrielpalhanogomes2803/solidarytech-hackathon/actions/runs/50537299181) é independente deste ensaio. A exceção AWS-0039 expira em 30/01/2027 e se limita ao EKS do laboratório que usa [criptografia nativa da AWS](https://docs.aws.amazon.com/eks/latest/userguide/envelope-encryption.html).

## Como reproduzir

Usar checkout limpo e isolado, nunca uma pasta com estado existente. Os scripts são para Bash em Linux, executados na raiz. Requerem Docker, CLI AWS, Terraform, kubectl, Helm, Python 3, curl e OpenSSL. A VPS usou ferramentas em .tools e um ponteiro .tools/active-lab para uma pasta privada em memória com o arquivo credentials. Usar a sessão temporária voclabs. Não publicar esse material.

1. Revisar custos, validade das credenciais, conta e região. Criar certificado descartável e chave em .tools/lab.crt e .tools/lab.key com CN e SAN solidary.example.org. Esse nome é usado apenas pelo teste curl com resolução explícita para o ALB.
2. Executar bash scripts/lab-plan.sh e revisar plan.log de forma privada. Só prosseguir após confirmar as 27 criações exclusivas do laboratório. O ensaio de 19/12 teve 26. O launch template que marca nós e volumes foi incluído depois.
3. Executar bash scripts/lab-session.sh em sessão persistente e monitorar os logs. O script inicia a limpeza após o sinal finish ou cerca de 67 minutos após o apply. Acompanhar até confirmar a destruição e reservar tempo para correção.
4. Construir as três imagens conforme README. Executar bash scripts/lab-images.sh e bash scripts/test-academy.sh. Conferir imagens e permissões. Para reproduzir o ensaio usar fontes de serviço da revisão 55d70e0.
5. Rodar bash scripts/lab-delivery.sh sem argumento para planejar. Revisar delivery.tfplan. Para executar o plano aprovado, usar terraform -chdir=terraform/academy-delivery apply delivery.tfplan com o mesmo ambiente autenticado. Conferir a aplicação, HPAs e chamadas pelo scripts/test-alb.py. O script lab-verify.sh sincroniza o SHA passado, aguarda Healthy e faz os testes. Para a revisão intermediária publicar antes a imagem de dois workers no repositório do laboratório.
6. Sinalizar touch terraform/academy-eks/finish. Acompanhar os dois destroys. No ensaio, a revisão ausente no primeiro destroy da entrega exigiu nova execução com o SHA de rollback. A correção nos scripts guarda a revisão e verifica a remoção da entrega antes de seguir. Rodar bash scripts/lab-clean-check.sh para verificar o estado e consultar os serviços. Verificar também chaves temporárias e custos residuais.

## Limites para a entrega final

A evidência registra o ensaio técnico. Permanecem a captura de vídeo e telas conforme enunciado, revisão pelo grupo, testes de IAM por workload e OIDC em conta compatível e integração das demais frentes. A Academy usa estado local privado, sem o backend compartilhado da plataforma principal.
