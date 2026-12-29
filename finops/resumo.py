"""Resume as amostras do docker stats e do k6 em Markdown."""
import json, sys
from collections import defaultdict
from pathlib import Path

out = Path(sys.argv[1])
start = int((out / "inicio").read_text())
stages = [("repouso", -99, 0), ("20 rps", 5, 21), ("60 rps", 27, 43), ("120 rps", 49, 66)]
unit = {"MiB": 1, "GiB": 1024, "KiB": 1 / 1024}
data, conns = defaultdict(list), []
for line in (out / "amostras.csv").read_text().splitlines():
    t, name, a, b = line.split(",")
    if name == "conexoes":
        conns.append(int(a or 0))
        continue
    used = b.split(" / ")[0]
    mem = float(used[:-3]) * unit[used[-3:]]
    for label, lo, hi in stages:
        if lo <= int(t) - start < hi:
            data[name.split("-")[-2], label].append((float(a[:-1]) * 10, mem))
print("| Serviço | Carga total | CPU média | CPU máxima | Memória máxima |\n|---|---|---|---|---|")
for svc in ("ngo", "donation", "volunteer", "db", "moto"):
    for label, *_ in stages:
        v = data.get((svc, label))
        if v:
            print(f"| {svc} | {label} | {sum(x[0] for x in v)/len(v):.0f}m | {max(x[0] for x in v):.0f}m | {max(x[1] for x in v):.0f} MiB |")
m = json.loads((out / "k6.json").read_text())["metrics"]
print("\n| Serviço | Carga total | p95 | p99 | Falhas |\n|---|---|---|---|---|")
for svc in ("ngo", "donation", "volunteer"):
    for c in ("20rps", "60rps", "120rps"):
        d, f = (m[f"{k}{{servico:{svc},carga:{c}}}"] for k in ("http_req_duration", "http_req_failed"))
        print(f"| {svc} | {c[:-3]} rps | {d['p(95)']:.1f} ms | {d['p(99)']:.1f} ms | {f['value']*100:.2f}% |")
print(f"\nRequisições: {m['http_reqs']['count']}. Iterações descartadas: {m.get('dropped_iterations', {}).get('count', 0)}. "
      f"Conexões simultâneas em donation_db, máximo amostrado: {max(conns or [0])}.")
