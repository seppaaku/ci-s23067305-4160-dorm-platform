import http from 'k6/http';
import { check, sleep } from 'k6';

export const options = {
  insecureSkipTLSVerify: true,           // самоподписанный сертификат
  stages: [
    { duration: '1m', target: 5 },       // фон
    { duration: '20s', target: 120 },    // всплеск 1
    { duration: '4m', target: 120 },
    { duration: '20s', target: 5 },      // затишье
    { duration: '2m', target: 5 },
    { duration: '20s', target: 150 },    // всплеск 2
    { duration: '4m', target: 150 },
    { duration: '30s', target: 0 },      // дальше 15 минут наблюдаем scale-in
  ],
  thresholds: { http_req_failed: ['rate<0.02'] },
};

export default function () {
  const r = http.get(`${__ENV.URL}/api/items?limit=50`);
  check(r, { 'status 200': (x) => x.status === 200 });
  sleep(0.05);
}
