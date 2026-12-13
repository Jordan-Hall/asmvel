import http from 'k6/http';
import { check } from 'k6';

const base = __ENV.BASE_URL;
const startRps = Number(__ENV.START_RPS || 100);
const endRps = Number(__ENV.END_RPS || 4000);
const duration = __ENV.DURATION || '60s';
const timeout = '5s';

// Deterministic 4 KiB binary upload payload
const uploadBytes = new Uint8Array(4096);
for (let i = 0; i < uploadBytes.length; i++) uploadBytes[i] = (i * 31 + 17) & 0xff;
const uploadFile = http.file(uploadBytes.buffer, 'payload.bin', 'application/octet-stream');

function scenario(operation, share, fn) {
  return {
    executor: 'ramping-arrival-rate',
    exec: fn,
    timeUnit: '100s',
    startRate: startRps * share,
    stages: [{ duration, target: endRps * share }],
    preAllocatedVUs: Math.max(10, Math.round((160 * share) / 100)),
    maxVUs: Math.max(40, Math.round((800 * share) / 100)),
    gracefulStop: timeout,
    tags: { phase: 'load', operation },
  };
}

export const options = {
  scenarios: {
    get_list:    scenario('get_list',    35, 'getList'),
    get_show:    scenario('get_show',    20, 'getShow'),
    crud_write:  scenario('crud_write',  15, 'crudCycle'),
    file_upload: scenario('file_upload', 15, 'fileUpload'),
    json_rpc:    scenario('json_rpc',    15, 'jsonRpc'),
  },
  maxRedirects: 0,
};

const jsonHdrs = { Accept: 'application/json', 'Accept-Encoding': 'gzip', 'Content-Type': 'application/json' };

export function getList() {
  const r = http.get(`${base}/api/v1/posts`, { headers: jsonHdrs, timeout, tags: { phase: 'load' } });
  const body = r.status === 200 ? r.json() : null;
  check(r, { 'GET list 200 + eager author': () => !!(body && Array.isArray(body.data) && body.data.length === 20 && body.data[0].author) }, { phase: 'load' });
}

export function getShow() {
  const id = ((__ITER % 200) + 1);
  const r = http.get(`${base}/api/v1/posts/${id}`, { headers: jsonHdrs, timeout, tags: { phase: 'load' } });
  const body = r.status === 200 ? r.json() : null;
  check(r, { 'GET show 200': () => !!(body && body.id === id && body.author) }, { phase: 'load' });
}

export function crudCycle() {
  // Real POST -> PUT -> DELETE lifecycle against MySQL 8.4
  const c = http.post(`${base}/api/v1/posts`, JSON.stringify({
    title: `Bench Post ${__VU}-${__ITER}`,
    body: 'Created via realistic CRUD benchmark with validation and MySQL persistence.',
    author_id: ((__ITER % 10) + 1),
  }), { headers: jsonHdrs, timeout, tags: { phase: 'load' } });
  const created = c.status === 201 ? c.json() : null;
  const okC = !!(created && created.id > 0);
  check(c, { 'POST create 201': () => okC }, { phase: 'load' });
  if (!okC) return;

  const u = http.put(`${base}/api/v1/posts/${created.id}`, JSON.stringify({
    title: `Updated Post ${created.id}`,
    body: 'Updated via PUT in MySQL 8.4.',
  }), { headers: jsonHdrs, timeout, tags: { phase: 'load' } });
  check(u, { 'PUT update 200': () => u.status === 200 && u.json('updated') === true }, { phase: 'load' });

  const d = http.del(`${base}/api/v1/posts/${created.id}`, null, { headers: jsonHdrs, timeout, tags: { phase: 'load' } });
  check(d, { 'DELETE destroy 204': () => d.status === 204 }, { phase: 'load' });
}

export function fileUpload() {
  const r = http.post(`${base}/api/v1/uploads`, { file: uploadFile }, {
    headers: { Accept: 'application/json', 'Accept-Encoding': 'gzip' },
    timeout,
    tags: { phase: 'load' },
  });
  const body = r.status === 201 ? r.json() : null;
  check(r, { 'POST multipart upload 201 + sha256': () => !!(body && body.size === 4096 && body.sha256 && body.sha256.length === 64) }, { phase: 'load' });
}

export function jsonRpc() {
  const id = ((__ITER % 200) + 1);
  const r = http.post(`${base}/rpc`, JSON.stringify({
    jsonrpc: '2.0',
    method: 'posts.get',
    params: { id: String(id) },
    id: __ITER + 1,
  }), { headers: jsonHdrs, timeout, tags: { phase: 'load' } });
  const body = r.status === 200 ? r.json() : null;
  check(r, { 'POST /rpc JSON-RPC 2.0': () => !!(body && body.jsonrpc === '2.0' && body.result && body.result.id === id) }, { phase: 'load' });
}
