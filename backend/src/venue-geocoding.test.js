import test from 'node:test';
import assert from 'node:assert/strict';
import {venueQuery, venueHash, parseGeocode, requestGeocode, backfillVenueLocations, readVenueLocation, matchesStreetAddress} from './venue-geocoding.js';

const exact = {status: 'OK', results: [{types: ['premise'], geometry: {location_type: 'ROOFTOP', location: {lat: 25.03, lng: 121.56}}}]};
test('normalization reuses a venue but invalidates changed addresses', () => {
  assert.equal(venueHash(venueQuery({venue: ' Hall  A ', detailedAddress: '１２３ Road'})), venueHash(venueQuery({venue: 'hall A', detailed_address: '123 Road'})));
  assert.notEqual(venueHash(venueQuery({venue: 'A', detailedAddress: '123'})), venueHash(venueQuery({venue: 'A', detailedAddress: '124'})));
  assert.equal(venueQuery({}), '');
});
test('street addresses omit floor notes; venue-only searches remove regional labels', () => {
  assert.equal(venueQuery({detailedAddress: '臺北市大安區羅斯福路四段1號', venue: '國立臺灣大學綜合體育館 3 樓主球場'}), '國立臺灣大學綜合體育館');
  assert.equal(venueQuery({venue: '[北部]南港展覽館 一館'}), '臺北市南港區經貿二路1號');
  assert.equal(venueQuery({venue: '理想間 Fancy space 1F & B1F'}), '理想間 Fancy space');
});
test('accepts precise coordinates; rejects ambiguity, partial matches and regional centers', () => {
  assert.deepEqual(parseGeocode(exact), {status: 'success', latitude: 25.03, longitude: 121.56});
  const copy = () => structuredClone(exact);
  const partial = copy(); partial.results[0].partial_match = true;
  const broad = copy(); broad.results[0].geometry.location_type = 'APPROXIMATE';
  const many = copy(); many.results.push(many.results[0]);
  const invalid = copy(); invalid.results[0].geometry.location.lat = 200;
  for (const response of [partial, broad, many, invalid]) assert.equal(parseGeocode(response).status, 'needs_review');
  assert.deepEqual(parseGeocode({status: 'ZERO_RESULTS'}), {status: 'not_found', reason: 'zero_results'});
  assert.equal(parseGeocode({status: 'REQUEST_DENIED'}).stop, true);
});
test('request sends only venue address and handles errors without exposing credentials', async () => {
  const result = await requestGeocode('展場地址', {apiKey: 'test-secret'}, async url => {
    assert.equal(url.searchParams.get('address'), '展場地址');
    assert.equal(url.searchParams.has('latlng'), false);
    return {ok: true, json: async () => exact};
  });
  assert.equal(result.status, 'success');
  assert.deepEqual(await requestGeocode('A', {apiKey: 'secret'}, async () => {throw new Error('URL containing secret');}), {status: 'error', reason: 'network_error'});
});

function database(events, {cached = false, budget = true, lock = true} = {}) {
  const writes = [];
  const db = {
    async query(sql) {
      if (sql.includes('GET_LOCK')) return [[{acquired: lock ? 1 : 0}]];
      if (sql.includes('FROM events')) return [events];
      return [[]];
    },
    async execute(sql, values) {
      writes.push({sql, values});
      if (sql.includes('SELECT 1 AS usable')) return [cached ? [{usable: 1}] : []];
      if (sql.includes('SET attempts')) return [{affectedRows: budget ? 1 : 0}];
      return [[]];
    },
    release() { db.released = true; },
  };
  return {getConnection: async () => db, db, writes};
}
const config = {apiKey: 'fake', dailyLimit: 100};
test('shared addresses query once; failed lookup persists retry without aborting queue', async () => {
  const pool = database([{venue: 'A'}, {venue: 'A'}, {venue: 'B'}]);
  let count = 0;
  const result = await backfillVenueLocations(pool, {config, lookup: async () => {count++; return count === 1 ? {status: 'error'} : {status: 'success', latitude: 25, longitude: 121};}});
  assert.equal(count, 2);
  assert.equal(result.success, 1);
  assert.equal(result.unresolved, 1);
  const persisted = pool.writes.filter(row => row.sql.includes('INSERT INTO venue_geocodes'));
  assert.equal(persisted[0].values.at(-3), 1);
  assert.equal(persisted[1].values.at(-3), 28 * 24);
  assert.equal(pool.db.released, true);
});
test('cached, backoff, lock contention and daily limit do not consume provider requests', async () => {
  for (const options of [{cached: true}, {budget: false}, {lock: false}]) {
    const pool = database([{venue: 'A'}], options);
    const result = await backfillVenueLocations(pool, {config, lookup: async () => {assert.fail('unexpected provider request');}});
    assert.equal(result.queried, 0);
    assert.equal(pool.db.released, true);
  }
});
test('provider restriction stops batch; expired coordinates are purged independently', async () => {
  const pool = database([{venue: 'A'}, {venue: 'B'}]);
  const result = await backfillVenueLocations(pool, {config, lookup: async () => ({status: 'error', stop: true})});
  assert.equal(result.queried, 1);
  assert.equal(result.status, 'provider_blocked');
  assert.ok(pool.writes[0].sql.includes('latitude = NULL'));
});
test('location reads only current address and unexpired successful cache', async () => {
  const db = {execute: async (sql, params) => {
    assert.ok(sql.includes("status = 'success' AND expires_at > UTC_TIMESTAMP()"));
    assert.equal(params[0], venueHash('A'));
    return [[{latitude: 25, longitude: 121}]];
  }};
  assert.deepEqual(await readVenueLocation(db, {venue: 'A'}), {status: 'success', latitude: 25, longitude: 121});
  assert.deepEqual(await readVenueLocation(db, {}), {status: 'missing_address'});
});

