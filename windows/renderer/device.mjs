// Feaulle supplies the codec, model verification and acknowledgement decoder.
// WebHID takes the report ID separately from the report data on Windows.
import {commandBytes,supportsOffline} from './offline.mjs';
import { publishedSettings } from './library.mjs';
import { filterGain, sameSettings } from './eq-settings.mjs';

const outputID = 0x54;
const historyKey = 'feaulle.confirmed-writes.v1';
const types = ['peak', 'lowshelf', 'highshelf', 'lowpass', 'highpass'];
const uuid = /^[0-9a-f]{8}(?:-[0-9a-f]{4}){3}-[0-9a-f]{12}$/i;
const issue = message => new Error(message);
const uncertain = message => Object.assign(issue(message), {unconfirmed: true});

function protocolBytes(hex) {
    if (typeof hex !== 'string') throw issue('官网未返回可应用的 EQ 数据。');
    const value = hex.replace(/[ \t\r\n]/g, '');
    if (!/^(?:[a-f\d]{2}){1,512}$/i.test(value)) throw issue('官网返回的 USB 数据格式无效。');
    return Uint8Array.from(value.match(/../g), pair => parseInt(pair, 16));
}

function reportsFor(device) {
    const results = {input: new Map(), output: new Map()};
    function visit(collection) {
        for (const [direction, entries] of Object.entries(results)) {
            for (const report of collection[direction + 'Reports'] || []) {
                const bits = (report.items || []).reduce((sum, item) => sum + item.reportCount * item.reportSize, 0);
                entries.set(report.reportId, (entries.get(report.reportId) || 0) + bits);
            }
        }
        for (const child of collection.children || []) visit(child);
    }
    for (const collection of device.collections || []) visit(collection);
    for (const entries of Object.values(results)) {
        for (const [id, bits] of entries) {
            const length = Math.ceil(bits / 8);
            if (Number.isInteger(id) && id >= 1 && id <= 255 && Number.isInteger(bits) && length >= 6 && length <= 512) {
                entries.set(id, length);
            } else entries.delete(id);
        }
    }
    return results;
}

function outputReport(frame, cmd, capacity) {
    const count = frame[4];
    if (!capacity || frame.length < 6 || frame.length > capacity || frame[0] !== 0xaa || frame[1] !== 0xff ||
        frame[2] !== 1 || frame[3] !== cmd || frame.length < count + 6 || frame.subarray(count + 6).some(Boolean) ||
        (cmd === 3 ? count !== 0 : cmd !== 1 || count < 8 || (count - 2) % 6 !== 0)) {
        throw issue('官网返回的指令与耳机的 EQ 调音接口不匹配。');
    }
    const padded = new Uint8Array(capacity);
    padded.set(frame);
    return padded;
}

function inputReport(event, cmd, reports) {
    const capacity = reports.input.get(event.reportId);
    if (!capacity) return null;
    const data = event.data;
    const bytes = new Uint8Array(data.buffer, data.byteOffset, data.byteLength);
    // A Windows HID interface may pad a short numbered report to its longest report.
    if (bytes.length > 512 || bytes.length < 6 || bytes[0] !== 0xff || bytes[1] !== 0xaa ||
        bytes[2] !== 1 || bytes[3] !== cmd || 6 + bytes[4] > Math.min(bytes.length, capacity)) return null;
    return bytes.slice(0, capacity);
}

