// Jornada de carga. Dados fictícios. Uso: finops/medir.sh
import http from 'k6/http';
import { check } from 'k6';

// Cada serviço tem fila própria: se o Moto saturar, só voluntários sofre.
const share = { donation: 0.6, volunteer: 0.2, ngo: 0.2 };
const stages = { '20rps': 0, '60rps': 22, '120rps': 44 };
const scenarios = {}, thresholds = {};
for (const [servico, part] of Object.entries(share)) {
  for (const [carga, start] of Object.entries(stages)) {
    scenarios[`${servico}_${carga}`] = {
      executor: 'constant-arrival-rate', exec: servico, rate: Math.round(parseInt(carga) * part), timeUnit: '1s',
      duration: '20s', startTime: `${start}s`, preAllocatedVUs: 20, maxVUs: 60, gracefulStop: '2s', tags: { servico, carga },
    };
    thresholds[`http_req_duration{servico:${servico},carga:${carga}}`] = ['p(95)<500'];
    thresholds[`http_req_failed{servico:${servico},carga:${carga}}`] = ['rate<0.001'];
  }
}
export const options = { scenarios, thresholds, summaryTrendStats: ['avg', 'p(95)', 'p(99)', 'max'] };

const params = { headers: { 'Content-Type': 'application/json' } };
const post = (url, body) => check(http.post(url, JSON.stringify(body), params), { 'criado (201)': (r) => r.status === 201 });
const id = () => `${__VU}-${__ITER}-${Date.now()}`;

// As listagens sem paginação ficam fora: ver finops/README.md.
export function donation() { post('http://donation:8082/donations', { ngo_id: 1, amount: 15, donor_name: `carga-${id()}` }); }
export function volunteer() { post('http://volunteer:8083/volunteers', { name: 'Carga', email: `${id()}@example.org`, ngo_id: 1 }); }
export function ngo() { post('http://ngo:8081/ngos', { name: 'Carga', email: `${id()}@example.org`, cause: 'Teste', city: 'SP' }); }
