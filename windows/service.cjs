const site = 'https://eqhub.feaulle.com';
const api = 'https://api.feaulle.com/api/v1';
const idPattern = '(?:[0-9]+|[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12})';
const paths = {
  public: [
    /^\/frontend\/home\/search\/scene$/,
    /^\/products\/simple-list$/,
    new RegExp('^/frontend/eqs/' + idPattern + '$', 'i')
  ],
  GET: [
    /^\/frontend\/personal\/(eq-configs|eq-basic-mode)$/,
    new RegExp('^/eq/published-eqs/' + idPattern + '/author$', 'i'),
    /^\/eq\/scene-presets\/by-product\/\d+$/,
    /^\/eq\/tuning\/config\/\d+$/,
    new RegExp('^/frontend/eqs/' + idPattern + '$', 'i')
  ],
  POST: [/^\/eq\/tuning\/(preload|encode|decode)$/, /^\/frontend\/eqs\/download$/],
  DELETE: [/^\/frontend\/personal\/eq-basic-mode$/, new RegExp('^/frontend/personal/eqs/' + idPattern + '$', 'i')]
};

function validatePath(path, group) {
  if (typeof path !== 'string' || path.length > 2048 || !/^\/[a-zA-Z0-9/-]+(?:\?[^#\\]*)?$/.test(path)) {
    throw new Error('官网请求地址无效。');
  }
  const parsed = new URL(path, site);
  if (!paths[group]?.some(test => test.test(parsed.pathname))) throw new Error('此项官网操作不可用。');
  return parsed.pathname + parsed.search;
}

function readAccount() {
  try {
    const user = JSON.parse(localStorage.getItem('user_info'));
    const token = JSON.parse(localStorage.getItem('auth_token'));
    return user?.id != null && typeof token === 'string' && token ? String(user.id) : null;
  } catch { return null; }
}

// Runs only in the vendor's isolated page. Its credential stays in that page.
async function authenticatedFetch(request, currentAccount) {
  const { account, path, method, body, context } = request;
  if (location.origin !== 'https://eqhub.feaulle.com' || currentAccount() !== account) throw new Error('绯乐账号已变化，请重新登录。');
  const headers = { 'X-User-Type': 'frontend', Authorization: 'Bearer ' + JSON.parse(localStorage.getItem('auth_token')) };
  if (context) headers['X-Device-Context'] = context;
  if (body != null) headers['Content-Type'] = 'application/json';
  const result = await fetch('https://api.feaulle.com/api/v1' + path, {
    method, headers, credentials: 'include', redirect: 'error', cache: 'no-store',
    body: body == null ? undefined : JSON.stringify(body), signal: AbortSignal.timeout(15000)
  });
  const reply = await result.json();
  if (currentAccount() !== account) throw new Error('绯乐账号已变化，请重新确认。');
  if (!result.ok || reply.code !== 200 || (method === 'DELETE' && result.status !== 200)) {
    throw new Error(reply.error || reply.msg || '官网暂未确认此操作。');
  }
  return reply.data;
}

module.exports = { api, site, validatePath, readAccount, authenticatedFetch };
