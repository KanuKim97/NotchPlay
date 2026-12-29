(async () => {
  const page = new URL(location.href);
  const parts = page.pathname.split('/');
  const id = page.pathname === '/watch' ? page.searchParams.get('v') :
    ['shorts','live','embed'].includes(parts[1]) ? parts[2] : null;
  const players = [...document.querySelectorAll('video')].filter(v => v.readyState >= 1 && !v.ended);
  const video = document.pictureInPictureElement || players.find(v => !v.paused && v.getClientRects().length) ||
    players.find(v => !v.paused) || players.find(v => v.getClientRects().length);
  if (page.protocol !== 'https:' || !['www.youtube.com','youtube.com','m.youtube.com','music.youtube.com'].includes(page.hostname) ||
      !id || !/^[\w-]{11}$/.test(id) || !video) {
    alert('YouTube 동영상 재생 페이지에서 눌러 주세요.');
    return;
  }
  const ad = () => video.closest('.ad-showing,.ad-interrupting');
  if (ad()) {
    alert('광고가 끝난 후 다시 눌러 주세요.');
    return;
  }
  const endpoint = 'notchplay-dev://play';
  const resume = !video.paused;
  const fields = new URLSearchParams({
    v:id, t:String(Number.isFinite(video.duration) ? Math.floor(video.currentTime) : 0),
    play:resume ? '1':'0', muted:video.muted ? '1':'0',
    volume:String(Math.round(video.volume*100)), rate:String(video.playbackRate)
  });
  let box;
  try {
    const spki = Uint8Array.from(atob('__PUBLIC_KEY__'), c => c.charCodeAt(0));
    const key = await crypto.subtle.importKey('spki',spki,{name:'RSA-OAEP',hash:'SHA-256'},false,['encrypt']);
    const sealed = await crypto.subtle.encrypt('RSA-OAEP',key,new TextEncoder().encode(endpoint+'?'+fields));
    box = btoa(String.fromCharCode(...new Uint8Array(sealed)))
      .replace(/\+/g,'-').replace(/\//g,'_').replace(/=+$/,'');
  } catch {
    alert('안전하게 연결하지 못했습니다. NotchPlay의 브라우저 연결 설정에서 북마크를 다시 등록하세요.');
    return;
  }
  if (location.href !== page.href || !video.isConnected || video.ended || ad()) return;
  video.pause();
  try {
    if (document.pictureInPictureElement === video && document.exitPictureInPicture)
      document.exitPictureInPicture().catch(()=>{});
    else if (video.webkitPresentationMode === 'picture-in-picture')
      video.webkitSetPresentationMode('inline');
    location.href = endpoint + '?box=' + box;
  } catch {
    if (resume) video.play().catch(()=>{});
    alert('NotchPlay를 먼저 실행한 뒤 다시 시도해 주세요.');
  }
})();
