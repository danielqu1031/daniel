// Only the published works tab of /user/self identifies a work as the user's own.
(() => {
  if (location.hostname !== 'www.douyin.com' || location.pathname !== '/user/self') return null;
  const tab = document.querySelector('#semiTabpost[aria-selected="true"]');
  const name = document.querySelector('h1')?.innerText.trim();
  if (!tab || !name || name === '未登录') return null;
  const countText = (tab.innerText || '').replace(/\s+/g,'');
  const count = /^作品(\d+)$/.exec(countText);
  const root = [...document.querySelectorAll('[data-e2e="user-post-list"]')].find(el => el.getClientRects().length);
  if (!root && count?.[1] !== '0') return null;
  const ids = new Set();
  for (const anchor of root?.querySelectorAll('a[href]') || []) {
    const u = new URL(anchor.href,location.href);
    const match = /^\/(?:video|note)\/(\d+)\/?$/.exec(u.pathname);
    if (u.hostname === location.hostname && match) ids.add(match[1]);
  }
  let area = root;
  while (area && !(area.scrollHeight > area.clientHeight + 4 && /scroll|auto|overlay/.test(getComputedStyle(area).overflowY))) area = area.parentElement;
  area = area || document.scrollingElement;
  const ended = /暂时没有更多了|没有更多作品/.test(root?.parentElement?.innerText || '');
  area?.scrollBy(0,Math.max(400,area.clientHeight * 0.85));
  return {ids:[...ids],expected:count ? Number(count[1]) : -1,ended,name};
})()
