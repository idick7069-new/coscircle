const TAIPEI_OFFSET_MS = 8 * 60 * 60 * 1000;
const DAY_MS = 24 * 60 * 60 * 1000;

// Date.parse alone accepts impossible calendar dates by rolling into the next month.
function parseTimestamp(value) {
  if (typeof value !== 'string') return NaN;
  const match = /^(\d{4})-(\d{2})-(\d{2})T(\d{2}):(\d{2}):(\d{2})(?:\.\d+)?(Z|[+-]\d{2}:\d{2})$/.exec(value);
  if (!match) return NaN;
  const [, yearText, monthText, dayText, hourText, minuteText, secondText, zone] = match;
  const [year, month, day, hour, minute, second] =
    [yearText, monthText, dayText, hourText, minuteText, secondText].map(Number);
  const leapYear = year % 4 === 0 && (year % 100 !== 0 || year % 400 === 0);
  const monthDays = [31, leapYear ? 29 : 28, 31, 30, 31, 30, 31, 31, 30, 31, 30, 31];
  if (year < 1 || month < 1 || month > 12 || day < 1 || day > monthDays[month - 1]
      || hour > 23 || minute > 59 || second > 59) return NaN;
  if (zone !== 'Z' && (Number(zone.slice(1, 3)) > 23 || Number(zone.slice(4, 6)) > 59)) return NaN;
  return Date.parse(value);
}

/** Validate a complete meetup write against an injected clock and optional stored UTC time. */
export function validateMeetup({latitude, longitude, meetAt}, {now, existingMeetAt} = {}) {
  const invalid = error => ({status: 400, error});
  if (typeof latitude !== 'number' || !Number.isFinite(latitude) || latitude < -90 || latitude > 90) {
    return invalid('invalid_latitude');
  }
  if (typeof longitude !== 'number' || !Number.isFinite(longitude) || longitude < -180 || longitude > 180) {
    return invalid('invalid_longitude');
  }
  const timestamp = parseTimestamp(meetAt);
  if (!Number.isFinite(timestamp)) return invalid('invalid_meetup_time');
  const nowMs = now instanceof Date ? now.getTime() : now;
  if (!Number.isFinite(nowMs)) throw new TypeError('A finite clock value is required');
  const taipeiDay = value => Math.floor((value + TAIPEI_OFFSET_MS) / DAY_MS);
  if (taipeiDay(timestamp) !== taipeiDay(nowMs)) return invalid('meetup_time_not_today');
  if (timestamp <= nowMs && timestamp !== parseTimestamp(existingMeetAt)) {
    return invalid('meetup_time_in_past');
  }
  return {meetAtSql: new Date(timestamp).toISOString().slice(0, 19).replace('T', ' ')};
}
