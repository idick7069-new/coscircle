import test from 'node:test';
import assert from 'node:assert/strict';
import {readFileSync} from 'node:fs';
import {validateMeetup} from './meetup-validation.js';

const now = new Date('2026-12-02T04:00:00.000Z');
const valid = {latitude: 25, longitude: 121, meetAt: '2026-12-02T05:00:00.000Z'};
const validate = (input, options = {}) => validateMeetup({...valid, ...input}, {now, ...options});
const rejected = (result, error) => assert.deepEqual(result, {status: 400, error});

for (const [field, limit, code] of [
  ['latitude', 90, 'invalid_latitude'],
  ['longitude', 180, 'invalid_longitude'],
]) {
  for (const value of [NaN, Infinity, -Infinity, null, undefined, '25', '', true, [], {}, limit + 0.001, -limit - 0.001]) {
    test(`${field} rejects ${String(value)} (${typeof value})`, () => {
      rejected(validate({[field]: value}), code);
    });
  }
  test(`${field} accepts zero and inclusive boundaries`, () => {
    for (const value of [0, limit, -limit]) assert.equal(validate({[field]: value}).error, undefined);
  });
}

for (const meetAt of [
  undefined, null, 1796187600000, new Date('2026-12-02T05:00:00Z'), '', 'garbage',
  '2026-12-02', '2026-12-02 05:00:00Z', '2026-12-02T05:00:00',
  '2026-12-02T05:00:00Z trailing', '2026-12-02T05:00:00+0800',
  '2026-02-29T05:00:00Z', '2024-02-30T05:00:00Z', '2100-02-29T05:00:00Z',
  '2026-04-31T05:00:00Z', '2026-00-02T05:00:00Z', '2026-13-02T05:00:00Z',
  '2026-12-00T05:00:00Z', '2026-12-32T05:00:00Z', '2026-12-02T24:00:00Z',
  '2026-12-02T05:60:00Z', '2026-12-02T05:00:60Z',
  '2026-12-02T05:00:00+24:00', '2026-12-02T05:00:00+08:60',
]) {
  test(`rejects malformed or impossible timestamp ${String(meetAt)}`, () => {
    rejected(validate({meetAt}), 'invalid_meetup_time');
  });
}

test('accepts valid leap days including century divisible by 400', () => {
  for (const year of ['2024', '2000']) {
    const meetAt = `${year}-02-29T05:00:00Z`;
    assert.equal(validate({meetAt}, {now: Date.parse(`${year}-02-29T04:00:00Z`)}).error, undefined);
  }
});

test('normalizes UTC, positive and negative offsets, and Dart fractional seconds to UTC SQL', () => {
  for (const meetAt of ['2026-12-02T05:00:00Z', '2026-12-02T13:00:00+08:00',
    '2026-12-01T23:00:00-06:00', '2026-12-02T05:00:00.000000Z']) {
    assert.deepEqual(validate({meetAt}), {meetAtSql: '2026-12-02 05:00:00'});
  }
});

test('Taipei day changes exactly at UTC 16:00 regardless of timestamp offset', () => {
  const beforeMidnight = Date.parse('2026-12-02T15:59:59.998Z');
  assert.equal(validate({meetAt: '2026-12-02T15:59:59.999Z'}, {now: beforeMidnight}).error, undefined);
  rejected(validate({meetAt: '2026-12-03T00:00:00+08:00'}, {now: beforeMidnight}), 'meetup_time_not_today');
  const midnight = Date.parse('2026-12-02T16:00:00Z');
  rejected(validate({meetAt: '2026-12-02T15:59:59.999Z'}, {now: midnight}), 'meetup_time_not_today');
  assert.equal(validate({meetAt: '2026-12-02T16:00:00.001Z'}, {now: midnight}).error, undefined);
});

test('create rejects past and equal-to-now times, accepts a future millisecond', () => {
  for (const meetAt of ['2026-12-02T03:59:59Z', now.toISOString()]) {
    rejected(validate({meetAt}), 'meetup_time_in_past');
  }
  assert.equal(validate({meetAt: '2026-12-02T04:00:00.001Z'}).error, undefined);
});

test('both yesterday and tomorrow are rejected on create and unchanged updates', () => {
  for (const meetAt of ['2026-12-01T15:59:59Z', '2026-12-02T16:00:00Z']) {
    rejected(validate({meetAt}), 'meetup_time_not_today');
    rejected(validate({meetAt}, {existingMeetAt: meetAt}), 'meetup_time_not_today');
  }
});

