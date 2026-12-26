import http from 'k6/http';
import { check } from 'k6';

export const options = {
  scenarios: {
    orders: {
      executor: 'constant-arrival-rate',
      rate: 50,
      timeUnit: '1s',
      duration: __ENV.DURATION || '60s',
      preAllocatedVUs: 50,
      maxVUs: 300,
    },
  },
};

function uuid() {
  return 'xxxxxxxx-xxxx-4xxx-8xxx-xxxxxxxxxxxx'.replace(/x/g, () => ((Math.random() * 16) | 0).toString(16));
}

export default function () {
  const id = uuid();
  const res = http.post('http://api:8000/orders', JSON.stringify({ client_ref: id, amount: 100 }), {
    headers: { 'Content-Type': 'application/json' },
    timeout: '5s',
  });
  if (check(res, { created: (r) => r.status === 201 })) {
    console.log(`ACK ${id}`);
  }
}
