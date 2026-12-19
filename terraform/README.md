# Próxima etapa · planejamento

Comparar os custos de EKS, nós, NAT, ALB, RDS, armazenamento, tráfego e logs antes de provisionar. Confirmar região, orçamento e duração. Planejar backend S3 dedicado com criptografia, versionamento e bloqueio. Separar seu ciclo de vida do ambiente. Reservar modules/ para os módulos.

Tags obrigatórias em recursos compatíveis, inclusive os criados por controladores e grupos de nós

- Project=SolidaryTech
- Environment=Production
- CostCenter=NGO-Core

Revisar conta, região, estado e plano antes do apply. Ao encerrar, remover via GitOps os recursos que criam balanceadores, conferir a reconciliação, revisar terraform plan -destroy e executar terraform destroy somente no estado dedicado. Conferir resíduos e custos, incluindo volumes, IPs, snapshots e backend. Não apagar o estado antes da conferência.
