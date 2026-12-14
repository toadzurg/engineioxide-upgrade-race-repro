/* global process, console, setTimeout, clearTimeout */
// Opens many socket.io connections with the default transports (polling, then websocket
// upgrade) and counts the ones the server closes before or during the upgrade.
//
// Usage: node stress.mjs [url] ; env TOTAL (connections), CONCURRENCY (open at once).
import { io } from 'socket.io-client';

const url = process.argv[2] ?? 'http://127.0.0.1:3000';
const total = Number(process.env.TOTAL ?? 5000);
const concurrency = Number(process.env.CONCURRENCY ?? 200);

const counts = { ok: 0, upgraded: 0, noUpgrade: 0, xhrPollError: 0, otherError: 0 };
const reasons = new Map();

function once() {
  return new Promise((resolve) => {
    const socket = io(url, { reconnection: false, forceNew: true, timeout: 20000 });
    let done = false;
    const finish = (key, detail) => {
      if (done) return;
      done = true;
      counts[key]++;
      if (detail) reasons.set(detail, (reasons.get(detail) ?? 0) + 1);
      clearTimeout(timer);
      socket.disconnect();
      resolve();
    };
    // Leave once the upgrade to websocket is done (or after 10 s without one).
    const timer = setTimeout(() => finish('noUpgrade'), 10000);
    socket.io.engine.on('upgrade', () => {
      counts.upgraded++;
      finish('ok');
    });
    socket.on('disconnect', (reason, details) => {
      const msg = details?.message ?? details?.description?.message ?? '';
      finish(msg === 'xhr poll error' ? 'xhrPollError' : 'otherError', `${reason}: ${msg}`);
    });
    socket.on('connect_error', (err) =>
      finish(
        err.message === 'xhr poll error' ? 'xhrPollError' : 'otherError',
        `connect_error: ${err.message}`,
      ),
    );
  });
}

const start = Date.now();
let next = 0;
async function worker() {
  while (next < total) {
    next++;
    await once();
  }
}
await Promise.all(Array.from({ length: concurrency }, worker));
console.log(
  JSON.stringify({
    total,
    concurrency,
    seconds: (Date.now() - start) / 1000,
    ...counts,
    reasons: Object.fromEntries(reasons),
  }),
);
