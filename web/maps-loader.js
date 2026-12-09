// The restricted browser key is injected on GCP, never taken from a mobile key.
// Load the SDK only when the map page requests it, not on every login/feed visit.
globalThis.coscircleLoadMaps = (() => {
  let pending;
  return () => {
    if (globalThis.google?.maps?.Map) return Promise.resolve(true);
    if (pending) return pending;
    pending = (async () => {
      try {
        const response = await fetch(new URL('maps-config.json', document.baseURI), {
          cache: 'no-store', signal: AbortSignal.timeout(10000)
        });
        if (!response.ok) return false;
        const config = await response.json();
        if (typeof config.apiKey !== 'string' || !/^AIza[\w-]+$/.test(config.apiKey)) return false;
        return await new Promise(resolve => {
          const script = document.createElement('script');
          const callback = '__coscircleMapsReady_' + Date.now();
          let finished = false;
          const finish = result => {
            if (finished) return;
            finished = true;
            clearTimeout(timeout);
            if (!result) script.remove();
            resolve(result);
          };
          const timeout = setTimeout(() => finish(false), 15000);
          globalThis[callback] = () => finish(Boolean(globalThis.google?.maps?.Map));
          script.onerror = () => finish(false);
          script.async = true;
          const query = new URLSearchParams({key:config.apiKey, callback, loading:'async', language:'zh-TW', v:'quarterly'});
          script.src = 'https://maps.googleapis.com/maps/api/js?' + query;
          document.head.appendChild(script);
        });
      } catch (_) {
        return false;
      }
    })().then(result => {
      if (!result) pending = null;
      return result;
    });
    return pending;
  };
})();
