const {test} = require('node:test');
const assert = require('node:assert/strict');
const fs = require('node:fs');
const vm = require('node:vm');
const script = fs.readFileSync(__dirname + '/../../web/official/join.js', 'utf8');
function run(pathname, userAgent = 'iPhone') {
  const elements = {};
  vm.runInNewContext(script, {location:{pathname},navigator:{userAgent},document:{getElementById(id) {return elements[id] ??= {hidden:true};}}});
  return elements;
}
test('web fallback preserves invitation without automatic membership or redirects', () => {
  const e = run('/join/CC-EXAMPLE');
  assert.equal(e['open-web'].href, '/app/#/join/CC-EXAMPLE');
  assert.equal(e['open-app'].href, 'coscircle:///join/CC-EXAMPLE');
});
test('Android intent pins package and has invite-preserving browser fallback', () => {
  const e = run('/join/CC-EXAMPLE','Android');
  assert.match(e['open-app'].href,/package=com.hikakineame.coscircle/);
  assert.match(decodeURIComponent(e['open-app'].href),/browser_fallback_url=https:\/\/coscircle.app\/app\/#\/join\/CC-EXAMPLE/);
});
test('invalid invitations expose no active join controls', () => {
  for (const path of ['/join/x', '/join/a%22onclick', '/join/ABCD/extra']) {
    const e = run(path);
    assert.match(e.message.textContent,/格式不正確/);
    assert.equal(e['open-web'],undefined);
  }
});
