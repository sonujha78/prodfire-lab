import http from 'k6/http';
import { sleep } from 'k6';

export const options = {
  vus: 10,
  duration: '60s',
  thresholds: { http_req_failed: ['rate<0.005'], http_req_duration: ['p(95)<300'] },
};

export function setup() {
  const r = http.post('http://traefik/orders', JSON.stringify({ item: 'k6', quantity: 1 }),
    { headers: { 'Content-Type': 'application/json' } });
  return { id: r.json('id') };
}

export default function (data) {
  http.get(`http://traefik/orders/${data.id}`, { tags: { name: 'get_order' } });
  sleep(0.2);
}