test('partial street match requires matching city, route, house number and country', () => {
  const response = structuredClone(exact);
  const result = response.results[0];
  result.partial_match = true;
  result.address_components = [
    {long_name: '臺北市', types: ['administrative_area_level_1']},
    {long_name: '中正區', types: ['administrative_area_level_3']},
    {long_name: '汀州路三段', types: ['route']},
    {long_name: '2', types: ['street_number']},
    {long_name: '台灣', short_name: 'TW', types: ['country']},
  ];
  assert.equal(matchesStreetAddress(result, '臺北市中正區汀州路三段2號'), true);
  assert.equal(parseGeocode(response, '臺北市中正區汀州路三段2號').status, 'success');
  for (const wrong of ['臺北市汀州路三段12號', '臺南市汀州路三段2號', '臺北市汀州路二段2號', '客家文化中心']) {
    assert.equal(parseGeocode(response, wrong).reason, 'partial_match');
  }
  result.address_components.pop();
  assert.equal(matchesStreetAddress(result, '臺北市汀州路三段2號'), false);
});
test('known venue aliases reuse a single query; conflicting addresses override catalog', () => {
  assert.equal(venueQuery({venue: '花博公園 爭艷館'}), '花博爭艷館');
  assert.equal(venueQuery({venue: '花博公園爭艷館', detailedAddress: '臺南市中西區中正路12號'}), '臺南市中西區中正路12號');
  assert.equal(venueQuery({venue: '龍山文創基地 B廣場+C廣場/特製庫Cut Garage'}), '龍山文創基地');
  assert.equal(venueQuery({venue: '南港展覽館一館'}), '臺北市南港區經貿二路1號');
  assert.equal(venueQuery({venue: '南港展覽館二館 1樓'}), '臺北市南港區經貿二路2號');
  assert.notEqual(venueQuery({venue: '花博公園爭艷館對面的新場館'}), '花博爭艷館');
});

test('multiple candidates need one exact district, route and house match; duplicate exact matches stay unresolved', () => {
  const candidate = (district, number) => ({
    geometry: {location_type: 'ROOFTOP', location: {lat: 23, lng: 120}},
    partial_match: true,
    address_components: [
      {long_name: '臺南市', types: ['administrative_area_level_1']},
      {long_name: district, types: ['administrative_area_level_3']},
      {long_name: '北門路二段', types: ['route']},
      {long_name: number, types: ['street_number']},
      {long_name: '台灣', short_name: 'TW', types: ['country']},
    ],
  });
  const query = '臺南市東區北門路二段16號';
  assert.equal(parseGeocode({status: 'OK', results: [candidate('北區', '16'), candidate('东区', '16')]}, query).status, 'success');
  assert.equal(parseGeocode({status: 'OK', results: [candidate('北區', '16'), candidate('北區', '16')]}, query).reason, 'multiple_matches');
  assert.equal(parseGeocode({status: 'OK', results: [candidate('東區', '16'), candidate('東區', '16')]}, query).reason, 'multiple_matches');
  assert.equal(parseGeocode({status: 'OK', results: [candidate('北區', '16')]}, query).reason, 'partial_match');
});