function exchange(device, reports, frame, cmd, reportID, signal, timeoutMs, onSend = () => {}, onReceipt = () => {}) {
    const payload = outputReport(frame, cmd, reports.output.get(reportID));
    signal.throwIfAborted();
    return new Promise((resolve, reject) => {
        function done(finish, value) {
            clearTimeout(timer);
            device.removeEventListener('inputreport', receive);
            signal.removeEventListener('abort', cancelled);
            finish(value);
        }
        const receive = event => {
            const bytes = inputReport(event, cmd, reports);
            if (bytes) {
                onReceipt(bytes);
                done(resolve, bytes);
            }
        };
        const cancelled = () => done(reject, signal.reason);
        const timer = setTimeout(() => done(reject, issue(cmd === 3 ? '读取耳机型号超时，EQ 尚未发送。' : '耳机回执超时。')), timeoutMs);
        device.addEventListener('inputreport', receive);
        signal.addEventListener('abort', cancelled, {once: true});
        // Install the listener first: some interfaces acknowledge before sendReport resolves.
        try {
            onSend();
            device.sendReport(reportID, payload).catch(error => done(reject, error));
        } catch (error) { done(reject, error); }
    });
}

function validateSettings(settings) {
    if (!settings || !Array.isArray(settings.bands) || settings.bands.length < 1 || settings.bands.length > 8 ||
        !Number.isFinite(settings.preamp) || settings.bands.some(band => !types.includes(band?.type) ||
            !Number.isInteger(band.frequency) || band.frequency < 20 || band.frequency > 20000 ||
            !Number.isFinite(band.gain) || !Number.isFinite(band.q) || band.q < 0.001 || band.q > 999)) {
        throw issue('请检查频率、滤波器类型、增益与 Q 值。');
    }
}

export function effectiveOverallGain(settings, limits) {
    validateSettings(settings);
    const {eq_gain_min:low, eq_gain_max:high} = limits;
    if (limits.product_type !== 'headphone' || !Array.isArray(limits.filter_configs) ||
        settings.bands.length !== limits.filter_configs.length || !Number.isFinite(low) || !Number.isFinite(high) ||
        low > high || settings.bands.some(band => filterGain(band) < low || filterGain(band) > high)) {
        throw issue('当前设备允许的频段数量或增益范围有变化，请重新核对。');
    }
    const {min_db:min, max_db:max, step_db:step} = limits.gain_protocol ?? {min_db:-50,max_db:50,step_db:1};
    if (![min,max,step].every(Number.isInteger) || min >= max || step <= 0) throw issue('设备的整体增益协议无效。');
    const automatic = limits.gain_settings?.auto_gain_enabled === true;
    const boost = Math.max(0, ...settings.bands.map(filterGain));
    const gain = automatic ? (boost ? min + Math.floor((-Math.ceil(boost) - min) / step) * step : 0) : settings.preamp;
    if (!Number.isInteger(gain) || gain < min || gain > max || (gain - min) % step !== 0 ||
        (!automatic && (gain < low || gain > high))) throw issue('整体增益超出设备允许的范围或步长。');
    return gain;
}

const normalize = name => String(name || '').toLowerCase().replace(/[\s-]/g, '');
const usbID = value => '0x' + value.toString(16).toUpperCase();

function matchedModel(models, name) {
    const matches = models.filter(model => normalize(model.shortName) === normalize(name) && normalize(name));
    return matches.length === 1 ? matches[0] : null;
}

