// The renderer only receives public JSON and account-scoped API results from the desktop bridge.
import {offlineLibrary} from "./offline.mjs";
import { filterGain, sameSettings } from './eq-settings.mjs';

const uuid = /^[0-9a-f]{8}-(?:[0-9a-f]{4}-){3}[0-9a-f]{12}$/i;
const remoteID = /^(?:0|[1-9]\d*)$/;
const types = new Set(['peak', 'lowshelf', 'highshelf', 'lowpass', 'highpass']);
const prefix = 'feaulle.eq.v1.';
const unavailable = '这套预设的完整 EQ 参数暂时无法读取。';
const mismatch = '配置与所选设备不匹配。';
const changed = '官网目录在同步期间发生变化，请重试。';
const expired = '绯乐账号已改变，请重新确认。';
const keyFor = item => [item.source, item.productID, item.id].join('/');
const validID = value => uuid.test(value) || remoteID.test(value);
const requireValue = (condition, message) => { if (!condition) throw new Error(message); };

function settingsFrom(preamp, bands) {
    requireValue(Number.isFinite(preamp) && Array.isArray(bands) && bands.length > 0, unavailable);
    for (const b of bands) {
        requireValue(b && types.has(b.type) && Number.isFinite(b.frequency) && b.frequency > 0
            && Number.isFinite(b.q) && b.q > 0 && Number.isFinite(b.gain), unavailable);
    }
    return {preamp, bands};
}
export function publishedSettings(raw) {
    return settingsFrom(raw.overall_gain, raw.filter_configs?.map(b => ({
        type: b.filter_type_name, frequency: b.frequency, gain: b.gain, q: b.q_value
    })));
}
function basicSettings(raw, autoGain) {
    const bands = raw.presets?.map(b => ({type: b.filter_type_name ?? 'peak', frequency: b.freq, gain: b.gain, q: b.q}));
    const highest = bands?.reduce((max, b) => Math.max(max, filterGain(b)), 0);
    const preamp = autoGain ? -Math.ceil(highest) : 0;
    requireValue(Math.abs(preamp) <= 50, unavailable);
    return settingsFrom(preamp, bands);
}
function productInfo(raw) {
    return {...raw, displayName: raw.display_name ?? raw.title, darkResource: raw.dark_resource,
        vendorID: Number(raw.vendor_id), usbProductID: Number(raw.device_product_id),
        productType: raw.product_type,
        decoderEditorURL: raw.product_type === 'decoder' ? 'https://eqhub.feaulle.com/eq/decoder' : null,
        flatSettings: raw.flat_bands?.length ? settingsFrom(0, raw.flat_bands.map(b => ({...b, type:'peak', gain:0}))) : null};
}
function productSort(a,b) {
    return Number(b.productType === 'headphone') - Number(a.productType === 'headphone')
        || Number(b.status === 'published') - Number(a.status === 'published')
        || Number(b.id === 6) - Number(a.id === 6) || a.id - b.id;
}
function catalogItem(raw, product, games, old) {
    requireValue(uuid.test(raw.id) && raw.product?.id === product.id && typeof raw.title === 'string'
        && typeof raw.is_official === 'boolean' && Number.isFinite(raw.price), '官网预设目录格式有误。');
    const gameTags = [];
    for (const tag of raw.scene_categories ?? []) {
        const known = games.get(tag.name);
        const game = tag.root_category_id != null ? tag.root_category_id === 1
            : tag.root_category_name != null ? tag.root_category_name === '游戏专题' : Boolean(known);
        if (!game || !tag.name || gameTags.some(g => g.name === tag.name)) continue;
        const id = tag.id ?? known?.id;
        const icon = known && id === known.id && (!tag.image_url || tag.image_url === known.sourceURL) ? 'GameTag-' + id + '.png' : null;
        gameTags.push({id,name:tag.name,icon});
    }
    const modelPrefix = product.title.replace(/^(Feaulle|绯乐)\s*/i,'').split(/[-\s]/)[0] + '-';
    const revision = raw.updated_at || null;
    return {id: raw.id, productID: product.id, rawTitle:raw.title,
        title: raw.is_official && raw.title.startsWith(modelPrefix) ? raw.title.slice(modelPrefix.length) : raw.title,
        author:raw.author?.username ?? '', summary:raw.description ?? '', tags:(raw.scene_categories ?? []).map(t => t.name),
        gameTags, source:'preset', isOfficial:raw.is_official, downloads:raw.stats?.downloads ?? old?.downloads ?? null,
        updatedAt: [revision,old?.updatedAt].filter(Boolean).sort().at(-1) ?? null,
        downloadSource: old?.downloadSource, listingRevision:revision, detailRevision:old?.detailRevision ?? null,
        price: raw.price, detailURL:'https://eqhub.feaulle.com/eq/detail/' + raw.id,
        settings: raw.price === 0 && !old?.price && (!revision || revision <= (old?.detailRevision ?? '')) ? old?.settings ?? null : null};
}
function applyDetail(item, detail) {
    requireValue(detail?.id === item.id && detail.product?.id === item.productID && Number.isFinite(detail.price), mismatch);
    item.price = Math.max(item.price, detail.price);
    item.downloads ??= detail.stats?.downloads ?? null;
    item.updatedAt = [item.updatedAt,detail.updated_at].filter(Boolean).sort().at(-1) ?? null;
    if (item.price > 0) { item.settings = null; return; }
    if (item.updatedAt && (detail.updated_at ?? '') < item.updatedAt) return;
    item.downloadSource = {configURL:detail.config_url ?? null,reportID:detail.product.hid_report_id ?? 0x54};
    if (detail.updated_at && detail.updated_at > (item.detailRevision ?? '')) item.settings = null;
    try {
        item.settings = publishedSettings(detail);
        item.detailRevision = detail.updated_at ?? null;
    } catch { /* Public metadata can be readable while the parameters are private. */ }
}
async function collectPages(fetchPage) {
    let count;
    const items = [], ids = new Set();
    for (let page = 1; ; page++) {
        const data = await fetchPage(page);
        requireValue(Number.isSafeInteger(data?.total) && data.total >= 0 && Array.isArray(data.items)
            && typeof data.has_more === 'boolean', '官网返回的目录无效。');
        requireValue(count == null || count === data.total, changed);
        count = data.total;
        for (const item of data.items) {
            const id = String(item.id).toLowerCase();
            requireValue(validID(id) && !ids.has(id), changed);
            ids.add(id);
            items.push(item);
        }
        if (!data.has_more) { requireValue(items.length === count, changed); return items; }
        requireValue(data.items.length > 0 && items.length < count, changed);
    }
}
async function limited(items, fn) {
    let index = 0;
    await Promise.all(Array.from({length: Math.min(3, items.length)}, async () => {
        while (index < items.length) { const item = items[index++]; await fn(item); }
    }));
}
const personalTitle = (raw, professional) => professional ? raw.eq_intro?.title : raw.title;
function detailPath(id, professional) {
    return professional ? '/eq/published-eqs/' + id + '/author' : '/frontend/personal/eq-basic-mode?eq_id=' + id;
}

