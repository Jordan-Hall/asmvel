import http from 'k6/http';
import grpc from 'k6/net/grpc';
import { check } from 'k6';

const profile = __ENV.ARENA_PROFILE || 'baseline11';
const base = 'http://arena-http:8080';
const echoPayload = new Uint8Array(10240);
for (let i = 0; i < echoPayload.length; i++) echoPayload[i] = i & 0xff;
const jsonSample = JSON.stringify({
  id: 42, name: "HttpArena", tags: ["alpha", "beta", "gamma", "delta"],
  nested: { nums: [1, 2, 3, 4, 5, 6, 7, 8], ok: true, pi: 3.141592653589793 }
});

const gclient = new grpc.Client();
if (profile === 'unary-grpc') gclient.load(['/work'], 'benchmark.proto');
let gconn = false;

export const options = {
  vus: profile === 'unary-grpc' ? 24 : 64,
  duration: '10s',
};

export default function () {
  if (profile === 'baseline11') {
    const r = http.get(`${base}/baseline11?a=123&b=456`);
    check(r, { 'ok': (x) => x.status === 200 && x.body === '579' });
  } else if (profile === 'json') {
    const r = http.post(`${base}/json?k=3`, jsonSample, { headers: { 'Content-Type': 'application/json' } });
    check(r, { 'ok': (x) => x.status === 200 && x.json('nested.nums.0') === 3 });
  } else if (profile === 'json-comp') {
    const r = http.get(`${base}/json/50?m=3`, { headers: { 'Accept-Encoding': 'gzip' } });
    check(r, { 'ok': (x) => x.status === 200 && (x.headers['Content-Encoding'] || '').toLowerCase() === 'gzip' && x.json('count') === 50 });
  } else if (profile === 'echo-10k') {
    const r = http.post(`${base}/echo`, echoPayload.buffer, { headers: { 'Content-Type': 'application/octet-stream' }, responseType: 'binary' });
    check(r, { 'ok': (x) => x.status === 200 && x.body.byteLength === 10240 });
  } else if (profile === 'static') {
    const r = http.get(`${base}/static/analytics.js`, { headers: { 'Accept-Encoding': 'gzip' } });
    check(r, { 'ok': (x) => x.status === 200 && (x.headers['Content-Encoding'] || '').toLowerCase() === 'gzip' });
  } else if (profile === 'unary-grpc') {
    if (!gconn) { gclient.connect('arena-grpc:50051', { plaintext: true }); gconn = true; }
    const r = gclient.invoke('benchmark.BenchmarkService/GetSum', { a: 17, b: 25 });
    check(r, { 'ok': (x) => x && x.status === grpc.StatusOK && x.message && x.message.result === 42 });
  }
}
