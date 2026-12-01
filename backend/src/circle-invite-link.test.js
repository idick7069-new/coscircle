import {test} from 'node:test';
import assert from 'node:assert/strict';
import {circleInviteUrl} from './circle-invite-link.js';

test('invite URL uses public origin instead of Flutter fragment routing', () => {
  for (const base of ['https://coscircle.app/app', 'https://coscircle.app/app/', 'https://coscircle.app']) {
    assert.equal(circleInviteUrl(base, 'CC-EXAMPLE'), 'https://coscircle.app/join/CC-EXAMPLE');
  }
});
test('invitation URL escapes its path segment', () => {
  assert.equal(circleInviteUrl('https://coscircle.app/app','a/b?c'), 'https://coscircle.app/join/a%2Fb%3Fc');
});
