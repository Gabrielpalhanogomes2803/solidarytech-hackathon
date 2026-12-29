"""Projeção mensal da plataforma em us-east-1. Uso: python3 finops/forecast.py
Preços sob demanda das listas públicas da AWS, consultadas em 29/12/2026, sem impostos nem créditos.
https://pricing.us-east-1.amazonaws.com/offers/v1.0/aws/index.json"""
H = 730  # horas por mês
P = dict(eks=0.10, eks_ext=0.50, t3=0.0416, t3a=0.0376, t4g=0.0336, gp3=0.08, nat=0.045, nat_gb=0.045,
         ip=0.005, alb=0.0225, lcu=0.008, rds=0.016, rds_t3=0.018, rds_gb=0.115, secret=0.40, kms=1.0,
         ecr_gb=0.10, az_gb=0.02, rru=0.125 / 1e6)

def platform(node="t3", nodes=2, hours=H, nat_gb=20, az_gb=20, lcu=1):
    """terraform/platform + addons + bootstrap. nat_gb, az_gb e lcu são premissas de uso."""
    f = hours / H
    return [
        ("EKS, plano de controle em suporte padrão", P["eks"] * hours),
        (f"{nodes} nós {node}.medium", nodes * P[node] * hours),
        (f"Volumes dos nós, {nodes} x 20 GB gp3", nodes * 20 * P["gp3"] * f),
        (f"NAT Gateway e {nat_gb} GB processados", P["nat"] * hours + nat_gb * P["nat_gb"] * f),
        ("IPv4 públicos, 1 do NAT e 2 do ALB", 3 * P["ip"] * hours),
        (f"ALB e média de {lcu} LCU", (P["alb"] + lcu * P["lcu"]) * hours),
        ("RDS db.t4g.micro, 20 GB, uma zona", P["rds"] * hours + 20 * P["rds_gb"] * f),
        ("Secrets Manager (3) e KMS (2 chaves)", (3 * P["secret"] + 2 * P["kms"]) * f),
        (f"ECR 1 GB e {az_gb} GB entre zonas", (P["ecr_gb"] + az_gb * P["az_gb"]) * f),
    ]

def total(**k):
    return sum(v for _, v in platform(**k))

if __name__ == "__main__":
    base = total()
    print("| Item | US$/mês |\n|---|---:|")
    for name, value in platform():
        print(f"| {name} | {value:.2f} |")
    print(f"| **Total** | **{base:.2f}** |\n")
    print("| Cenário | US$/mês | Diferença |\n|---|---:|---:|")
    for name, value in [
        ("Atual, 24x7 com t3.medium", base),
        ("Nós t3a.medium", total(node="t3a")),
        ("Nós t4g.medium (exige imagens ARM)", total(node="t4g")),
        ("HPA no teto, com terceiro nó", total(nodes=3)),
        ("Versão do EKS em suporte estendido", base + P["eks_ext"] * H),
        ("Só janelas de integração, 12 h no mês", total(hours=12)),
    ]:
        print(f"| {name} | {value:.2f} | {value - base:+.2f} |")
    lab = P["eks"] + 2 * P["t3"] + P["nat"] + P["ip"] + P["rds_t3"]
    print(f"\nLaboratório da Academy sem a camada de entrega: US$ {lab:.4f}/h, US$ {lab * 24:.2f}/dia. "
          f"Dez dias esquecido: US$ {lab * 240:.2f}.")
    items, size = 100_000, 200
    scan = items * size / 4096 / 2 * P["rru"] * 1e6
    print(f"\nGET /volunteers/{{ngo_id}} com Scan: {items} itens de {size} bytes custam US$ {scan:.0f} por milhão de consultas.")
