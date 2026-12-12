import { usesGain } from './eq-settings.mjs';

const filterTitles = {peak:'峰值', lowshelf:'低架', highshelf:'高架', lowpass:'低通', highpass:'高通'};
const svgNS = 'http://www.w3.org/2000/svg';
const hzAt = t => 20 * 1000 ** t;
const hzLabel = f => f >= 1000 ? +(f/1000).toFixed(2)+'k' : Math.round(f).toString();

// Match the Mac client's 48 kHz Web Audio BiquadFilterNode conventions.
function response(settings) {
    const coefficients = [];
    for (const {type,frequency,gain,q} of settings?.bands ?? []) {
        if (frequency <= 0 || frequency >= 24000 || !(q > 0) || (usesGain(type) && !gain)) continue;
        const omega = 2 * Math.PI * frequency / 48000, c = Math.cos(omega);
        const resonance = !usesGain(type) ? 10 ** (Math.min(q,770.63678)/20) : type === 'peak' ? q : Math.SQRT1_2;
        const alpha = Math.sin(omega)/(2 * resonance), a = 10 ** (gain/40);
        const shelf = 2*Math.sqrt(a)*alpha, plus = a+1, minus = a-1;
        let b;
        switch (type) {
        case 'peak': b = [1+alpha*a,-2*c,1-alpha*a,1+alpha/a,-2*c,1-alpha/a]; break;
        case 'lowpass': b = [(1-c)/2,1-c,(1-c)/2,1+alpha,-2*c,1-alpha]; break;
        case 'highpass': b = [(1+c)/2,-(1+c),(1+c)/2,1+alpha,-2*c,1-alpha]; break;
        case 'lowshelf': b = [a*(plus-minus*c+shelf),2*a*(minus-plus*c),a*(plus-minus*c-shelf),
            plus+minus*c+shelf,-2*(minus+plus*c),plus+minus*c-shelf]; break;
        case 'highshelf': b = [a*(plus+minus*c+shelf),-2*a*(minus+plus*c),a*(plus+minus*c-shelf),
            plus-minus*c+shelf,2*(minus-plus*c),plus-minus*c-shelf]; break;
        default: continue;
        }
        coefficients.push(b);
    }
    return f => {
        const w = 2*Math.PI*f/48000, c = Math.cos(w), s = Math.sin(w), c2 = Math.cos(2*w), s2 = Math.sin(2*w);
        let sum = settings?.preamp ?? 0;
        for (const [b0,b1,b2,a0,a1,a2] of coefficients) {
            const n = Math.hypot(b0+b1*c+b2*c2,b1*s+b2*s2), d = Math.hypot(a0+a1*c+a2*c2,a1*s+a2*s2);
            sum += 20*Math.log10(Math.max(n,1e-24)/Math.max(d,1e-24));
        }
        return sum;
    };
}
export function curveValues(settings,count=100) {
    if (!settings?.bands?.length || count < 2) return [];
    const sample = response(settings);
    return Array.from({length:count},(_,i) => sample(hzAt(i/(count-1))));
}
function interpolate(pairs,f) {
    if (!pairs?.length || f < pairs[0][0] || f > pairs.at(-1)[0]) return null;
    let lo = 0, hi = pairs.length-1;
    while (hi-lo > 1) {
        const mid = (hi+lo)>>1;
        if (pairs[mid][0] <= f) lo = mid; else hi = mid;
    }
    const [a,da] = pairs[lo], [b,db] = pairs[hi];
    return da + (db-da)*Math.log(f/a)/Math.log(b/a);
}
function el(tag, cls, content) {
    const node = document.createElement(tag);
    if (cls) node.className = cls;
    if (content != null) node.textContent = content;
    return node;
}
function svg(tag, properties) {
    const node = document.createElementNS(svgNS,tag);
    for (const [key,value] of Object.entries(properties)) node.setAttribute(key,String(value));
    return node;
}
function action(text, onClick, cls='') {
    const button = el('button',cls,text);
    button.type = 'button'; button.addEventListener('click',onClick); return button;
}
function openSheet(title, extraClass) {
    const dialog = el('dialog','eq-sheet '+extraClass);
    dialog.setAttribute('aria-label',title);
    const head = el('header','eq-sheet-head'), body = el('div','eq-sheet-body');
    const heading = el('h2','',title);
    head.append(heading); dialog.append(head,body); document.body.append(dialog);
    dialog.addEventListener('close',() => dialog.remove(),{once:true});
    return {dialog,head,body};
}
function chart(settings, original = null) {
    const frame = el('section','eq-chart eq-surface');
    const header = el('div','eq-chart-head'), title = el('strong'), unit = el('small'), readout = el('output');
    header.append(title,unit,readout);
    const legend = el('div','eq-legend');
    const before = el('span','eq-legend-before'), after = el('span','eq-legend-after','我的曲线');
    if (original) { legend.append(before,after); header.append(legend); }
    const drawing = svg('svg',{viewBox:'0 0 680 156',role:'img',tabindex:0,
        'aria-label':'EQ 曲线，使用左右方向键读取频率和增益'});
    frame.append(header,drawing);
    const l = 38, r = 656, top = 10, bottom = 133;
    let measured = null, cursor = null, probe, marker, low,high, reference,tuned;
    const x = f => l+Math.log10(f/20)/3*(r-l);
    const y = d => bottom-(d-low)/(high-low)*(bottom-top);
    function point(f) {
        const base = measured ? interpolate(measured,f) : null;
        if (measured && base == null) return null;
        return {before:measured ? base : reference?.(f), after:(base ?? 0)+tuned(f)};
    }
    function inspect(f) {
        cursor = f;
        const values = f != null ? point(f) : null;
        marker.setAttribute('visibility',values ? 'visible' : 'hidden');
        if (!values) { readout.textContent = ''; return; }
        probe.setAttribute('x1',x(f)); probe.setAttribute('x2',x(f));
        const dot = marker.lastElementChild;
        dot.setAttribute('cx',x(f)); dot.setAttribute('cy',y(values.after));
        readout.textContent = Math.round(f)+' Hz · '+(values.before == null ? '' : values.before.toFixed(1)+' → ')+values.after.toFixed(1)+' dB';
    }
    function draw() {
        title.textContent = measured ? '频响曲线' : '均衡曲线'; unit.textContent = measured ? '声压级 · dB' : '相对增益 · dB';
        before.textContent = measured ? '原始曲线' : '编辑前';
        reference = original ? response(original) : null; tuned = response(settings);
        const points = [];
        for (let i=0;i<400;i++) {
            const f = hzAt(i/399), p = point(f);
            if (p) points.push([x(f),p]);
        }
        const levels = points.flatMap(([,p]) => p.before == null ? [p.after] : [p.before,p.after]);
        low = measured && levels.length ? Math.floor(Math.min(...levels)/5)*5 : Math.min(-6,Math.floor(Math.min(0,...levels)/6)*6);
        high = measured && levels.length ? Math.ceil(Math.max(...levels)/5)*5 : Math.max(6,Math.ceil(Math.max(0,...levels)/6)*6);
        if (high <= low) high = low + 5;
        drawing.replaceChildren();
        for (const f of [20,50,100,250,500,1000,2000,5000,10000,20000]) {
            drawing.append(svg('line',{x1:x(f),x2:x(f),y1:top,y2:bottom,class:'grid'}));
            const label = svg('text',{x:x(f),y:150,'text-anchor':'middle'}); label.textContent = hzLabel(f); drawing.append(label);
        }
        for (const d of [low,(low+high)/2,high]) {
            drawing.append(svg('line',{x1:l,x2:r,y1:y(d),y2:y(d),class:'grid'}));
            const label = svg('text',{x:31,y:y(d)+4,'text-anchor':'end'}); label.textContent = d > 0 ? '+'+d : d; drawing.append(label);
        }
        function line(key,cls) {
            const d = points.map(([px,p],i) => (i?'L':'M')+px.toFixed(2)+' '+y(p[key]).toFixed(2)).join(' ');
            drawing.append(svg('path',{d,class:cls}));
        }
        if (measured || original) line('before','reference'); line('after','tuned');
        marker = svg('g',{}); probe = svg('line',{y1:top,y2:bottom,class:'probe'});
        marker.append(probe,svg('circle',{r:3.3})); drawing.append(marker); inspect(cursor);
    }
    drawing.addEventListener('pointermove',event => {
        const transform = drawing.getScreenCTM();
        if (!transform) return;
        const local = new DOMPoint(event.clientX,event.clientY).matrixTransform(transform.inverse());
        inspect(hzAt(Math.max(0,Math.min(1,(local.x-l)/(r-l)))));
    });
    drawing.addEventListener('pointerleave',() => inspect(null));
    drawing.addEventListener('keydown',event => {
        if (!['ArrowLeft','ArrowRight'].includes(event.key)) return;
        event.preventDefault(); event.stopPropagation();
        inspect(Math.max(20,Math.min(20000,(cursor ?? 1000)*2**((event.key === 'ArrowLeft' ? -1 : 1)/12))));
    });
    draw(); return {frame,draw,setMeasurement(pairs) { if (pairs?.length > 1) { measured = pairs; draw(); } }};
}
function numberField(label,min,max,step,value,onInput) {
    const field = el('input','eq-number'); field.type = 'number';
    field.min = min; field.max = max; field.step = step; field.value = value; field.setAttribute('aria-label',label);
    field.addEventListener('input',() => { if (field.value !== '' && field.validity.valid) onInput(field.valueAsNumber); });
    return field;
}
function fader(label,step,value,onInput) {
    const field = el('input','eq-fader'); field.type = 'range';
    field.min = -10; field.max = 10; field.step = step; field.value = value; field.setAttribute('aria-label',label);
    field.addEventListener('input',() => onInput(field.valueAsNumber)); return field;
}
function mountConsole(settings, redraw) {
    const frame = el('section','eq-console eq-surface'); frame.append(el('h3','','滤波器'));
    const bank = el('div','eq-bank'), labels = el('div','eq-strip eq-strip-label');
    for (const text of ['频段','类型','dB','增益 dB','频率 Hz','Q 值']) labels.append(el('span','',text));
    bank.append(labels);
    for (const [index,band] of settings.bands.entries()) {
        const name = '频段 '+(index+1), strip = el('div','eq-strip');
        const selector = el('select'); selector.setAttribute('aria-label',name+'滤波器类型');
        for (const [key,label] of Object.entries(filterTitles)) { const opt = el('option','',label); opt.value = key; selector.append(opt); }
        selector.value = band.type;
        const slider = fader(name+'增益',0.1,band.gain,v => { band.gain = v; numeric.value = v; redraw(); });
        const numeric = numberField(name+'增益',-10,10,0.1,band.gain,v => { band.gain = v; slider.value = v; redraw(); });
        function updateType() { slider.disabled = numeric.disabled = !usesGain(band.type); }
        selector.addEventListener('change',() => { band.type = selector.value; updateType(); redraw(); }); updateType();
        strip.append(el('strong','',String(index+1).padStart(2,'0')),selector,slider,numeric,
            numberField(name+'频率',20,20000,1,band.frequency,v => { band.frequency = v; redraw(); }),
            numberField(name+' Q 值',0.001,999,0.001,band.q,v => { band.q = v; redraw(); }));
        bank.append(strip);
    }
    const master = el('div','eq-strip eq-master');
    const slider = fader('整体增益',1,settings.preamp,v => { settings.preamp = v; numeric.value = v; redraw(); });
    const numeric = numberField('整体增益',-10,10,1,settings.preamp,v => { settings.preamp=v; slider.value=v; redraw(); });
    master.append(el('strong','','整体增益'),el('small','','dB'),slider,numeric);
    bank.append(master); frame.append(bank); return frame;
}
export function openEditor({item,product,referenceCurve,onSave}) {
    const original = item?.settings ?? product.flatSettings;
    if (!original?.bands?.length) throw new Error('该型号暂无公开的初始参数。');
    const settings = structuredClone(original), isDraft = item?.source === 'draft';
    const initialTitle = item ? item.title+(isDraft?'':' · 副本') : '我的调音';
    const initialSummary = item?.summary ?? '';
    const {dialog,head,body} = openSheet('自定义 EQ','eq-edit');
    head.append(el('small','eq-model',product.displayName));
    const titleRow = el('label','eq-title-input','配置名称');
    const title = el('input'); title.type='text'; title.value=initialTitle; title.required=true;
    titleRow.append(title); head.append(titleRow);
    const graph = chart(settings,original);
    const notes = el('label','eq-notes'), summary = el('textarea');
    summary.rows=2; summary.placeholder='记录调音思路、适用场景或试听感受（选填）'; summary.value=initialSummary;
    notes.append(el('strong','','作者说明'),summary);
    body.append(graph.frame,mountConsole(settings,graph.draw),notes);
    const foot = el('div','eq-sheet-foot'), status = el('small','','保存后，点「应用到耳机」即可听到修改。'); status.setAttribute('role','status');
    const save = action('保存调音',commit,'eq-default');
    foot.append(status,action('取消',requestClose),save); dialog.append(foot);
    let busy = false, discarding = false;
    function requestClose() {
        if (busy || discarding) return;
        const changed = title.value !== initialTitle || summary.value !== initialSummary || JSON.stringify(original)!==JSON.stringify(settings);
        if (!changed) { dialog.close(); return; }
        discarding=true;
        const confirm=el('dialog','eq-discard'); confirm.setAttribute('aria-label','放弃修改？');
        confirm.append(el('h2','','放弃修改？'),el('p','','未保存的调音修改将丢失。'));
        const buttons=el('div','eq-discard-actions');
        function continueEditing() { discarding=false; confirm.close(); }
        buttons.append(action('继续编辑',continueEditing),action('放弃修改',()=>{ confirm.close(); dialog.close(); }));
        confirm.append(buttons); document.body.append(confirm);
        confirm.addEventListener('cancel',()=>{ discarding=false; });
        confirm.addEventListener('close',()=>confirm.remove(),{once:true});
        confirm.showModal();
    }
    async function commit() {
        if (busy) return;
        if (!title.value.trim()) { status.textContent='请填写配置名称。'; title.focus(); return; }
        for (const field of body.querySelectorAll('input[type=number]:not(:disabled)')) {
            if (field.value === '' || !field.reportValidity()) { status.textContent='请检查'+field.getAttribute('aria-label')+'。'; field.focus(); return; }
        }
        busy=true; save.disabled=true;
        try {
            await onSave({id:isDraft ? item.id : undefined,productID:product.id,title:title.value.trim(),summary:summary.value,settings});
            dialog.close();
        } catch (err) { status.textContent = err.message || '保存失败，请重试。'; }
        finally { busy=false; save.disabled=false; }
    }
    dialog.addEventListener('cancel',event=>{ event.preventDefault(); requestClose(); });
    dialog.addEventListener('keydown',event=>{
        if ((event.ctrlKey || event.metaKey) && event.key.toLowerCase()==='s') { event.preventDefault(); event.stopPropagation(); commit(); }
    });
    dialog.showModal();
    if (referenceCurve) Promise.resolve().then(referenceCurve).then(pairs=>{ if (dialog.open) graph.setMeasurement(pairs); }).catch(err=>{
        if (dialog.open && status.textContent==='保存后，点「应用到耳机」即可听到修改。') status.textContent = err.message || '暂未获取型号原始曲线。';
    });
    return dialog;
}
export function openParameters({item,product,onOpenExternal}) {
    const {dialog,head,body} = openSheet(item.title,'eq-parameters');
    const title = el('div','eq-detail-title'); title.append(head.firstElementChild);
    title.append(el('small','',[product?.displayName,item.author].filter(Boolean).join(' · '))); head.append(title);
    if (item.detailURL && onOpenExternal) head.append(action('在官网查看',()=>onOpenExternal(item.detailURL)));
    head.append(action('完成',()=>dialog.close()));
    if (item.settings) {
        const row=el('div','eq-details-row'), params = el('section','eq-surface eq-param-table');
        params.append(el('h3','','频段参数'),el('small','','整体增益 '+item.settings.preamp+' dB'));
        const table=el('table'), tr=el('tr');
        for (const col of ['频段','类型','频率','增益','Q']) tr.append(el('th','',col)); table.append(tr);
        for (const [index,band] of item.settings.bands.entries()) {
            const line=el('tr');
            for (const value of [index+1,filterTitles[band.type],hzLabel(band.frequency)+' Hz',usesGain(band.type) ? band.gain+' dB' : '—',band.q]) line.append(el('td','',value));
            table.append(line);
        }
        params.append(table); row.append(chart(item.settings).frame,params); body.append(row);
    } else body.append(el('p','eq-error-note','官网暂未提供可显示的频段参数。'));
    if (item.summary) { const summary=el('section','eq-description'); summary.append(el('h3','','作者说明'),el('p','',item.summary)); body.append(summary); }
    dialog.showModal(); return dialog;
}
