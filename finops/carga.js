// Jornada de carga. Dados fictícios. Uso: finops/medir.sh
import http from 'k6/http';
import { check } from 'k6';

const stage = (rate, startTime) => ({
  executor: 'constant-arrival-rate', rate, timeUnit: '1s', duration: '20s', startTime,
  preAllocatedVUs: 40, maxVUs: 150, gracefulStop: '2s', tags: { carga: `${rate}rps` },
});
export const options = {
  scenarios: { baixa: stage(20, '0s'), media: stage(60, '22s'), alta: stage(120, '44s') },
  summaryTrendStats: ['avg', 'p(95)', 'p(99)', 'max'],
  // Limiares que não derrubam a medição, só expõem cada recorte no resumo.
  thresholds: Object.fromEntries(['20rps', '60rps', '120rps'].flatMap((c) => [
    [`http_req_duration{carga:${c}}`, ['p(95)<500']],
    [`http_req_failed{carga:${c}}`, ['rate<0.001']],
  ])),
};
const json = { headers: { 'Content-Type': 'application/json' } };
const post = (url, body) => check(http.post(url, JSON.stringify(body), json), { 'criado (201)': (r) => r.status === 201 });

export default function () {
  const id = `${__VU}-${__ITER}-${Date.now()}`;
  const n = Math.random();
  // 60% doações, 20% voluntários, 20% ONGs. As listagens sem paginação ficam fora: ver finops/README.md.
  if (n < 0.6) post('http://donation:8082/donations', { ngo_id: 1, amount: 15, donor_name: `carga-${id}` });
  else if (n < 0.8) post('http://volunteer:8083/volunteers', { name: 'Carga', email: `${id}@example.org`, ngo_id: 1 });
  else post('http://ngo:8081/ngos', { name: 'Carga', email: `${id}@example.org`, cause: 'Teste', city: 'SP' });
}