export async function createLibrary(api = window.studio, storage = localStorage) {
    function read(key, fallback) {
        try { return JSON.parse(storage.getItem(prefix + key)) ?? fallback; } catch { return fallback; }
    }
    const persist = (key, value) => storage.setItem(prefix + key, JSON.stringify(value));
    // Downloaded snapshots remain usable in memory when the cache is full. User edits surface write errors.
    const cache = (key,value) => { try { persist(key,value); } catch { /* optional cache */ } };
    const [rawProducts, rawGames] = await Promise.all([api.resources('feaulle-products.json'), api.resources('game-tags.json')]);
    const products = rawProducts.map(productInfo).sort(productSort);
    const games = new Map(rawGames.map(g => [g.name,g]));
    const listings = new Map(), pending = new Map();
    const syncedAt = new Map();
    const counts = read('counts', {});
    const productByID = new Map(products.map(p => [p.id,p]));
    await Promise.all(products.map(async p => {
        const snapshotCache = read('catalog.' + p.id, null);
        const saved = Array.isArray(snapshotCache) ? snapshotCache : snapshotCache?.rows;
        if (Array.isArray(saved) && saved.every(row => row.productID === p.id && row.source === 'preset' && uuid.test(row.id))) {
            if (Number.isFinite(snapshotCache.syncedAt)) syncedAt.set(p.id,snapshotCache.syncedAt);
            listings.set(p.id,saved); counts[p.id] ??= saved.length; return;
        }
        const snapshot = await api.resources(p.id === 6 ? 'phantom-catalog.json' : 'catalog-' + p.id + '.json');
        requireValue(snapshot.page.items.length === snapshot.page.total, '随附的预设目录不完整。');
        const rows = snapshot.page.items.map(raw => {
            const item = catalogItem(raw,p,games);
            if (snapshot.details[item.id]) applyDetail(item,snapshot.details[item.id]);
            return item;
        });
        listings.set(p.id,rows); counts[p.id] ??= rows.length;
    }));
    let favorites = read('favorites',[]), drafts = read('drafts',[]);
    let account = null, personalRows = [], sessionVersion = 0, personalVersion = 0;
    const deleting = new Set();
    function checkAccount(expected, version) { requireValue(account && account === expected && sessionVersion === version,expired); }
    const readPrivate = async (subject, version, path, method = 'GET') => {
        checkAccount(subject,version);
        const data = await api.accountRequest({account:subject,path,method});
        checkAccount(subject,version);
        return data;
    };
    const personalIndex = (subject,version) => collectPages(page => readPrivate(subject,version,'/frontend/personal/eq-configs?page='+page+'&page_size=10'));
    const searchPath = (id,page,size) => '/frontend/home/search/scene?type=all&product_ids='+id+'&page_size='+size+'&page='+page;
    const storeListing = id => persist('catalog.'+id,{rows:listings.get(id),syncedAt:syncedAt.get(id)});
    const storePersonal = () => { if (account) cache('account.'+account,personalRows); };
    const productFor = id => { const p = productByID.get(id); requireValue(p,mismatch); return p; };
    const offline = offlineLibrary(storage);
    const lib = {
        offlinePacket: row => offline.read(row),
        async prepareCustomFiles(productID, encode) {
            const subject = account, version = sessionVersion;
            const current = () => [...drafts,...personalRows];
            const rows = current();
            let ready = 0, failure = '';
            for (const row of rows) {
                if (await offline.read(row)) { ready++; continue; }
                if (!subject || productID !== row.productID || failure) continue;
                try {
                    const packet = await encode(row,subject);
                    checkAccount(subject,version);
                    if (!current().some(r=>keyFor(r)===keyFor(row) && r.account===row.account && sameSettings(r.settings,row.settings))) continue;
                    await offline.save(row,packet.hex,packet.reportID,null);
                    ready++;
                } catch (err) { failure = err.message; }
            }
            return rows.length ? '我的调音可离线写入 '+ready+'/'+rows.length+' 套'+(ready<rows.length?' · '+(failure||'联网登录并接上对应耳机后可补齐'):'') : '';
        },
        products,
        get availableProducts() { return products.filter(p => counts[p.id] > 0); },
        syncedAt: id => syncedAt.get(id),
        presets: id => listings.get(id) ?? [],
        drafts: id => drafts.filter(item => item.productID === id),
        personal: id => personalRows.filter(item => item.productID === id),
        async syncAvailability() {
            let reached = 0;
            await limited(products,async p => {
                try {
                    const data = await api.publicRequest(searchPath(p.id,1,1));
                    if (!Number.isSafeInteger(data?.total) || data.total < 0 || data.items?.length !== Math.min(data.total,1)
                        || data.has_more !== (data.total > 1) || !data.items.every(raw => raw.product?.id === p.id && uuid.test(raw.id))) return;
                    counts[p.id] = data.total; reached++;
                } catch { /* Each model keeps its own last verified availability. */ }
            });
            requireValue(reached,'无法更新设备清单，请检查网络。');
            cache('counts',counts); return lib.availableProducts;
        },
        sync(id) {
            if (pending.has(id)) return pending.get(id);
            const promise = (async () => {
                const product = productFor(id);
                const pages = () => collectPages(page => api.publicRequest(searchPath(id,page,50)));
                let raw;
                try { raw = await pages(); } catch (err) { if (err.message !== changed) throw err; raw = await pages(); }
                const old = new Map(lib.presets(id).map(item => [item.id,item]));
                const rows = raw.map(item => catalogItem(item,product,games,old.get(item.id)));
                const work = rows.filter(row => ((!row.price || !row.isOfficial) && !row.listingRevision) || (!row.isOfficial && row.downloads == null)
                    || row.price === 0 && !row.settings);
                await limited(work,async row => {
                    try { applyDetail(row,await api.publicRequest('/frontend/eqs/'+row.id)); }
                    catch { if (old.get(row.id)?.price > 0 && row.price === 0) { row.price = old.get(row.id).price; row.settings = null; } }
                });
                const timestamp = Date.now();
                persist('catalog.'+id,{rows,syncedAt:timestamp});
                listings.set(id,rows); syncedAt.set(id,timestamp); counts[id] = rows.length;
                cache('counts',counts);
                return rows;
            })().finally(() => pending.delete(id));
            pending.set(id,promise); return promise;
        },
        async syncOffline(id,rows) {
            const subject = account, version = sessionVersion;
            offline.reconcile(id,rows);
            let ready = 0, missing = 0;
            for (const row of rows.filter(row => row.price === 0)) {
                if (await offline.read(row)) { ready++; continue; }
                if (!subject || !row.settings) { missing++; continue; }
                checkAccount(subject,version);
                try {
                    const detail = await readPrivate(subject,version,'/frontend/eqs/'+row.id);
                    requireValue(detail.id === row.id && detail.product?.id === id &&
                        (detail.price === 0 || typeof detail.price === 'string' && detail.price.trim() && Number(detail.price) === 0) &&
                        (!row.downloadSource || ((row.downloadSource.configURL ?? '') === (detail.config_url ?? '') &&
                        row.downloadSource.reportID === (detail.product.hid_report_id ?? 0x54))) &&
                        sameSettings(publishedSettings(detail),row.settings),changed);
                    const data = await api.accountRequest({account:subject,path:'/frontend/eqs/download',method:'POST',body:{eq_id:row.id}});
                    checkAccount(subject,version);
                    await offline.save(row,data.encode_data,detail.product.hid_report_id ?? 0x54,detail.config_url ?? null);
                    ready++;
                } catch { missing++; checkAccount(subject,version); }
            }
            return {ready,missing};
        },
        async loadSettings(item) {
            const live = item.source === 'preset' ? lib.presets(item.productID).find(row => row.id === item.id)
                : item.source === 'personal' ? personalRows.find(row => row.id === item.id && row.account === item.account) : item;
            requireValue(live,'配置已更新，请重新选择。');
            requireValue(!live.price,'请在绯乐官网确认此作品的获取权限。');
            if (live.settings) return live.settings;
            requireValue(live.source === 'preset',unavailable);
            const detail = await api.publicRequest('/frontend/eqs/'+live.id);
            requireValue(lib.presets(live.productID).includes(live),'配置已更新，请重新选择。');
            applyDetail(live,detail);
            try { storeListing(live.productID); } catch { /* Keep the loaded detail available in memory. */ }
            requireValue(!live.price && live.settings,live.price ? '请在绯乐官网确认此作品的获取权限。' : unavailable);
            return live.settings;
        },
        isFavorite: item => favorites.includes(keyFor(item)),
        toggleFavorite(item) {
            const key = keyFor(item), enabled = !favorites.includes(key);
            const next = enabled ? [...favorites,key] : favorites.filter(k => k !== key);
            persist('favorites',next); favorites = next; return enabled;
        },
        saveDraft({id,productID,title,summary,settings}) {
            requireValue(productFor(productID).productType === 'headphone',mismatch);
            requireValue(typeof title === 'string' && title.trim(),'请填写配置名称。');
            settingsFrom(settings?.preamp,settings?.bands);
            const item = {id:id || crypto.randomUUID(),productID,title:title.trim(),summary:summary ?? '',settings:structuredClone(settings),
                source:'draft',author:'本机保存',isOfficial:false,price:0,downloads:null,tags:[],gameTags:[],updatedAt:new Date().toISOString()};
            requireValue(!id || drafts.some(row => row.id === id && row.productID === productID),'该草稿已不存在。');
            const next = [item,...drafts.filter(row => row.id !== item.id)];
            persist('drafts',next); drafts = next; return item;
        },
        deleteDraft(item) {
            requireValue(item.source === 'draft','请选择本机调音。');
            const next = drafts.filter(row => keyFor(row) !== keyFor(item));
            persist('drafts',next); drafts = next; offline.remove(item);
        },
        setAccount(subject) {
            const next = subject == null || subject === '' ? null : String(subject);
            if (next === account) return;
            account = next; sessionVersion++; personalVersion++;
            personalRows = account ? read('account.'+account,[]).filter(row => row.account === account) : [];
        },
        async syncPersonal() {
            const subject = account, version = sessionVersion, ticket = ++personalVersion;
            if (!subject) return {configurations:[],skippedCount:0};
            const index = await personalIndex(subject,version), rows = [], gainPolicy = new Map();
            for (const entry of index) {
                const id = String(entry.id), professional = entry.eq_type === 'professional';
                const raw = await readPrivate(subject,version,detailPath(id,professional));
                const productID = Number(raw.target_device_id);
                if (productByID.get(productID)?.productType !== 'headphone' || (raw.product_type && raw.product_type !== 'headphone')) continue;
                if (!professional && !gainPolicy.has(productID)) {
                    const policy = await readPrivate(subject,version,'/eq/scene-presets/by-product/'+productID);
                    requireValue(typeof policy?.auto_gain_enabled === 'boolean', unavailable);
                    gainPolicy.set(productID,policy.auto_gain_enabled);
                }
                const title = personalTitle(raw,professional);
                requireValue(typeof title === 'string',unavailable);
                rows.push({id,productID,account:subject,source:'personal',title,summary:(professional ? raw.eq_intro : raw).description ?? '',
                    settings:professional ? publishedSettings(raw.eq_intro) : basicSettings(raw,gainPolicy.get(productID)),
                    author:'官网配置',price:0,isOfficial:false,tags:[],gameTags:[],downloads:null,updatedAt:null});
            }
            checkAccount(subject,version);
            if (ticket === personalVersion) { personalRows = rows; storePersonal(); }
            return {configurations:personalRows,skippedCount:index.length-rows.length};
        },
        async deletePersonal(item) {
            const subject = account, version = sessionVersion;
            requireValue(subject && item.source === 'personal' && item.account === subject,expired);
            const key = subject + '/' + item.id;
            requireValue(!deleting.has(key),'正在删除此配置，请稍候。');
            deleting.add(key);
            try {
                const index = await personalIndex(subject,version);
                const entry = index.find(row => String(row.id).toLowerCase() === item.id.toLowerCase());
                requireValue(entry,'此配置已不在官网「我的配置」中，请先同步。');
                const id = String(entry.id), professional = entry.eq_type === 'professional';
                const raw = await readPrivate(subject,version,detailPath(id,professional));
                requireValue(Number(raw.target_device_id) === item.productID && (!raw.product_type || raw.product_type === 'headphone')
                    && personalTitle(raw,professional) === item.title,'官网配置的名称或型号已更改，请同步后重新确认。');
                await readPrivate(subject,version,professional ? '/frontend/personal/eqs/'+id : detailPath(id,false),'DELETE');
                personalVersion++;
                offline.remove(item);
                personalRows = personalRows.filter(row => row.id !== item.id);
                storePersonal();
            } finally { deleting.delete(key); }
        },
        async referenceCurve(id) {
            const product = productFor(id);
            requireValue(product.productType === 'headphone' && product.status === 'published','该型号暂无公开的原始曲线。');
            requireValue(account,'登录绯乐账号后可查看型号原始曲线。');
            const data = await readPrivate(account,sessionVersion,'/eq/tuning/config/'+id+'?type=product&device_id='+id);
            const pairs = new Map((data?.data ?? []).filter(p => Array.isArray(p) && p.length === 2 && Number.isFinite(p[0]) && p[0] > 0 && Number.isFinite(p[1])));
            requireValue(pairs.size >= 2,'官网未提供该型号的原始曲线。'); return [...pairs].sort((a,b) => a[0]-b[0]);
        }
    };
    return lib;
}
