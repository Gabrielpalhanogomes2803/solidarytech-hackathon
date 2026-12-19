set -euo pipefail
helm lint gitops/apps
helm lint gitops/academy
grep -Eq '^ *version += "1\.35"$' terraform/academy-eks/eks.tf
for s in donation ngo; do cmp "$s-service/db/init.sql" "gitops/apps/files/$s.sql"; done
helm template solidarytech gitops/apps --namespace solidarytech | python3 -c '
import sys,yaml
docs=list(filter(bool,yaml.safe_load_all(sys.stdin)))
for kind in ["Deployment","Service","HorizontalPodAutoscaler"]:
    assert {r["metadata"]["name"] for r in docs if r["kind"]==kind}=={"ngo","donation","volunteer"}
assert not any(r["kind"]=="Secret" for r in docs)
assert len([r for r in docs if r["kind"]=="ExternalSecret"])==2
print(len(docs),"objetos renderizados")
'
