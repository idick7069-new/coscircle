'use strict';
(() => {

  const copy={
    qr:['在自己的名片打開 QRCode，把手機遞給剛認識的同好。','對方掃描後看見你的名片；送出戳友時，留一句方便場後辨認的自我介紹。','對方確認邀請後成為戳友，名單保留當時的介紹與相遇場次。'],
    map:['查看同活動中，自己有權限看見的同好位置與狀態。','切換出角圖片：原來扣扣今天出後藤一里！角色名稱也一起顯示。','先看看對方狀態是否方便，再發出「我要認親」，讓對方知道你想打招呼。','在 App 內查看步行路線，依現場狀況走向夥伴；方向訊號變動不會取消路線。','先和朋友建立或加入小圈圈，在地圖右上角的篩選選單選「僅顯示小圈圈」。','地圖留下你有權限看見的圈內夥伴，更容易在場次裡找到自己人。']
  };
  const reduced=matchMedia('(prefers-reduced-motion: reduce)');
  const hero = document.querySelector('[data-hero-carousel]');
  if (hero) initHeroCarousel(hero);

  function initHeroCarousel(carousel) {
    const slides = [...carousel.querySelectorAll('[data-carousel-slide]')];
    if (slides.length < 2) return;
    const viewport = carousel.querySelector('[data-carousel-window]');
    const position = carousel.querySelector('[data-carousel-position]');
    const announcement = carousel.querySelector('[data-carousel-announcement]');
    const toggle = carousel.querySelector('[data-carousel-toggle]');
    const intervalMs = 10_000;
    let index = Math.floor(Math.random() * slides.length);
    let visible = false;
    let hovering = false;
    let paused = false;
    let pointer = null;
    let timer;
    let transition;

    function show() {
      slides.forEach((slide, i) => slide.setAttribute('aria-hidden', String(i !== index)));
      position.textContent = `${index + 1} / ${slides.length}`;
    }

    function updateTimer() {
      clearTimeout(timer);
      if (visible && !paused && !hovering && !pointer && !document.hidden &&
          !carousel.contains(document.activeElement) && !reduced.matches) {
        timer = setTimeout(() => move(1), intervalMs);
      }
    }

    function move(direction, manual = false) {
      transition?.cancel();
      index = (index + direction + slides.length) % slides.length;
      show();
      if (!reduced.matches && slides[index].animate) {
        transition = slides[index].animate([
          { opacity: 0.5, transform: `translateX(${direction * 26}px)` },
          { opacity: 1, transform: 'translateX(0)' },
        ], { duration: 210, easing: 'ease-out' });
      }
      if (manual) announcement.textContent = `第 ${index + 1} 段，共 ${slides.length} 段`;
      updateTimer();
    }

    function endDrag(event, cancelled = false) {
      if (pointer?.id !== event.pointerId) return;
      const x = event.clientX - pointer.x;
      const y = event.clientY - pointer.y;
      const threshold = Math.min(72, viewport.clientWidth * 0.18);
      const swipe = !cancelled && Math.abs(x) >= threshold && Math.abs(x) > Math.abs(y);
      pointer = null;
      viewport.classList.remove('is-dragging');
      viewport.style.removeProperty('--hero-story-drag');
      if (viewport.hasPointerCapture(event.pointerId)) viewport.releasePointerCapture(event.pointerId);
      if (swipe) move(x < 0 ? 1 : -1, true);
      else updateTimer();
    }

    viewport.addEventListener('pointerdown', event => {
      if (!event.isPrimary || event.button !== 0 || pointer) return;
      transition?.cancel();
      pointer = { id: event.pointerId, x: event.clientX, y: event.clientY };
      viewport.setPointerCapture(event.pointerId);
      viewport.classList.add('is-dragging');
      updateTimer();
    });
    viewport.addEventListener('pointermove', event => {
      if (pointer?.id !== event.pointerId) return;
      const dx = event.clientX - pointer.x;
      const dy = event.clientY - pointer.y;
      if (Math.abs(dx) <= Math.abs(dy)) return;
      viewport.style.setProperty('--hero-story-drag', `${Math.max(-80, Math.min(80, dx))}px`);
    });
    viewport.addEventListener('pointerup', endDrag);
    viewport.addEventListener('pointercancel', event => endDrag(event, true));
    viewport.addEventListener('lostpointercapture', event => endDrag(event, true));
    viewport.addEventListener('mouseenter', () => { hovering = true; updateTimer(); });
    viewport.addEventListener('mouseleave', () => { hovering = false; updateTimer(); });
    carousel.addEventListener('focusin', updateTimer);
    carousel.addEventListener('focusout', () => queueMicrotask(updateTimer));
    carousel.addEventListener('keydown', event => {
      if (event.key !== 'ArrowLeft' && event.key !== 'ArrowRight') return;
      event.preventDefault();
      move(event.key === 'ArrowRight' ? 1 : -1, true);
    });
    carousel.querySelector('[data-carousel-prev]').addEventListener('click', () => move(-1, true));
    carousel.querySelector('[data-carousel-next]').addEventListener('click', () => move(1, true));

    function syncToggle() {
      toggle.hidden = reduced.matches;
      toggle.textContent = paused ? '繼續輪播' : '暫停輪播';
      updateTimer();
    }
    toggle.addEventListener('click', () => { paused = !paused; syncToggle(); });
    document.addEventListener('visibilitychange', updateTimer);
    reduced.addEventListener('change', syncToggle);
    new IntersectionObserver(([entry]) => {
      visible = entry.isIntersecting;
      updateTimer();
    }).observe(viewport);

    viewport.classList.add('is-interactive');
    show();
    carousel.querySelector('[data-carousel-controls]').hidden = false;
    syncToggle();
  }

  document.querySelectorAll('[data-story]').forEach(story=>{
    const buttons=[...story.querySelectorAll('.story-steps button')];
    const play=story.querySelector('.story-play');
    const track=document.createElement('div');
    track.className='scroll-story';
    track.style.setProperty('--story-count',String(buttons.length));
    story.before(track);track.append(story);
    play.textContent='下一步 ↓';play.setAttribute('aria-label','下一步');
    const hint=document.createElement('p');hint.className='scroll-hint';hint.textContent='往下捲看下一步，往上捲回看';
    play.after(hint);
    let pending=false;
    function show(index){
      story.dataset.step=String(index);
      play.textContent=index===buttons.length-1?'繼續往下 ↓':'下一步 ↓';
      play.setAttribute('aria-label',index===buttons.length-1?'繼續往下':'下一步');
      buttons.forEach((b,i)=>b.setAttribute('aria-pressed',String(i===index)));
      story.querySelector('.story-copy').textContent=copy[story.dataset.story][index];
      story.querySelectorAll('[data-frame]').forEach(frame=>{
        const selected=Number(frame.dataset.frame)===index;
        frame.classList.toggle('is-active',selected);
        frame.setAttribute('aria-hidden',String(!selected));
        frame.querySelectorAll('a').forEach(a=>a.tabIndex=selected?0:-1);
      });
      // Hidden transition phones must not take keyboard focus.
      if(story.dataset.story==='qr'){
        story.querySelectorAll('.qr-owner a').forEach(a=>a.tabIndex=index===2?-1:0);
        story.querySelectorAll('.qr-scanner a').forEach(a=>a.tabIndex=index===1?0:-1);
        story.querySelector('.qr-owner').setAttribute('aria-hidden',String(index===2));
        story.querySelectorAll('.qr-success a').forEach(a=>a.tabIndex=index===2?0:-1);
        story.querySelector('.qr-scanner').setAttribute('aria-hidden',String(index!==1));
        story.querySelector('.qr-success').setAttribute('aria-hidden',String(index!==2));
      }
    }
    function selectFromScroll(){
      pending=false;
      const bounds=track.getBoundingClientRect();
      const travel=Math.max(1,track.offsetHeight-story.offsetHeight);
      const progress=Math.max(0,Math.min(1,-bounds.top/travel));
      const index=Math.min(buttons.length-1,Math.floor(progress*buttons.length));
      if(index!==Number(story.dataset.step))show(index);
      const active=bounds.top<innerHeight && bounds.bottom>0;
      story.classList.toggle('is-playing',active && !reduced.matches);
      track.style.setProperty('--story-progress',String(progress));
    }
    function schedule(){if(!pending){pending=true;requestAnimationFrame(selectFromScroll);}}
    function moveTo(index){
      const travel=Math.max(1,track.offsetHeight-story.offsetHeight);
      const progress=index===0?0:(index+0.25)/buttons.length;
      window.scrollTo({top:window.scrollY+track.getBoundingClientRect().top+travel*progress,
        behavior:reduced.matches?'instant':'smooth'});
    }
    buttons.forEach((b,i)=>b.addEventListener('click',()=>moveTo(i)));
    play.addEventListener('click',()=>{
      const next=Number(story.dataset.step)+1;
      if(next<buttons.length)moveTo(next);
      else window.scrollTo({top:window.scrollY+track.getBoundingClientRect().bottom,behavior:reduced.matches?'instant':'smooth'});
    });
    window.addEventListener('scroll',schedule,{passive:true});
    window.addEventListener('resize',schedule);
    reduced.addEventListener('change',schedule);
    show(0);selectFromScroll();
  });
  const stack=document.querySelector('.theme-card-stack');
  if(stack){
    const cards=[...stack.querySelectorAll('[data-card-theme]')];
    const names={midnight:'午夜像素',glow:'冷調微光',daylight:'白晝像素'};
    function pick(theme){
      if(!Object.hasOwn(names,theme))return;
      const order=[theme,...cards.map(c=>c.dataset.cardTheme).filter(t=>t!==theme)];
      stack.dataset.active=theme;
      cards.forEach(card=>{card.dataset.order=String(order.indexOf(card.dataset.cardTheme));card.setAttribute('aria-pressed',String(card.dataset.cardTheme===theme));});
      document.querySelectorAll('[data-pick-theme]').forEach(b=>b.setAttribute('aria-pressed',String(b.dataset.pickTheme===theme)));
      document.getElementById('stack-theme-label').textContent='目前預覽：'+names[theme];
      const shot=document.getElementById('theme-actual-shot');
      if(shot)shot.href='/official/assets/showcase-v2/'+({midnight:'profile',glow:'profile-glow',daylight:'profile-daylight'}[theme])+'.webp';
    }
    cards.forEach(card=>card.addEventListener('click',()=>{pauseManually();const target=card.dataset.order==='0'?cards.find(c=>c.dataset.order==='1'):card;pick(target.dataset.cardTheme);}));
    document.querySelectorAll('[data-pick-theme]').forEach(b=>b.addEventListener('click',()=>{pauseManually();pick(b.dataset.pickTheme);}));
    let interval, visible=false, paused=false, hovering=false;
    const tools=document.createElement('div');tools.className='theme-autoplay';
    const toggle=document.createElement('button');toggle.type='button';toggle.textContent='暫停輪播';toggle.setAttribute('aria-pressed','false');
    const note=document.createElement('small');note.textContent='進入畫面後，每 3 秒切換一種主題';tools.append(toggle,note);
    document.getElementById('stack-theme-label').after(tools);
    function sync(){
      clearInterval(interval);
      toggle.textContent=paused?'繼續輪播':'暫停輪播';toggle.setAttribute('aria-pressed',String(paused));
      if(visible&&!paused&&!hovering&&!document.hidden&&!reduced.matches){
        interval=setInterval(()=>{const index=cards.findIndex(c=>c.dataset.cardTheme===stack.dataset.active);pick(cards[(index+1)%cards.length].dataset.cardTheme);},3000);
      }
    }
    function pauseManually(){paused=true;sync();}
    toggle.addEventListener('click',()=>{paused=!paused;sync();});
    new IntersectionObserver(entries=>{visible=entries[0].isIntersecting&&entries[0].intersectionRatio>=0.3;sync();},{threshold:[0,0.3]}).observe(stack);
    stack.addEventListener('mouseenter',()=>{hovering=true;sync();});stack.addEventListener('mouseleave',()=>{hovering=false;sync();});
    stack.addEventListener('focusin',()=>{hovering=true;sync();});stack.addEventListener('focusout',()=>{hovering=false;sync();});
    document.addEventListener('visibilitychange',sync);reduced.addEventListener('change',sync);
  }

  const creator=document.getElementById('guest-creator');
  creator?.addEventListener('toggle',()=>{if(creator.open){const frame=creator.querySelector('iframe');if(!frame.getAttribute('src'))frame.src=frame.dataset.src;}});

  const dialog = document.querySelector('.shot-lightbox');
  if (!dialog || typeof dialog.showModal !== 'function') return;
  let opener;
  document.querySelectorAll('[data-zoom]').forEach(link => link.addEventListener('click', event => {
    event.preventDefault();
    opener = link;
    const image = dialog.querySelector('img');
    image.src = link.href;
    image.alt = link.querySelector('img')?.alt || link.dataset.imageAlt || 'App 畫面預覽';
    dialog.showModal();
  }));
  dialog.querySelector('button').addEventListener('click', () => dialog.close());
  dialog.addEventListener('click', event => { if (event.target === dialog) dialog.close(); });
  dialog.addEventListener('close', () => opener?.focus());
})();
