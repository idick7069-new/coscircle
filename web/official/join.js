(() => {
  'use strict';
  const match = /^\/join\/([A-Za-z0-9_-]{4,80})$/.exec(location.pathname);
  if (!match) {
    document.getElementById('message').textContent = '邀請連結格式不正確，請向朋友索取新的邀請。';
    return;
  }
  const code = match[1];
  const web = document.getElementById('open-web');
  web.href = '/app/#/join/' + code;
  web.hidden = false;
  document.getElementById('invite-code').textContent = '邀請碼：' + code;
  const app = document.getElementById('open-app');
  // A user gesture lets the OS decide whether the verified app is installed.
  app.href = /iPhone|iPad|iPod/.test(navigator.userAgent) ||
      (navigator.platform === 'MacIntel' && navigator.maxTouchPoints > 1)
    ? 'coscircle:///join/' + code
    : 'https://coscircle.app/join/' + code;
  if (/Android/i.test(navigator.userAgent)) {
    app.href = 'intent://coscircle.app/join/' + code +
      '#Intent;scheme=https;package=com.hikakineame.coscircle;S.browser_fallback_url=' +
      encodeURIComponent('https://coscircle.app/app/#/join/' + code) + ';end';
  }
  app.hidden = false;
})();
