import grpc from 'k6/net/grpc';
import { check } from 'k6';

const target = __ENV.GRPC_ADDR || 'bench-grpc:50051';
const startRps = Number(__ENV.START_RPS || 200);
const endRps = Number(__ENV.END_RPS || 6000);
const duration = __ENV.DURATION || '45s';

const client = new grpc.Client();
client.load(['/work'], 'posts.proto');

export const options = {
  scenarios: {
    grpc_get_post: {
      executor: 'ramping-arrival-rate',
      startRate: startRps,
      timeUnit: '1s',
      stages: [{ duration, target: endRps }],
      preAllocatedVUs: 48,
      maxVUs: 60,
      tags: { phase: 'load', operation: 'grpc_get_post' },
    },
  },
};

let connected = false;

export default function () {
  if (!connected) {
    client.connect(target, { plaintext: true, timeout: '5s' });
    connected = true;
  }
  const id = (__ITER % 200) + 1;
  const res = client.invoke('realistic.PostService/GetPost', { id }, { timeout: '5s' });
  check(res, {
    'gRPC status OK': (r) => r && r.status === grpc.StatusOK,
    'gRPC valid PostReply': (r) => !!(r && r.message && Number(r.message.id) === id && r.message.authorUsername),
  }, { phase: 'load' });
}