test('past meetup allows coordinate/description edits only when its instant is unchanged today', () => {
  const existingMeetAt = '2026-12-02T03:00:00Z';
  for (const meetAt of [existingMeetAt, '2026-12-02T11:00:00+08:00', '2026-12-02T03:00:00.000000Z']) {
    assert.deepEqual(validate({meetAt, latitude: 26, description: 'changed'}, {existingMeetAt}),
      {meetAtSql: '2026-12-02 03:00:00'});
  }
  for (const meetAt of ['2026-12-02T02:59:59Z', '2026-12-02T03:00:01Z', now.toISOString()]) {
    rejected(validate({meetAt}, {existingMeetAt}), 'meetup_time_in_past');
  }
  assert.equal(validate({}, {existingMeetAt}).error, undefined);
  rejected(validate({meetAt: existingMeetAt, longitude: null}, {existingMeetAt}), 'invalid_longitude');
});

// Exercise the actual route bodies with stubbed SQL, without starting the server or loading credentials.
const server = readFileSync(new URL('./server.js', import.meta.url), 'utf8');
const routeSource = server.slice(server.indexOf("app.post('/api/events/:eventId/meetups'"),
  server.indexOf("app.delete('/api/events/:eventId/meetups/:meetupId'"));

async function request(method, body, {owner = true, member = true, exists = true} = {}) {
  const handlers = {};
  const queries = [];
  const pool = {execute: async (sql, params) => {
    queries.push({sql, params});
    if (sql.includes('SELECT creator_user_id')) {
      return [exists ? [{creatorUserId: owner ? 7 : 8, meetAt: '2026-12-02T03:00:00Z'}] : []];
    }
    if (sql.includes('FROM circle_members')) return [member ? [{circleId: 1}] : []];
    return [{insertId: 42}];
  }};
  class FixedDate extends Date {
    constructor(...args) { super(...(args.length ? args : [now.getTime()])); }
  }
  new Function('app', 'pool', 'validateMeetup', 'eventNotifications', 'Date', routeSource)(
    {post: (_, handler) => {handlers.post = handler;}, put: (_, handler) => {handlers.put = handler;}},
    pool, validateMeetup, {meetupCreated: () => {}}, FixedDate,
  );
  const response = {statusCode: 200, status(code) {this.statusCode = code; return this;},
    json(value) {this.body = value; return this;}, end() {return this;}};
  await handlers[method]({body: {circleId: 1, ...body}, userId: 7,
    params: {eventId: '2', meetupId: '3'}}, response, error => {throw error;});
  return {response, queries};
}

test('route ACL checks precede all payload validation and prevent writes', async () => {
  for (const [method, options, status, code, count] of [
    ['post', {member: false}, 403, 'circle_membership_required', 1],
    ['put', {owner: false}, 404, 'meetup_not_found', 1],
    ['put', {exists: false}, 404, 'meetup_not_found', 1],
    ['put', {member: false}, 403, 'circle_membership_required', 2],
  ]) {
    const {response, queries} = await request(method, {}, options);
    assert.equal(response.statusCode, status);
    assert.deepEqual(response.body, {error: code});
    assert.equal(queries.length, count);
  }
});

test('both routes return 400 machine codes without writing invalid payloads', async () => {
  for (const method of ['post', 'put']) {
    for (const [payload, code] of [
      [{latitude: null}, 'invalid_latitude'], [{longitude: '121'}, 'invalid_longitude'],
      [{meetAt: '2026-02-30T05:00:00Z'}, 'invalid_meetup_time'],
      [{meetAt: '2026-12-02T16:00:00Z'}, 'meetup_time_not_today'],
      [{meetAt: '2026-12-02T02:00:00Z'}, 'meetup_time_in_past'],
    ]) {
      const {response, queries} = await request(method, {...valid, ...payload});
      assert.equal(response.statusCode, 400);
      assert.deepEqual(response.body, {error: code});
      assert.ok(queries.every(({sql}) => sql.trim().startsWith('SELECT')));
    }
  }
});

test('create persists validated UTC time and update selects stored time to allow past edits', async () => {
  const created = await request('post', {...valid, meetAt: '2026-12-02T13:00:00+08:00'});
  assert.equal(created.response.statusCode, 201);
  assert.equal(created.queries.at(-1).params[6], '2026-12-02 05:00:00');
  const updated = await request('put', {...valid, meetAt: '2026-12-02T03:00:00.000Z', description: 'edit'});
  assert.equal(updated.response.statusCode, 204);
  assert.match(updated.queries[0].sql, /DATE_FORMAT\(meet_at,/);
  assert.deepEqual(updated.queries.at(-1).params, [1, 25, 121, 'edit', '2026-12-02 03:00:00', '3', '2', 7]);
});