export function createDeviceController({products, bridge = window.studio, onChange = () => {},
                                        hid = globalThis.navigator?.hid, storage = globalThis.localStorage, timeoutMs = 8000,
                                        clock = () => performance.now()}) {
    const models = products.filter(p => (p.product_type ?? p.productType) === 'headphone').map(p => ({
        id:p.id, name:p.display_name ?? p.displayName, shortName:p.short_name ?? p.shortName,
        vid:Number(p.vendor_id ?? p.vendorID), pid:Number(p.device_product_id ?? p.usbProductID)
    }));
    const matches = d => models.filter(p => p.vid === d.vendorId && p.pid === d.productId);
    const filters = [...new Map(models.map(m => [m.vid + ':' + m.pid, {vendorId:m.vid, productId:m.pid}])).values()];
    let history;
    try { history = JSON.parse(storage?.getItem(historyKey) || '{}'); } catch { history = {}; }
    if (!history || typeof history !== 'object' || Array.isArray(history)) history = {};
    let device = null, generation = 0, readGeneration = 0;
    let abort = new AbortController(), model = null, receipt = null, busy = false;
    const arrivals = new WeakMap();
    let replacementCheck = null;
    let identification = null, started = false, disposed = false, multiple = false;
    const unavailable = '此环境无法访问 USB 调音接口。';
    let state;
    function publish() {
        const confirmed = device && model && receipt?.generation === generation && receipt.productID === model.id
            ? receipt.record : null;
        const description = !hid ? unavailable : multiple ? '已连接多个调音接口，请仅保留目标耳机' :
            model ? model.name + ' · USB 已连接' : device ? '已连接绯乐 USB 设备，型号待确认' : '等待 USB 连接';
        state = Object.freeze({connectedProductID:model?.id ?? null, connectionID:device ? generation : null,
            detected:!!model, canWrite:!!model && !!device, busy, description, confirmed,
            lastWrite:model ? history[model.id] ?? null : null});
        onChange(state);
        return state;
    }
    function invalidate() {
        generation++;
        identification = null;
        abort.abort(issue('耳机连接已变化，请重新确认。'));
        abort = new AbortController();
        device = model = null;
        replacementCheck = null;
    }
    async function physicalIdentity(target) {
        try {
            const digest = await bridge.deviceIdentity?.({vendorId:target.vendorId, productId:target.productId});
            return typeof digest === 'string' && digest.length > 0 ? digest : null;
        } catch { return null; }
    }
    async function matchReplacement(target, attachment, previous, arrivedAt) {
        // The ACK belongs to the old handle. Only one re-enumeration on the same port and
        // with the same Windows USB identity can inherit it, within five seconds of receipt.
        const elapsed = arrivedAt - previous.acknowledgedAt;
        if (previous.restarted || (previous.replacement && previous.replacement !== target) ||
            elapsed < 0 || elapsed > 5000 || !previous.identity ||
            previous.vid !== target.vendorId || previous.pid !== target.productId ||
            (model && model.id !== previous.productID)) {
            receipt = null;
            return;
        }
        previous.replacement = target;
        previous.restarted = true;
        const identity = await physicalIdentity(target);
        if (device !== target || generation !== attachment || receipt !== previous) return;
        if (identity !== previous.identity) { receipt = null; return; }
        previous.generation = attachment;
        // The service already confirmed the model of this exact unit before the write.
        model ??= matches(target).find(candidate => candidate.id === previous.productID) ?? null;
        publish();
    }
    async function scan() {
        const scanID = ++readGeneration;
        if (!hid || disposed) return;
        const devices = (await hid.getDevices()).filter(d => {
            if (!matches(d).length) return false;
            const reports = reportsFor(d);
            return reports.output.has(outputID) && reports.input.size > 0;
        });
        if (scanID !== readGeneration || disposed) return;
        multiple = devices.length > 1;
        if (multiple) receipt = null;
        const next = devices.length === 1 ? devices[0] : null;
        if (next !== device) {
            invalidate();
            device = next;
            if (device) {
                const candidates = matches(device);
                model = matchedModel(candidates, device.productName);
                if (!model && candidates.length === 1 && supportsOffline(candidates[0].id) &&
                    !matchedModel(models,device.productName)) model = candidates[0];
                const arrivedAt = arrivals.get(device) ?? clock();
                arrivals.delete(device);
                if (receipt) replacementCheck = matchReplacement(device, generation, receipt, arrivedAt);
            }
        }
        publish();
        if (replacementCheck) await replacementCheck;
    }
    function targetGuard(target, id) {
        if (target !== device || id !== generation || disposed) throw issue('当前耳机与确认时的目标不同。');
    }
    function call(account, path, body, context) {
        return bridge.accountRequest({account,path,method:body == null ? 'GET' : 'POST',...(body == null ? {} : {body}),
            ...(context ? {context} : {})});
    }
    function decode(account, target, payload, productID) {
        return call(account, '/eq/tuning/decode', {
            vendor_id:usbID(target.vendorId), device_product_id:usbID(target.productId),
            hex_data:Array.from(payload, n => n.toString(16).padStart(2,'0')).join('').toUpperCase(),
            ...(productID == null ? {} : {product_id:productID})
        });
    }
    async function withOpen(target, fn) {
        await target.open();
        try { return await fn(reportsFor(target)); }
        finally { if (target.opened) await target.close().catch(() => {}); }
    }
    async function identify() {
        const target = device, id = generation, signal = abort.signal;
        const account = await bridge.account();
        if (!account || !target) return;
        const candidates = matches(target);
        let query;
        for (const p of candidates) {
            const encoded = await call(account, '/eq/tuning/encode', {cmd:3,product_id:p.id});
            const next = protocolBytes(encoded.hex_data);
            if (query && (query.length !== next.length || query.some((b,i) => b !== next[i]))) return;
            query = next;
        }
        targetGuard(target,id);
        await withOpen(target, async reports => {
            targetGuard(target,id);
            const bytes = await exchange(target,reports,query,3,outputID,signal,timeoutMs);
            const data = await decode(account,target,bytes);
            const result = data.result, info = result?.device_info;
            const match = matchedModel(candidates,info?.name);
            targetGuard(target,id);
            if (data.cmd === 3 && (result?.code == null || result.code === 0) && info?.product_type === 'headphone' &&
                match && match.id === info.product_id) { model = match; publish(); }
        });
    }
    async function refresh() {
        await scan();
        if (device && !model && !busy && !disposed) {
            if (!identification) {
                const id = generation;
                identification = identify().catch(() => {}).finally(() => {
                    if (generation === id) identification = null;
                });
            }
            await identification;
        }
        return state;
    }
    function hotplug(event) {
        if (!matches(event.device).length) return;
        if (event.type === 'connect') {
            arrivals.set(event.device, clock());
            if (receipt && event.device !== device) {
                const reports = reportsFor(event.device);
                if (reports.output.has(outputID) && reports.input.size) {
                    if (receipt.replacement && receipt.replacement !== event.device) receipt = null;
                    else receipt.replacement = event.device;
                }
            }
        }
        else {
            arrivals.delete(event.device);
            if (receipt?.replacement === event.device) receipt = null;
            if (event.device === device) { invalidate(); publish(); }
        }
        refresh().catch(() => {});
    }
    async function connect() {
        if (!hid || !filters.length || disposed) throw issue(unavailable);
        if (busy) throw issue('正在应用配置。');
        await hid.requestDevice({filters});
        return refresh();
    }
    async function prepare(choice, account, context) {
        if (choice.presetID != null) {
            const presetID = choice.presetID;
            if (!uuid.test(presetID)) throw issue('这套预设缺少有效的官网编号。');
            const detail = await call(account, '/frontend/eqs/' + presetID);
            if (typeof detail.id !== 'string' || detail.id.toLowerCase() !== presetID.toLowerCase() ||
                detail.product?.id !== choice.productID) throw issue('作品与当前耳机型号不匹配。');
            if (!['string','number'].includes(typeof detail.price) || !String(detail.price).trim() || Number(detail.price) !== 0) {
                throw issue('这套作品涉及付费权限，请在绯乐官网查看。');
            }
            if (!sameSettings(publishedSettings(detail), choice.settings)) {
                throw issue('官网预设参数已更新，请重新同步并确认。');
            }
            const data = await call(account,'/frontend/eqs/download',{eq_id:presetID});
            return [protocolBytes(data.encode_data), detail.product.hid_report_id ?? outputID];
        }
        const limits = await call(account,'/eq/tuning/preload',{target_device_id:choice.productID},context);
        const gain = effectiveOverallGain(choice.settings,limits);
        const bands = choice.settings.bands.map(b => ({type:types.indexOf(b.type),freq:b.frequency,gain:filterGain(b),q:b.q}));
        const data = await call(account,'/eq/tuning/encode',{cmd:1,product_id:choice.productID,overall_gain:gain,eq_bands:bands},context);
        const frame = protocolBytes(data.hex_data);
        if (frame[4] !== 2 + 6 * bands.length) throw issue('官网返回的频段数量与待应用的配置不符。');
        return [frame,limits.hid_report_id ?? outputID];
    }
    function receiptSample(ack) {
        if (ack.length < 7 || ack[4] !== 1 || ack[5] !== 1) return null;
        return Array.from(ack.slice(0,7),byte => byte.toString(16).padStart(2,'0')).join('');
    }
    async function verifyPending(account) {
        for (const m of models) {
            const key = 'feaulle.pending-ack.'+m.id, sample = storage?.getItem(key);
            if (!/^ffaa01010101[0-9a-f]{2}$/.test(sample || '')) continue;
            const reply = await decode(account,{vendorId:m.vid,productId:m.pid},protocolBytes(sample),m.id);
            if (reply.cmd === 1 && reply.result?.code === 0 && account === await bridge.account()) {
                storage.setItem('feaulle.ack.'+m.id+'.'+sample,'1');
                if (storage.getItem(key) === sample) storage.removeItem(key);
            }
        }
    }
    async function authorize(account,target,id,reports,signal,productID) {
        const data = await call(account,'/eq/tuning/encode',{cmd:3,product_id:productID});
        targetGuard(target,id);
        const identity = await exchange(target,reports,protocolBytes(data.hex_data),3,outputID,signal,timeoutMs);
        const info = await decode(account,target,identity,productID);
        const result = info.result, context = info.device_context_token;
        const expires = info.device_context_expires_at;
        if (info.cmd !== 3 || (result?.code != null && result.code !== 0) || result?.device_info?.product_id !== productID ||
            result.device_info.product_type !== 'headphone' || typeof context !== 'string' || !context ||
            !Number.isInteger(expires) || expires <= Date.now()/1000) throw issue('官网未确认当前耳机与目标型号一致。');
        targetGuard(target,id);
        return {context,expires};
    }

    async function prepareCustom(choice,account) {
        validateSettings(choice.settings);
        const target=device,id=generation,signal=abort.signal;
        if (!account || busy || identification || !target || model?.id !== choice.productID) throw issue('联网登录并接上对应耳机后可补齐调音文件。');
        busy=true; publish();
        try {
            return await withOpen(target,async reports => {
                const auth=await authorize(account,target,id,reports,signal,choice.productID);
                const [frame,reportID]=await prepare(choice,account,auth.context);
                if (account !== await bridge.account() || auth.expires <= Date.now()/1000) throw issue('设备或账号授权已变化。');
                targetGuard(target,id);
                return {hex:Array.from(frame,b=>b.toString(16).padStart(2,'0')).join(''),reportID};
            });
        } finally { busy=false;publish(); }
    }
    async function apply(choice, onProgress = () => {}) {
        if (disposed || busy || identification) throw issue('设备正在处理中，请稍后再试。');
        if (!device || !model || model.id !== choice.productID || generation !== choice.connectionID) {
            throw issue('当前耳机与确认时的目标不同，请重新选择。');
        }
        const target = device, id = generation, signal = abort.signal;
        const snapshot = structuredClone(choice);
        let writeReceipt;
        if (snapshot.presetID == null) validateSettings(snapshot.settings);
        busy = true; publish();
        try {
            onProgress('检查连接');
            await scan();
            targetGuard(target,id);
            const packet = snapshot.offline;
            if (packet && (packet.productID !== model.id || packet.id !== (snapshot.presetID ?? snapshot.customID) ||
                !sameSettings(packet.settings,snapshot.settings))) throw issue('离线文件与所选预设不符。');
            const account = packet ? null : await bridge.account();
            if (!packet && !account) throw issue('请先在绯乐官网登录，完成后即可应用。');
            targetGuard(target,id);
            await withOpen(target, async reports => {
                let frame, reportID, expires;
                if (packet) {
                    frame = commandBytes(packet,snapshot.settings);
                    reportID = packet.reportID;
                } else {
                    onProgress('确认型号');
                    const auth = await authorize(account,target,id,reports,signal,snapshot.productID);
                    expires = auth.expires;
                    onProgress('获取配置');
                    [frame,reportID] = await prepare(snapshot,account,auth.context);
                }
                const physicalID = await physicalIdentity(target);
                await scan();
                targetGuard(target,id);
                if (!packet) {
                    if (account !== await bridge.account() || expires <= Date.now()/1000) throw issue('设备或账号授权已变化，请重新确认应用。');
                    targetGuard(target,id);
                }
                let ack, decoded, sent = false;
                try {
                    onProgress('写入并等待回执');
                    ack = await exchange(target,reports,frame,1,reportID,signal,timeoutMs,() => {
                        sent = true; receipt = null; publish();
                    }, bytes => {
                        if (bytes[4] !== 1 || bytes[5] !== 1) return;
                        writeReceipt = {generation:id, productID:snapshot.productID, vid:target.vendorId, pid:target.productId,
                            identity:physicalID, acknowledgedAt:clock(), restarted:false, replacement:null, record:null};
                        receipt = writeReceipt;
                    });
                    onProgress('校验回执');
                    const sample = receiptSample(ack);
                    if (packet) {
                        if (!sample) throw issue('耳机未返回接受回执。');
                        const trusted = (snapshot.productID === 6 && sample === 'ffaa010101012b') ||
                            storage?.getItem('feaulle.ack.'+snapshot.productID+'.'+sample) === '1';
                        if (!trusted) {
                            storage?.setItem('feaulle.pending-ack.'+snapshot.productID,sample);
                            throw issue('耳机已返回回执，联网同步后可校验此型号的回执。');
                        }
                        return;
                    }
                    decoded = await decode(account,target,ack,snapshot.productID);
                    if (account !== await bridge.account()) throw issue('账号已变化。');
                } catch (error) {
                    if (!sent) throw error;
                    throw uncertain('写入结果尚未确认，请核对耳机当前配置。' + (error.message || ''));
                }
                if (decoded?.cmd !== 1 || !Number.isInteger(decoded?.result?.code)) throw uncertain('未能校验本次写入的耳机回执。');
                if (decoded.result.code !== 0) throw issue('官网校验返回状态码 ' + decoded.result.code + '，本次应用失败。');
                if (ack[4] !== 1 || ack[5] !== 1) throw uncertain('耳机未确认应用成功，请核对当前配置。');
                try { storage?.setItem('feaulle.ack.'+snapshot.productID+'.'+receiptSample(ack),'1'); } catch {}
            });
            const record = {title:snapshot.title,productID:snapshot.productID,selectionKey:snapshot.selectionKey,
                settings:snapshot.settings ?? null,date:new Date().toISOString()};
            history[record.productID] = record;
            if (writeReceipt && receipt === writeReceipt) writeReceipt.record = record;
            try { storage?.setItem(historyKey,JSON.stringify(history)); } catch {}
            return record;
        } finally {
            if (writeReceipt && receipt === writeReceipt && !writeReceipt.record) receipt = null;
            busy = false; publish();
            if (device && !model && !disposed) refresh().catch(() => {});
        }
    }
    publish();
    return {
        get state() { return state; },
        async start() {
            if (!started && hid && !disposed) {
                started = true;
                hid.addEventListener('connect',hotplug); hid.addEventListener('disconnect',hotplug);
            }
            return refresh();
        },
        connect,refresh,apply,verifyPending,prepareCustom,
        dispose() {
            disposed = true; receipt = null; invalidate();
            hid?.removeEventListener('connect',hotplug); hid?.removeEventListener('disconnect',hotplug);
        }
    };
}
