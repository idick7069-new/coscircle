import test from 'node:test';
import assert from 'node:assert/strict';
import {venueGeocodingReport} from './venue-geocoding-report.js';
import {venueHash} from './venue-geocoding.js';

test('diagnostic report counts expired success as unavailable and excludes coordinates', async () => {
  const db = {query: async sql => [sql.includes('FROM events')
    ? [{id: 1, name: '活動', venue: '場館', detailedAddress: ''}]
    : [{address_hash: venueHash('場館'), status: 'success', usable: 0, latitude: 25, longitude: 121}]]};
  const report = await venueGeocodingReport(db);
  assert.equal(report.resolvedEvents, 0);
  assert.equal(report.unresolvedEvents, 1);
  assert.equal(report.records[0].status, 'expired');
  assert.equal(report.records[0].reason, 'cache_expired');
  assert.equal(JSON.stringify(report).includes('latitude'), false);
  assert.equal(JSON.stringify(report).includes('longitude'), false);
});
