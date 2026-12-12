import {supportsOffline} from './offline.mjs';
import { sameSettings } from './eq-settings.mjs';
import {createLibrary} from './library.mjs';
import {openEditor, openParameters, curveValues} from './editor.mjs';
import {createDeviceController} from './device.mjs';

const $ = id => document.getElementById(id);
const bridge = window.studio;
const asset = name => '/assets/' + encodeURIComponent(name);
const NS = 'http://www.w3.org/2000/svg';
const icons = {
  close:'M6 6l12 12M18 6 6 18',
  grid:'M3 3h7v7H3z M14 3h7v7h-7z M3 14h7v7H3z M14 14h7v7h-7z',
  sliders:'M3 6h7m5 0h6M3 12h2m5 0h11M3 18h11m5 0h2 M10 4h5v4h-5zM5 10h5v4H5zM14 16h5v4h-5z',
  book:'M12 6Q7 2 2 4v15q5-2 10 1 5-3 10-1V4q-5-2-10 2v14',
  headphones:'M3 15v-3a9 9 0 1 1 18 0v3 M3 14h3l2 6H5q-2 0-2-3z M21 14h-3l-2 6h3q2 0 2-3z',
  search:'M20.5 20.5l-5.4-5.4 M18 10.5a7.5 7.5 0 1 1-15 0 7.5 7.5 0 0 1 15 0z',
  settings:'M10 2h4l.7 2.8 2.1 1.1 2.7-.8 2 3.5-1.9 2.1v2.6l1.9 2.1-2 3.5-2.7-.8-2.1 1.1L14 22h-4l-.7-2.8-2.1-1.1-2.7.8-2-3.5 1.9-2.1v-2.6l-1.9-2.1 2-3.5 2.7.8 2.1-1.1z M15.2 12a3.2 3.2 0 1 1-6.4 0 3.2 3.2 0 0 1 6.4 0z',
  star:'m12 2.8 2.8 5.8 6.4.9-4.6 4.5 1.1 6.4-5.7-3-5.7 3 1.1-6.4L2.8 9.5l6.4-.9z',
  plus:'M12 4v16M4 12h16', check:'m4 12 5 5L20 6', eye:'M2 12s3.3-7 10-7 10 7 10 7-3.3 7-10 7S2 12 2 12z M15 12a3 3 0 1 1-6 0 3 3 0 0 1 6 0z',
  wave:'M2 12h4l3-8 4 16 3-10 2 2h4', music:'M9 17V5l11-2v12 M9 17c0 4-6 5-6 2s6-5 6-2z M20 15c0 4-6 5-6 2s6-5 6-2z',
  download:'M12 3v12m-4-4 4 4 4-4M4 16v4h16v-4', clock:'M12 7v5l3 2 M21 12a9 9 0 1 1-18 0 9 9 0 0 1 18 0z',
  external:'M14 3h7v7m0-7L10 14 M10 5H5a2 2 0 0 0-2 2v12a2 2 0 0 0 2 2h12a2 2 0 0 0 2-2v-5',
  trash:'M3 6h18 M6 6l1 15h10l1-15 M9 6V3h6v3 M10 9v8m4-8v8',
  sync:'M20 8A8.5 8.5 0 0 0 5 6L2 9m0-5v5h5M4 16a8.5 8.5 0 0 0 15 2l3-3m0 5v-5h-5',
  cloud:'M6 19a5 5 0 0 1-.8-9.9 7 7 0 0 1 13.6-.6A5.3 5.3 0 0 1 18 19z',
  warning:'m12 3 10 18H2z M12 9v5m0 3v.5'
};
function icon(name) {
  const svg = document.createElementNS(NS,'svg');
  svg.setAttribute('viewBox','0 0 24 24'); svg.setAttribute('class','icon'); svg.setAttribute('aria-hidden','true');
  const path = document.createElementNS(NS,'path');
  path.setAttribute('d',icons[name] ?? icons.wave); path.setAttribute('fill','none'); path.setAttribute('stroke','currentColor');
  path.setAttribute('stroke-width','1.8'); path.setAttribute('stroke-linecap','round'); path.setAttribute('stroke-linejoin','round');
  svg.append(path); return svg;
}
function el(tag, cls, content) {
  const node = document.createElement(tag);
  if (cls) node.className = cls;
  if (content != null) node.textContent = content;
  return node;
}
function action(label, symbol, handler, cls='btn') {
  const b = el('button',cls); b.type='button';
  if (symbol) b.append(icon(symbol));
  if (label) b.append(label);
  b.addEventListener('click',()=>run(handler)); return b;
}
function run(f) { Promise.resolve().then(f).catch(err=>notify(err?.message || '操作未完成，请重试。')); }
let notificationTimer;
function notify(message) {
  $('toast').textContent = message; $('toast').hidden=false; clearTimeout(notificationTimer);
  notificationTimer=setTimeout(()=>$('toast').hidden=true,5500);
}
function getPref(key, initial) { try { return localStorage.getItem('feaulle.ui.'+key) ?? initial; } catch { return initial; } }
function setPref(key,value) { localStorage.setItem('feaulle.ui.'+key,String(value)); }
for (const placeholder of document.querySelectorAll('i[data-icon]')) placeholder.replaceWith(icon(placeholder.dataset.icon));
const themeQuery=matchMedia('(prefers-color-scheme:dark)');
let lib, controller, account=null, productID=6;
let activeTab='library', source='official', focusItem=null, focusSignature='', settingsError='';
let follow=getPref('device','follow')==='follow', favoritesOnly=false, accountVersion=0, deleting=false;
let schedule=Number(getPref('hours','0')), syncTimer, catalogRequest=0, fullSync=null, syncMessage='已载入内置预设', personalMessage='';
let feedback=null, writing=false, feedbackTimer, tagFrame;
const cursors=new Map(), settingsCache=new WeakMap(), responseCache=new WeakMap();
const names={official:'官方精调',community:'社区作品',draft:'本机调音',personal:'官网配置'};
const prefix={preset:'online:',draft:'local:',personal:'personal:'};
const itemKey=item=>item ? prefix[item.source]+item.id : '';
const product=()=>lib?.products.find(p=>p.id===productID);
const isDecoder=()=>product()?.productType==='decoder';
const selectedSource=()=>activeTab==='mine' ? 'mine' : source;
const cursorKey=()=>productID+'/'+selectedSource();
function settingsOf(item) {return item && (settingsCache.get(item) ?? item.settings);}
function currentState(){return controller?.state ?? {};}
function renderTheme(){
  const t=$('theme').value;
  const tone=t==='system' ? (themeQuery.matches?'dark':'light') : t;
  const changed=document.documentElement.dataset.tone!==tone;
  document.documentElement.dataset.theme=t; document.documentElement.dataset.tone=tone;
  if(changed && bridge.setWindowTone) run(()=>bridge.setWindowTone(tone));
  if (lib) renderPhoto();
}
function renderPhoto(){
  const p=product(), dark=document.documentElement.dataset.tone==='dark';
  const resource=dark ? p?.darkResource ?? p?.resource : p?.resource;
  $('hero').dataset.phantom=String(p?.id===6);
  const photo=$('product-photo'); photo.parentElement.dataset.tone=dark?'dark':'light';
  photo.hidden=!resource;
  if (resource && photo.getAttribute('src')!==asset(resource+'.jpg')) photo.src=asset(resource+'.jpg');
  $('product-name').textContent=p?.displayName || '选择设备型号';
  $('devices').title='设备型号 · '+(p?.displayName||'选择型号');
}
let chartGradientID = 0;
function chart(settings, cover = false) {
  if (!settings) return null;
  let samples = responseCache.get(settings);
  if (!samples) {
    const values = curveValues(settings, 148);
    const span = Math.max(6, ...values.filter(Number.isFinite).map(Math.abs));
    samples = values.map(v => Number.isFinite(v) ? v / span : 0);
    responseCache.set(settings, samples);
  }
  const top = cover ? 27 : 0;
  const height = cover ? 65 : 100;
  const centre = top + height / 2;
  const points = samples.map((v, i) => {
    const x = 200 * i / (samples.length - 1);
    return x.toFixed(2) + ',' + (centre - v * height * .44).toFixed(2);
  }).join(' ');
  const svg = document.createElementNS(NS, 'svg');
  svg.setAttribute('viewBox', '0 0 200 100');
  svg.setAttribute('preserveAspectRatio', 'none');
  svg.setAttribute('class', 'curve-line');
  svg.setAttribute('aria-hidden', 'true');
  function add(tag, attrs, parent = svg) {
    const part = document.createElementNS(NS, tag);
    for (const [key, value] of Object.entries(attrs)) part.setAttribute(key, value);
    parent.append(part);
    return part;
  }
  let fill = 'currentColor';
  if (cover) {
    const id = 'card-fill-' + (++chartGradientID);
    const gradient = add('linearGradient', {id, gradientUnits:'userSpaceOnUse', x1:0, x2:0, y1:top, y2:100}, add('defs', {}));
    add('stop', {offset:0, 'stop-color':'currentColor', 'stop-opacity':.26}, gradient);
    add('stop', {offset:1, 'stop-color':'currentColor', 'stop-opacity':.025}, gradient);
    fill = 'url(#' + id + ')';
    for (const hz of [50, 100, 250, 500, 1000, 2500, 5000, 10000]) {
      const x = Math.log10(hz / 20) / 3 * 200;
      add('line', {x1:x, x2:x, y1:top, y2:top+height, stroke:'currentColor', 'stroke-opacity':.12, 'stroke-width':.7, 'vector-effect':'non-scaling-stroke'});
    }
  }
  add('line', {x1:0, y1:centre, x2:200, y2:centre, stroke:'currentColor', 'stroke-opacity':.36, 'stroke-width':.8, 'stroke-dasharray':'2 3', 'vector-effect':'non-scaling-stroke'});
  add('polygon', {points:points+' 200,100 0,100', fill, 'fill-opacity':cover ? 1 : .055});
  add('polyline', {points, stroke:'currentColor', fill:'none', 'stroke-width':cover ? 2.1 : 1.8, 'stroke-linecap':'round', 'stroke-linejoin':'round', 'vector-effect':'non-scaling-stroke'});
  return svg;
}
function itemsInScope(){
  if(activeTab==='mine') return [...lib.drafts(productID),...lib.personal(productID)];
  return lib.presets(productID).filter(item=>item.isOfficial===(source==='official'));
}
function results(items=itemsInScope()){
  const q=$('query').value.trim().toLocaleLowerCase();
  return items.filter(i=>(activeTab==='mine'||!favoritesOnly||lib.isFavorite(i)) && (!q||[i.title,i.author,i.summary,...(i.tags||[]),...(i.gameTags||[]).map(g=>g.name)].join(' ').toLocaleLowerCase().includes(q)));
}
function category(i) {
  if(i.source!=='preset') return names[i.source];
  const games=(i.gameTags||[]).map(g=>g.name);
  return i.tags?.find(t=>!games.includes(t)&&!/Music|音乐|Hi-Res|视频/i.test(t)) || (!games.length?names[i.isOfficial?'official':'community']:'');
}
function palette(i) {
  if(i.gameTags?.length) return 'violet';
  if(/民谣|古典/.test(i.title)) return 'green';
  if(/摇滚|低频/.test(i.title)) return 'gold';
  if(/女声/.test(i.title)) return 'rose';
  return 'blue';
}
function dateText(input, detailed=false) {
  if(!input) return '';
  const d=new Date(input);
  if(!Number.isFinite(d.valueOf())) return '';
  return d.toLocaleDateString('zh-CN',detailed ? {year:'numeric',month:'long',day:'numeric',hour:'2-digit',minute:'2-digit'}:{month:'numeric',day:'numeric'});
}
function renderTags(card,i) {
  const row=el('div','tags'), cat=category(i), games=i.gameTags||[];
  if(cat) {const badge=el('span','tag');badge.append(icon(i.source==='draft'?'sliders':i.source==='personal'?'cloud':'music'),cat);row.append(badge);}
  for(const g of games){
    const tag=el('span','tag'); if(g.icon){const img=el('img');img.src=asset(g.icon);img.alt='';tag.append(img);}tag.append(g.name);row.append(tag);
  }
  if(games.length){
    const more=action('',null,()=>showInfo('适配游戏',games.map(g=>g.name).join('、')),'extra-tags');
    more.title=games.map(g=>g.name).join('、');more.hidden=true;row.append(more);
  }
  card.append(row);
}
function fitTags(){
  cancelAnimationFrame(tagFrame);tagFrame=requestAnimationFrame(()=>{
    for(const row of document.querySelectorAll('.tags:has(.extra-tags)')){
      const all=[...row.querySelectorAll('.tag')], extra=row.lastElementChild, width=row.clientWidth;
      const widths=all.map(n=>{n.hidden=false;return n.getBoundingClientRect().width;}); extra.hidden=true;
      let sum=widths.reduce((a,b)=>a+b,0)+3*Math.max(0,widths.length-1), n=widths.length;
      if(sum<=width)continue;
      extra.hidden=false;
      do{n--;sum-=widths[n]+(n?3:0);extra.textContent='+'+(widths.length-n);}
      while(n>0 && sum+3+extra.offsetWidth>width);
      for (const tag of all.slice(n)) tag.hidden=true;
    }
  });
}
function stat(symbol,value,title){
  const s=el('span','stat');s.append(icon(symbol),value);s.title=title;s.setAttribute('aria-label',title);return s;
}
function applyBadge(c,i){
  c.querySelector('.write-badge')?.remove();
  const {confirmed,lastWrite,connectedProductID}=currentState();
  const rec=confirmed||lastWrite;
  if(rec && connectedProductID===i.productID && rec.productID===i.productID && rec.selectionKey===itemKey(i) && sameSettings(settingsOf(i),rec.settings)){
    const badge=el('span','write-badge');badge.append(icon(confirmed?'check':'clock'),confirmed?'已应用':'上次写入');c.append(badge);
  }
}
function makeCard(i){
  const key=itemKey(i), card=el('div','card');card.dataset.key=key;
  const b=action('',null,()=>selectItem(i),'card-main');b.setAttribute('aria-label','选择 '+i.title);
  const cover=el('span','cover');cover.dataset.color=palette(i);
  const plot=el('span','plot'), curve=chart(settingsOf(i),true);if(curve)plot.append(curve);cover.append(plot);applyBadge(cover,i);
  const title=el('span','card-title',i.title);title.title=i.title;
  const by=el('span','byline');
  by.append(el('span','',i.source==='draft'?'本机保存':i.source==='personal'?'官网个人配置':i.author||''));
  if(i.source==='preset'&&!i.isOfficial){
    if(Number.isFinite(i.downloads))by.append(stat('download',String(i.downloads),'下载 '+i.downloads+' 次'));
    const date=dateText(i.updatedAt);if(date)by.append(stat('clock',date,'更新于 '+dateText(i.updatedAt,true)));
  }
  b.append(cover,title,by);card.append(b);renderTags(card,i);
  if(i.source==='preset'){
    const fav=action('', 'star',()=>{
      lib.toggleFavorite(i);if(favoritesOnly)renderList();else refreshFavorite(fav,i);
    },'favorite');
    refreshFavorite(fav,i);card.append(fav);
  } else card.addEventListener('contextmenu',event=>{event.preventDefault();run(()=>removeItem(i));});
  return card;
}
function refreshFavorite(btn,item){
  const on=lib.isFavorite(item);btn.setAttribute('aria-pressed',String(on));
  btn.title=(on?'取消收藏':'收藏')+' '+item.title;btn.setAttribute('aria-label',btn.title);
}
function markSelection(){
  const key=itemKey(focusItem);
  for(const c of $('grid').children){
    const active=c.dataset.key===key;c.classList.toggle('chosen',active);
    const b=c.querySelector('.card-main'); b.setAttribute('aria-pressed',String(active));
    const title=c.querySelector('.card-title'), eye=title.querySelector('.icon');
    if(active&&!eye)title.prepend(icon('eye'));if(!active)eye?.remove();
  }
}
function listDescription(){
  if(activeTab==='mine')return isDecoder()?'解码器的个人调音由绯乐声境官网管理。':account?'本机调音与绯乐账号中为此型号保存的配置。':'本机保存的调音。登录后可同步官网的个人配置。';
  if(source==='community')return '绯乐用户分享的 EQ，可按设备型号查找作品，查看作者的调音说明。';
  return isDecoder()?'绯乐发布的解码器 EQ，可查看每套预设的曲线和滤波器参数。':'绯乐署名发布的独立 EQ 作品，可查看每套预设的曲线和调音说明，也可复制后微调。';
}
function renderList(resetScroll=false,animate=false){
  if(!lib||activeTab==='guide')return;
  const offset=resetScroll?0:$('scroller').scrollTop;
  const all=itemsInScope(), items=results(all);
  const oldKey=cursors.get(cursorKey());
  // Filters control list membership. Only a scope or data change can invalidate the preview.
  const chosen=all.find(i=>itemKey(i)===oldKey) ?? all[0] ?? null;
  $('hero').hidden=activeTab==='mine'&&!chosen;
  $('list-title').textContent=activeTab==='mine'?'我的调音':'EQ list';$('sources').hidden=activeTab==='mine';
  const searchLabel=activeTab==='mine'?'搜索我的调音':'搜索预设';
  $('query').placeholder=searchLabel;$('query').setAttribute('aria-label',searchLabel);
  $('clear-search').hidden=!$('query').value;
  $('new').hidden=activeTab!=='mine'||!chosen||!product()?.flatSettings;
  $('only-favorites').hidden=activeTab==='mine';$('only-favorites').setAttribute('aria-pressed',String(favoritesOnly));
  $('login-library').hidden=activeTab!=='mine'||!!account||isDecoder();
  $('list-description').textContent=listDescription();$('count').textContent=items.length+' 项';
  for(const b of $('sources').querySelectorAll('button'))b.setAttribute('aria-pressed',String(source===b.dataset.source));
  $('grid').replaceChildren(...items.map(makeCard));$('empty').hidden=!!items.length;
  if(!items.length){
    const msg=$('query').value?'没有匹配的调音':activeTab==='mine'?'这个型号还没有个人调音。':favoritesOnly?'这个分类还没有收藏的预设。':'这个型号暂无此类预设。';
    $('empty').replaceChildren(el('p','',msg));
    if(activeTab==='mine' && !$('query').value && product()?.flatSettings)$('empty').append(action('新建调音','plus',()=>editItem(null),'small'));
  }
  if(chosen!==focusItem || (productID+'/'+itemKey(chosen))!==focusSignature) selectItem(chosen);
  else markSelection();
  $('scroller').scrollTop=offset;
  if(animate){$('grid').classList.remove('reveal');void $('grid').offsetWidth;$('grid').classList.add('reveal');}
  fitTags();
}
function selectItem(item){
  const signature=productID+'/'+itemKey(item);
  if(signature!==focusSignature){feedback=null;settingsError='';clearTimeout(feedbackTimer);}
  focusSignature=signature;focusItem=item;
  if(item)cursors.set(cursorKey(),itemKey(item));
  markSelection();renderHero();
  if(item && !settingsOf(item) && !item.price) run(()=>loadSelected(item));
}
const loads=new WeakMap();
function loadSettings(item){
  if(settingsOf(item))return Promise.resolve(settingsOf(item));
  if(!loads.has(item))loads.set(item,Promise.resolve().then(()=>lib.loadSettings(item)).then(result=>{
    if(!result?.bands) throw new Error('官网暂未提供这套配置的参数。');
    settingsCache.set(item,result);return result;
  }).finally(()=>loads.delete(item)));
  return loads.get(item);
}
async function loadSelected(item){
  settingsError='';renderHero();
  try{await loadSettings(item);const card=[...$('grid').children].find(c=>c.dataset.key===itemKey(item));if(card && item===focusItem){card.querySelector('.plot').replaceChildren(chart(settingsOf(item),true));applyBadge(card.querySelector('.cover'),item);}}
  catch(err){if(item===focusItem)settingsError=err.message;}
  finally{if(item===focusItem){renderHero();}}
}
function fitPreview(){
  const preview=$('preview');
  if(!preview.clientHeight)return;
  delete preview.dataset.fit;
  // Keep the author and notes visible when a long title needs a smaller or single-line treatment.
  for(const fit of ['smaller','single','condensed']){
    if(preview.scrollHeight<=preview.clientHeight+1)break;
    preview.dataset.fit=fit;
  }
}
function renderHero(){
  if(!lib)return;
  renderPhoto();const i=focusItem;
  $('source-name').textContent=i?(i.source==='preset'?names[i.isOfficial?'official':'community']:names[i.source]):'';
  $('preset-name').textContent=i?.title||'';$('preset-name').title=i?.title||'';
  $('author').textContent=i?.source==='preset'&&!i.isOfficial ? i.author||'':'';
  $('summary').textContent=i?.summary||'';$('summary').title=i?.summary||'';
  const curve=chart(settingsOf(i));$('hero-curve').replaceChildren(...(curve?[curve]:[]));
  $('preview').hidden=!i;$('hero-curve').hidden=!i;
  const row=$('hero-actions');row.replaceChildren();if(!i)return;
  if(isDecoder()||i.price>0){
    const url=isDecoder()?product().decoderEditorURL:i.detailURL;
    if(url)row.append(action(isDecoder()?'前往官网调音':'在官网查看','external',()=>bridge.openExternal(url),'btn primary'));
  }else{
    const d=currentState(),mismatch=d.connectedProductID!=null&&d.connectedProductID!==i.productID;
    const fb=feedback?.signature===focusSignature && sameSettings(settingsOf(i),feedback.settings)?feedback:null;
    const button=action(fb?.label || (mismatch?'型号不匹配':'应用到耳机'),fb?.icon || 'headphones',()=>applyItem(i),'btn primary');
    button.id='apply';button.disabled=writing||!!d.busy||mismatch||!settingsOf(i);
    button.title=fb?.detail || (mismatch?'当前连接的耳机与预设型号不同':settingsError||'确认后写入连接的耳机');button.setAttribute('aria-live','polite');
    const edit=action(i.source==='draft'?'编辑调音':'微调副本','sliders',()=>editItem(i));edit.disabled=writing||!settingsOf(i);row.append(button,edit);
  }
  if(!i.price){const detail=action('曲线与参数','wave',()=>inspectItem(i));detail.title=settingsError||'查看曲线与滤波器参数';row.append(detail);}
  if(i.source==='draft'||i.source==='personal'){
    const del=action(i.source==='personal'?'删除官网配置':'','trash',()=>removeItem(i),i.source==='personal'?'btn':'round');
    del.title=i.source==='personal'?'从绯乐账号删除这套配置':'删除本机调音';del.setAttribute('aria-label',del.title);
    del.disabled=writing||deleting;row.append(del);
  }
  fitPreview();
}

