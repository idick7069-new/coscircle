import {pushSessionPredicate} from './user-sessions.js';
// Notifications deliberately contain no post body or invitation introduction.
export function createSocialPush(pool, send) {
  return async ({recipientId, actorId, type, postId, requestId}) => {
    if (String(recipientId) === String(actorId)) return;
    try {
      const [rows] = await pool.execute(`SELECT t.token FROM device_push_tokens t
        JOIN users recipient ON recipient.id=t.user_id JOIN users actor ON actor.id=?
        WHERE t.user_id=? AND t.social_enabled=TRUE
          AND recipient.account_status='active' AND actor.account_status='active'
          AND ${pushSessionPredicate('recipient')}
          AND (actor.is_test_account=FALSE OR recipient.is_test_account=TRUE OR recipient.is_admin=TRUE OR recipient.can_view_test_data=TRUE)
          AND NOT EXISTS(SELECT 1 FROM user_blocks b WHERE
            (b.blocker_user_id=actor.id AND b.blocked_user_id=recipient.id) OR
            (b.blocker_user_id=recipient.id AND b.blocked_user_id=actor.id))`, [actorId, recipientId]);
      if (!rows.length) return;
      const result = await send({tokens: rows.map(row => row.token), type, postId, requestId});
      if (result.invalidTokens.length) await pool.execute(
        `DELETE FROM device_push_tokens WHERE token IN (${result.invalidTokens.map(() => '?').join(',')})`, result.invalidTokens);
    } catch {
      console.warn('[push] social delivery failed', {type});
    }
  };
}

export function pushPreferences(body) {
  if (body.socialEnabled === undefined && body.eventEnabled === undefined) return null;
  if (typeof body.socialEnabled !== 'boolean' || typeof body.eventEnabled !== 'boolean') {
    throw Object.assign(new Error('invalid_push_preferences'), {status:400, code:'invalid_push_preferences'});
  }
  return [body.socialEnabled, body.eventEnabled];
}
