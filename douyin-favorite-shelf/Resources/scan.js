// Read the selected list on the user's profile. Never scan a feed or the whole document.
(() => {
  if (location.hostname !== 'www.douyin.com' || location.pathname !== '/user/self') {
    return {error: '请先在抖音打开自己的个人主页，再点收藏或喜欢。'};
  }
  const source = window.shelfSource;
  const visible = el => el && el.getClientRects().length > 0;
  const marker = source === '收藏' ? 'collect' : 'like';
  const direct = [...document.querySelectorAll('[data-e2e]')].find(el => {
    const tag = el.getAttribute('data-e2e');
    return ['user-' + marker + '-list','user-' + marker + '-video-list',source === '收藏' ? 'user-favorite-list' : 'user-like-list'].includes(tag) && visible(el);
  });
  const root = direct || window.shelfList;
  if (!visible(root) || !root.isConnected || (!direct && window.shelfConfirmedSource !== source)) {
    return {error: '请点「选定列表」，再点收藏或喜欢列表中的一个作品封面。'};
  }
  const rows = [];
  for (const a of root.querySelectorAll('a[href]')) {
    const u = new URL(a.href,location.href);
    if (u.hostname !== 'www.douyin.com' || !/^\/(video|note)\/\d+\/?$/.test(u.pathname)) continue;
    const img = a.querySelector('img');
    const title = (img?.alt || a.getAttribute('aria-label') || a.innerText || '').trim().slice(0,500);
    rows.push({url:u.origin + u.pathname.replace(/\/$/,''),title});
  }
  let scroller = root;
  while (scroller && !(scroller.scrollHeight > scroller.clientHeight + 5 &&
    /auto|scroll|overlay/.test(getComputedStyle(scroller).overflowY))) scroller = scroller.parentElement;
  scroller = scroller || document.scrollingElement;
  const position = Math.round(scroller.scrollTop);
  scroller.scrollBy(0, Math.max(350, scroller.clientHeight * 0.8));
  return {rows, position, empty: /暂无收藏|还没有收藏|暂无作品/.test(root.innerText || '')};
})()