const modal=$('confirm-dialog');
async function ask(title,text,accept='确定',infoOnly=false){
  if(modal.open)return false;
  $('confirm-title').textContent=title;$('confirm-text').textContent=text;$('confirm').textContent=accept;$('cancel').hidden=infoOnly;
  modal.returnValue='';modal.showModal();
  return new Promise(resolve=>modal.addEventListener('close',()=>resolve(modal.returnValue==='confirm'),{once:true}));
}
function showInfo(title,text){return ask(title,text,'好',true);}
async function inspectItem(i){
  const settings=await loadSettings(i);
  if(itemKey(i)===itemKey(focusItem)&&productID===i.productID)openParameters({item:{...i,settings},product:product(),onOpenExternal:url=>bridge.openExternal(url)});
}
async function editItem(i){
  const p=product();if(!p||isDecoder())return;
  if(!i&&!p.flatSettings){notify('官网尚未公开这款耳机的滤波器配置。');return;}
  const prepared=i?{...i,settings:await loadSettings(i)}:null;
  if(p.id!==productID)return;
  openEditor({item:prepared,product:p,referenceCurve:()=>lib.referenceCurve(p.id),onSave:draft=>{
    const saved=lib.saveDraft({...draft,productID:p.id});
    run(prepareCustomFiles);
    if(productID===p.id){cursors.set(p.id+'/mine',itemKey(saved));setTab('mine');renderList();}
  }});
}
async function removeItem(i){
  if(deleting||writing||!['personal','draft'].includes(i.source))return;
  const remote=i.source==='personal',originalAccount=account;
  if(remote&&!account){notify('请先登录并同步官网配置。');return;}
  const prompt=remote?'确认后将从绯乐账号永久删除这套配置。之后同步也会反映这次删除。':'确认后将从这台电脑删除这套本机调音。';
  if(!await ask('删除「'+i.title+'」？',prompt,remote?'从官网删除':'删除调音'))return;
  if(remote && (!account || account!==originalAccount || account!==await bridge.account()))throw new Error('绯乐账号已更改，请重新同步。');
  deleting=true;renderHero();
  try {
    if(remote)await lib.deletePersonal(i);else lib.deleteDraft(i);
    notify(remote?'已从官网删除「'+i.title+'」':'已删除「'+i.title+'」');
  }finally{deleting=false;renderList();renderHero();}
}
function setFeedback(signature,settings,label,detail='',symbol='headphones'){
  feedback={signature,settings,label,detail,icon:symbol};renderHero();
}
async function applyItem(i){
  if(writing||currentState().busy)return;
  const signature=focusSignature,target=itemKey(i),p=product();
  const validSelection=()=>productID===p.id&&itemKey(focusItem)===target&&focusItem?.account===i.account&&sameSettings(settingsOf(focusItem),settings);
  const settings=settingsOf(i);if(!settings)return;
  writing=true;clearTimeout(feedbackTimer);
  try{
    if(!currentState().canWrite)await controller.connect();
    if (!currentState().canWrite && currentState().connectionID!=null) {
      const signed=await bridge.account() || await bridge.login();
      if(signed)await controller.refresh();
    }
    const s=currentState(), connectionID=s.connectionID;
    if(!s.canWrite||!connectionID)throw new Error(s.description||'未检测到可写入的 USB 耳机。');
    if(s.connectedProductID!==p.id)throw new Error('连接的耳机与此预设的型号不同。');
    const packet=await lib.offlinePacket(i);
    const who=packet?null:await bridge.account()||await bridge.login();
    if(!packet&&!who)throw new Error('请先登录绯乐账号。');
    if(!validSelection())return;
    if(!await ask('应用到「'+p.displayName+'」？','「'+i.title+'」将替换耳机中的当前 EQ。','确认应用'))return;
    if(!validSelection()||currentState().connectionID!==connectionID)throw new Error('设备或预设已改变，请重新确认。');
    if(!packet&&who!==await bridge.account())throw new Error('绯乐账号已改变，请重新确认。');
    const live=i.source==='preset'?lib.presets(p.id).find(row=>row.id===i.id):focusItem;
    if(packet){
      const current=await lib.offlinePacket(live);
      if(!current || current.hex!==packet.hex || current.reportID!==packet.reportID || !sameSettings(live.settings,settings))
        throw new Error('预设已更新，请重新确认。');
    }
    setFeedback(signature,settings,'检查连接…');
    await controller.apply({productID:p.id,title:i.title,selectionKey:target,connectionID,settings,
      offline:packet,...(i.source==='preset'?{presetID:i.id}:{customID:i.id})},progress=>setFeedback(signature,settings,progress));
    setFeedback(signature,settings,'已应用到耳机','已收到耳机确认。','check');
    feedbackTimer=setTimeout(()=>{if(feedback?.signature===signature){feedback=null;renderHero();}},4500);
  }catch(err){setFeedback(signature,settings,err.unconfirmed?'结果待确认':'重试应用',err.message,'warning');}
  finally{writing=false;renderHero();renderDeviceState();}
}
let customConnection=null;
function renderDeviceState(){
  if(!controller||!lib)return;
  const d=currentState(), rec=d.confirmed||d.lastWrite, online=d.connectedProductID!=null;
  const connection=d.canWrite?d.connectionID:null;
  if(customConnection!==connection){customConnection=connection;if(connection)queueMicrotask(()=>run(prepareCustomFiles));}
  const matched=online && rec?.productID===d.connectedProductID;
  const status=$('eq-status');
  const title=!online?'等待耳机连接':matched?rec.title:'待确认';
  const deviceName=lib.products.find(p=>p.id===d.connectedProductID)?.displayName || '连接的设备';
  const detail=online?deviceName+' · '+(d.confirmed?'耳机已确认':matched?'上次写入记录':'尚无本机写入记录'):d.description;
  status.classList.toggle('confirmed',!!(matched&&d.confirmed));
  const hint=[matched&&!d.confirmed?'上次确认的 EQ':'当前 EQ',title,detail].filter(Boolean).join(' · ');
  if(status.title!==hint){
    status.lastElementChild.textContent=title;
    status.title=hint;
    status.setAttribute('aria-label',hint);
  }
  $('device-status').textContent=d.description||detail||title;
  if(follow && d.connectedProductID!==null && d.connectedProductID!==undefined && d.connectedProductID!==productID && lib.availableProducts.some(p=>p.id===d.connectedProductID)){
    changeProduct(d.connectedProductID);return;
  }
  if(activeTab!=='guide'){
    const items=new Map(results().map(i=>[itemKey(i),i]));
    for(const c of $('grid').children){const i=items.get(c.dataset.key);if(i)applyBadge(c.querySelector('.cover'),i);}
  }
  renderHero();
}
function clearQuery(){ $('query').value='';$('clear-search').hidden=true; }
function setTab(tab){
  if(!['library','mine','guide'].includes(tab))return;
  const previous=activeTab;activeTab=tab;const panel=tab==='guide';
  $('tabs').dataset.active=tab;$('studio').hidden=panel;$('guide').hidden=!panel;
  for(const b of $('tabs').querySelectorAll('button')){if(b.dataset.tab===tab)b.setAttribute('aria-current','page');else b.removeAttribute('aria-current');}
  if(tab!==previous)clearQuery();
  if(!panel)renderList(tab!==previous,tab!==previous);
}
function changeSource(id){
  if(source===id || !['official','community'].includes(id))return;
  source=id;clearQuery();renderList(true,true);
}
function changeProduct(id){
  if(id===productID)return;
  productID=id;clearQuery();renderPhoto();renderList(true,true);
  if(activeTab==='guide')renderDeviceState();
  if(!fullSync)run(()=>syncCatalog(id));
}
function renderDeviceMenu(){
  const menu=$('device-menu');menu.replaceChildren();menu.setAttribute('role','group');menu.setAttribute('aria-label','浏览设备型号');
  const option=(label,on,handler)=>{
    const b=action(label,'check',()=>{handler();menu.hidePopover();},'');
    b.setAttribute('role','menuitemradio');b.setAttribute('aria-checked',String(on));menu.append(b);
  };
  menu.setAttribute('role','menu');
  option('跟随连接的耳机',follow,()=>{
    follow=true;setPref('device','follow');
    const connected=currentState().connectedProductID;
    if(connected!=null&&lib.availableProducts.some(p=>p.id===connected))changeProduct(connected);
  });
  for(const p of lib.availableProducts)option(p.displayName+(p.productType==='decoder'?' · 解码器':''),!follow&&p.id===productID,()=>{
    follow=false;setPref('device',p.id);changeProduct(p.id);
  });
}
function search(){
  if(activeTab==='guide')setTab('library');
  $('query').focus();$('query').select();
}
async function syncCatalog(id){
  const token=++catalogRequest;
  try{
    await lib.sync(id);
    if(token===catalogRequest && id===productID){syncMessage='上次同步 '+new Date(lib.syncedAt(id)).toLocaleString('zh-CN');renderList();}
  }catch(err){
    if(token===catalogRequest && id===productID){
      const saved=lib.syncedAt(id);
      syncMessage=saved?'同步未完成 · 使用本机资料 '+new Date(saved).toLocaleString('zh-CN'):'预设同步失败 · '+err.message;
    }
  }
  refreshSettings();
}
let customPreparing=false, customRetry=false, customStatus='';
async function prepareCustomFiles() {
  if(customPreparing){customRetry=true;return;}
  customPreparing=true;
  try {
    do {
      customRetry=false;
      customStatus=await lib.prepareCustomFiles(currentState().connectedProductID,controller.prepareCustom);
      refreshSettings();
    } while(customRetry);
  } finally {customPreparing=false;}
}
async function syncPersonal(){
  if(!account){personalMessage='登录绯乐账号可同步个人配置。';refreshSettings();return;}
  const generation=accountVersion;
  try{
    const r=await lib.syncPersonal();
    if(generation!==accountVersion)return;
    personalMessage='官网个人配置 '+r.configurations.length+' 套'+(r.skippedCount?'，另有 '+r.skippedCount+' 套暂不支持':'');
  }catch(err){if(generation!==accountVersion)return;personalMessage='个人配置同步失败 · '+err.message;}
  if(activeTab==='mine')renderList();refreshSettings();
}
async function updateAccount(id,sync=true){
  const next=id==null?null:String(id);
  if(next || await bridge.accountKnown()){setPref('offlineProfile',next || '');lib.setAccount(next);}
  if(account===next)return;
  account=next;accountVersion++;lib.setAccount(next);
  personalMessage=next?'正在读取官网个人配置…':'登录绯乐账号可同步个人配置。';
  if(activeTab==='mine')renderList();
  refreshSettings();if(next)run(()=>controller.refresh());if(sync&&next){if(fullSync)await fullSync;await syncAll();}
}
async function login(){
  const current=await bridge.login();await updateAccount(current);refreshSettings();
}
function scheduleNext(){
  clearTimeout(syncTimer);
  if(schedule>0)syncTimer=setTimeout(()=>run(syncAll),schedule*3600000);
}
async function syncAll(){
  if(fullSync)return fullSync;
  $('sync').disabled=true;$('sync').textContent='正在同步…';syncMessage='正在同步官网预设…';refreshSettings();
  fullSync=(async()=>{
    const current=await bridge.account();
    await updateAccount(current,false);
    const checked=await Promise.allSettled([lib.syncAvailability(),syncPersonal(),current && controller.verifyPending(current)]);
    let ready=0,missing=0,failed=0;
    const ids = [...new Set([productID,...lib.products.filter(p=>supportsOffline(p.id)).map(p=>p.id)])];
    for(const id of ids){
      try{
        const rows=await lib.sync(id);
        if(id===productID)renderList();
        if(supportsOffline(id)){
          const counts=await lib.syncOffline(id,rows);
          ready+=counts.ready;missing+=counts.missing;
        }
      }catch{
        failed++;
        for(const row of lib.presets(id))if(await lib.offlinePacket(row))ready++;
      }
    }
    syncMessage='可离线写入 '+ready+' 套'+(missing?' · '+missing+(account?' 套待补齐':' 套需登录同步'):'')+
      (failed?' · '+failed+' 个型号同步未完成':'')+
      (lib.syncedAt(productID)?' · 上次更新 '+new Date(lib.syncedAt(productID)).toLocaleString('zh-CN'):'');
    const available=lib.availableProducts;
    if(available.length && !available.some(p=>p.id===productID))changeProduct(available[0].id);
    await prepareCustomFiles();
    if(checked[0].status==='rejected')syncMessage+=' · 型号清单同步失败';
    if($('device-menu').matches(':popover-open'))renderDeviceMenu();
  })();
  try{await fullSync;}catch(err){syncMessage='同步失败 · '+err.message;}
  finally{fullSync=null;$('sync').disabled=false;$('sync').textContent='立即同步';refreshSettings();scheduleNext();}
}
function refreshSettings(){
  $('account-status').textContent=account?'已登录':'尚未登录';$('account').textContent=account?'查看账号':'登录';
  $('sync-status').textContent=[syncMessage,personalMessage,customStatus].filter(Boolean).join('\n');
  $('device-status').textContent=currentState().description||'等待耳机连接';
}
async function openSettings(){
  refreshSettings();$('settings-dialog').showModal();
  try{$('startup').checked=await bridge.getLaunchAtLogin();}catch(err){notify(err.message);}
}
async function init(){
  if(bridge.windowOverlay) document.documentElement.dataset.windowOverlay='true';
  const defaultTheme=document.documentElement.dataset.theme;
  const savedTheme=getPref('theme',defaultTheme);
  $('theme').value=['system','light','dark'].includes(savedTheme)?savedTheme:defaultTheme;
  renderTheme();
  themeQuery.addEventListener('change',renderTheme);
  $('mark').src=asset('Feaulle-mark.svg');
  const version = await bridge.getVersion();
  for (const label of document.querySelectorAll('.client-version')) label.textContent = '版本 ' + version;
  lib=await createLibrary();
  lib.setAccount(getPref('offlineProfile','') || null);
  const preferred=Number(getPref('device','6'));
  productID=lib.availableProducts.find(p=>p.id===preferred)?.id??lib.availableProducts.find(p=>p.id===6)?.id??lib.availableProducts[0]?.id??6;
  controller=createDeviceController({products:lib.products,bridge,onChange:renderDeviceState});
  $('tabs').addEventListener('click',e=>{const b=e.target.closest('button[data-tab]');if(b)setTab(b.dataset.tab);});
  $('tabs').addEventListener('keydown',e=>{
    if(!['ArrowLeft','ArrowRight'].includes(e.key))return;
    const bs=[...$('tabs').querySelectorAll('button')],pos=bs.indexOf(e.target);
    if(pos<0)return;e.preventDefault();const b=bs[Math.max(0,Math.min(2,pos+(e.key==='ArrowLeft'?-1:1)))];b.focus();setTab(b.dataset.tab);
  });
  let drag=null, skipClick=false;
  $('tabs').addEventListener('pointerdown',e=>{if(e.button===0)drag={x:e.clientX,id:e.pointerId};});
  $('tabs').addEventListener('pointermove',e=>{
    if(!drag||e.pointerId!==drag.id||Math.abs(e.clientX-drag.x)<5)return;
    if(!$('tabs').hasPointerCapture(e.pointerId))$('tabs').setPointerCapture(e.pointerId);
    const bounds=$('tabs').getBoundingClientRect(),segment=(bounds.width-6)/3;
    const x=Math.min(segment*2,Math.max(0,e.clientX-bounds.left-3-segment/2));
    $('tabs').querySelector('.lens').style.transform='translateX('+x+'px)';
  });
  $('tabs').addEventListener('pointerup',e=>{
    if(!drag)return;const bounds=$('tabs').getBoundingClientRect(),b=$('tabs').querySelectorAll('button');
    if(Math.abs(e.clientX-drag.x)>=5){const index=Math.max(0,Math.min(2,Math.floor((e.clientX-bounds.left)/bounds.width*3)));skipClick=true;setTab(b[index].dataset.tab);}
    drag=null;$('tabs').querySelector('.lens').style.removeProperty('transform');setTimeout(()=>{skipClick=false;},0);
  });
  $('tabs').addEventListener('click',e=>{if(skipClick)e.stopImmediatePropagation();},true);
  $('tabs').addEventListener('pointercancel',()=>{drag=null;$('tabs').querySelector('.lens').style.removeProperty('transform');});
  $('sources').addEventListener('click',e=>{if(e.target.dataset.source)changeSource(e.target.dataset.source);});
  $('settings').onclick=()=>run(openSettings);
  $('device-menu').addEventListener('beforetoggle',e=>{if(e.newState==='open')renderDeviceMenu();});
  $('device-menu').addEventListener('toggle',e=>{$('devices').setAttribute('aria-expanded',String(e.newState==='open'));});
  $('only-favorites').onclick=()=>{favoritesOnly=!favoritesOnly;renderList(true);};
  $('query').oninput=()=>renderList(true);
  $('query').addEventListener('keydown',event=>{
    if(event.isComposing || event.keyCode===229) return;
    if(event.key==='Escape' || event.key==='Enter'){
      // Chromium otherwise clears a type=search field on Escape.
      event.preventDefault();
      $('query').blur();
    }
  });
  document.addEventListener('pointerdown',event=>{
    if(event.button===0 && document.activeElement===$('query') && !event.target.closest('#query-wrap')){
      $('query').blur();
    }
  },{capture:true});
  $('clear-search').onclick=()=>{clearQuery();renderList(true);$('query').focus();};
  $('new').onclick=()=>run(()=>editItem(null));$('account').onclick=$('login-library').onclick=()=>run(login);
  $('sync').onclick=()=>run(syncAll);$('detect').onclick=()=>run(async()=>{await controller.connect();renderDeviceState();});
  $('theme').onchange=()=>{setPref('theme',$('theme').value);renderTheme();};
  if(![0,1,6,24].includes(schedule))schedule=0;
  $('schedule').value=String(schedule);$('schedule').onchange=()=>{schedule=Number($('schedule').value);setPref('hours',schedule);scheduleNext();};
  $('startup').onchange=()=>run(async()=>{
    const requested=$('startup').checked;$('startup').disabled=true;
    try{$('startup').checked=await bridge.setLaunchAtLogin(requested);}
    catch(err){$('startup').checked=!requested;throw err;}
    finally{$('startup').disabled=false;}
  });
  $('settings-dialog').querySelector('[data-close]').onclick=()=>$('settings-dialog').close();
  $('confirm').onclick=()=>modal.close('confirm');$('cancel').onclick=()=>modal.close('cancel');
  $('grid').addEventListener('keydown',e=>{
    if(!['ArrowLeft','ArrowRight','ArrowUp','ArrowDown'].includes(e.key))return;
    const b=e.target.closest('.card-main');if(!b)return;
    const buttons=[...$('grid').querySelectorAll('.card-main')],cols=getComputedStyle($('grid')).gridTemplateColumns.split(' ').length;
    const steps={ArrowLeft:-1,ArrowRight:1,ArrowUp:-cols,ArrowDown:cols};const target=buttons[buttons.indexOf(b)+steps[e.key]];
    if(target){e.preventDefault();target.focus();}
  });
  document.addEventListener('keydown',e=>{
    if(e.defaultPrevented || e.isComposing || e.keyCode===229 || document.querySelector('dialog[open]'))return;
    if(!(e.ctrlKey||e.metaKey)||e.altKey||e.shiftKey)return;
    const fn={'1':()=>setTab('library'),'2':()=>setTab('mine'),'3':()=>setTab('guide'),f:search,',':openSettings,r:syncAll,n:()=>editItem(null)}[e.key.toLowerCase()];
    if(fn){e.preventDefault();run(fn);}
  });
  new ResizeObserver(fitTags).observe($('grid'));
  new ResizeObserver(fitPreview).observe($('hero'));
  bridge.onAccountChanged(id=>run(()=>updateAccount(id)));
  setTab('library');renderDeviceState();run(()=>controller.start());run(syncAll);
}
init().catch(err=>{notify(err?.message||'资料库启动失败。');$('preset-name').textContent='无法载入资料库';$('summary').textContent=err?.message||'请重新启动应用。';});
