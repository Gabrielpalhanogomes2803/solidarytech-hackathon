# Entrega planejada

O pipeline publicará imagens imutáveis no ECR por OIDC e proporá a versão no Git. O Argo CD reconciliará os manifestos aprovados no EKS. Reverter a versão pelo Git e verificar sincronização, saúde e testes funcionais. Ainda não há cluster ou aplicação Argo CD nesta etapa.
