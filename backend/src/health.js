import mysql from 'mysql2';
import {databaseConnectionOptions} from './db.js';

export function createDatabaseProbe({
  connect = options => mysql.createConnection(options),
  options,
  timeoutMs = 2000,
} = {}) {
  return () => new Promise(resolve => {
    let connection;
    let settled = false;
    const finish = healthy => {
      if (settled) return;
      settled = true;
      clearTimeout(deadline);
      connection?.destroy();
      resolve(healthy);
    };
    const deadline = setTimeout(() => finish(false), timeoutMs);
    try {
      connection = connect({...(options ?? databaseConnectionOptions()), connectTimeout: Math.min(timeoutMs, 1000)});
      // A deadline covers connection setup as well as the query; nothing queues
      // in the application's pool while MySQL is unavailable.
      connection.on('error', () => finish(false));
      connection.query({sql:'SELECT 1 AS ready', timeout:timeoutMs}, (error, rows) => {
        finish(!error && Number(rows?.[0]?.ready) === 1);
      });
    } catch {
      finish(false);
    }
  });
}

export function createHealthHandler({probe = createDatabaseProbe(), cacheMs = 1000, now = () => performance.now()} = {}) {
  let inFlight;
  let cached;
  async function status() {
    if (inFlight) return inFlight;
    if (cached && now() < cached.expiresAt) return cached.healthy;
    inFlight = Promise.resolve().then(probe).then(Boolean, () => false).then(healthy => {
      cached = {healthy, expiresAt:now() + cacheMs};
      return healthy;
    }).finally(() => {inFlight = undefined;});
    return inFlight;
  }
  return async (_req, res) => {
    const healthy = await status();
    res.set('Cache-Control','no-store');
    if (!healthy) res.set('Retry-After','5');
    res.status(healthy ? 200 : 503).json({
      ok:healthy, name:'CosCircle API', database:healthy ? 'ok' : 'unavailable',
    });
  };
}
