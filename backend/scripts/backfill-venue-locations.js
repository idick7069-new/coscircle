import 'dotenv/config';
import os from 'node:os';
import {createPool} from '../src/db.js';
import {backfillVenueLocations, geocodingConfig, ensureVenueGeocodingSchema} from '../src/venue-geocoding.js';

if (!process.argv.includes('--run') || os.hostname().split('.')[0] !== 'coscircle-free-vm') {
  console.error('Run on the production VM with --run; this command never fetches event sources.');
  process.exitCode = 1;
} else if (!geocodingConfig()) {
  console.error('Geocoding configuration unavailable.');
  process.exitCode = 1;
} else {
  const db = createPool();
  try {
    await ensureVenueGeocodingSchema(db);
    const result = await backfillVenueLocations(db);
    console.log(JSON.stringify(result));
    if (['provider_blocked', 'disabled'].includes(result.status)) process.exitCode = 1;
  } catch {
    console.error('Venue backfill failed; credentials and provider responses are hidden.');
    process.exitCode = 1;
  } finally { await db.end(); }
}
