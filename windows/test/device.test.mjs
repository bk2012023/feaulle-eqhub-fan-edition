import test from 'node:test';
import assert from 'node:assert/strict';
import {createDeviceController, effectiveOverallGain} from '../renderer/device.mjs';

const product = {id:6, product_type:'headphone', short_name:'Feaulle Phantom', display_name:'影 Phantom',
    vendor_id:'0x31b2',device_product_id:'0xfa02'};
const uuid = '24361dce-84c7-46df-97c9-30f9c10b4471';
const query = 'aaff01030088', write = 'aaff010108000000000000000000';
const settings = {preamp:0,bands:[{type:'peak',gain:1.2,q:1.4,frequency:63}]};
const limits = {product_type:'headphone',eq_gain_min:-10,eq_gain_max:10,filter_configs:[{}],
    gain_settings:{auto_gain_enabled:true},gain_protocol:{min_db:-9,max_db:9,step_db:2}};
const publicParams = {overall_gain:0,filter_configs:[{filter_type_name:"peak",frequency:63,gain:1.2,q_value:1.4}]};
const report = (reportId, count=56) => ({reportId,items:[{reportSize:8,reportCount:count}]});

class Headphone extends EventTarget {
    constructor() {
        super();
        this.vendorId=Number(product.vendor_id); this.productId=Number(product.device_product_id);
        this.productName='Feaulle Phantom';
        this.collections=[{children:[{outputReports:[report(0x54)],inputReports:[report(0x4b)]}]}];
        this.sent=[]; this.opened=false;
    }
    async open() { this.opened=true; }
    async close() { this.opened=false; }
    async sendReport(id, data) {
        assert.equal(this.opened,true); assert.equal(id,0x54);
        assert.equal(data.length,56); assert.equal(data[0],0xaa);
        const cmd=data[3]; this.sent.push(cmd);
        if (this.noAck === cmd) return;
        const bytes = cmd===3 ? [0xff,0xaa,1,3,0,0x88] : [0xff,0xaa,1,1,1,this.rejectAck?0:1,this.ackCRC??0x88];
        for (const [reportId, frame] of [[0x58,bytes],[0x4b,[0xff,0xaa,1,9,0,0]],[0x4b,bytes]]) {
            const evt = new Event('inputreport');
            const input = this.paddedReports ? new Uint8Array(64) : new Uint8Array(frame.length);
            input.set(frame);
            evt.reportId=reportId; evt.data=new DataView(input.buffer); this.dispatchEvent(evt);
        }
    }
}
class FakeHID extends EventTarget {
    constructor(devices) { super(); this.devices=devices; }
    async getDevices() { return [...this.devices]; }
    async requestDevice({filters}) { this.filters=filters; return this.devices; }
    plug(device) {
        this.devices.push(device);
        this.dispatchEvent(Object.assign(new Event('connect'),{device}));
    }
    unplug(device) {
        this.devices=this.devices.filter(d=>d!==device);
        this.dispatchEvent(Object.assign(new Event('disconnect'),{device}));
    }
}
function rig(options={}) {
    const target = options.target ?? new Headphone(), hid = new FakeHID([target]);
    const store = options.store ?? new Map(), calls=[];
    const account = {value:'A'};
    const storage = {getItem:key=>store.get(key),setItem:(key,val)=>store.set(key,val)};
    const bridge={account:async()=>account.value,deviceIdentity:options.deviceIdentity,accountRequest:async request=>{
        assert.equal(request.account,'A');
        calls.push(request);
        const result=await options.custom?.(request);
        if(result!==undefined) return result;
        const {path,body}=request;
        if(path==='/eq/tuning/encode') return {hex_data:body.cmd===3?query:write};
        if(path==='/eq/tuning/decode'){
            assert.equal(body.vendor_id,'0x31B2');
            if(body.hex_data.startsWith('FFAA0103')) return {cmd:3,result:{code:0,device_info:{
                name:'Feaulle Phantom',product_id:6,product_type:'headphone'}},device_context_token:'ctx',device_context_expires_at:Math.floor(Date.now()/1000)+300};
            return {cmd:1,result:{code:0}};
        }
        if(path==='/eq/tuning/preload') return limits;
        if(path==='/frontend/eqs/'+uuid) return {id:uuid,price:'0.00',product:{id:6},...publicParams};
        if(path==='/frontend/eqs/download') return {encode_data:write};
        assert.fail(path);
    }};
    const controller=createDeviceController({products:options.products??[product],hid,storage,bridge,timeoutMs:40,clock:options.clock});
    const choice=()=>({productID:6,connectionID:controller.state.connectionID,selectionKey:'local:test',title:'测试',settings});
    return {controller,choice,target,hid,store,calls,account};
}
test('WebHID readback uses the numbered input report and a separate output report ID',async()=>{
    const {controller,choice,target,calls,hid} = rig();
    await controller.start(); await controller.connect();
    assert.deepEqual(hid.filters,[{vendorId:0x31b2,productId:0xfa02}]);
    const stages=[];
    await controller.apply(choice(),s=>stages.push(s));
    assert.deepEqual(stages,['检查连接','确认型号','获取配置','写入并等待回执','校验回执']);
    assert.deepEqual(target.sent,[3,1]); assert.equal(target.opened,false);
    assert.equal(calls.find(r=>r.body?.cmd===1).body.overall_gain,-3);
    assert.equal(calls.find(r=>r.body?.cmd===1).context,'ctx');
    assert.equal(controller.state.confirmed.title,'测试');
    hid.unplug(target); await controller.refresh();
    assert.equal(controller.state.confirmed,null);
    hid.devices=[new Headphone()]; await controller.refresh();
    assert.equal(controller.state.confirmed,null); assert.equal(controller.state.lastWrite.title,'测试');
});
test('public preset rechecks identity and free price, including on a stale cached work',async()=>{
    for(const price of [0,'1.00',null,'']) {
        const {controller,choice,target,calls}=rig({custom:r=>r.path==='/frontend/eqs/'+uuid?{id:uuid,product:{id:6},price,...publicParams}:undefined});
        await controller.start();
        const apply=controller.apply({...choice(),selectionKey:'online:'+uuid,presetID:uuid});
        if(price===0) { await apply; assert.deepEqual(target.sent,[3,1]); }
        else { await assert.rejects(apply,/付费/); assert.deepEqual(target.sent,[3]); }
        assert.equal(calls.some(r=>r.path.endsWith('/download')),price===0);
    }
});
test('Windows may pad a numbered input report to a longer sibling report size',async()=>{
    const target = new Headphone();
    target.collections[0].children[0].inputReports = [report(0x4b,7),report(0x54,64)];
    target.paddedReports=true;
    const {controller,choice,calls}=rig({target});
    await controller.start(); await controller.apply(choice());
    assert.equal(controller.state.confirmed.title,'测试');
    assert.ok(calls.filter(r=>r.path==='/eq/tuning/decode').every(r=>r.body.hex_data.length===14));
});
test('accounts, target, context expiry and malformed server frames are checked before writing',async()=>{
    for(const scenario of ['account','mismatch','expired','malformed','swap']) {
        const {controller,choice,target,account,hid} = rig({custom:r=>{
            if(r.path==='/eq/tuning/decode' && ['mismatch','expired'].includes(scenario)) return {cmd:3,result:{device_info:{
                product_type:'headphone',product_id:scenario==='mismatch'?5:6}},device_context_token:'ctx',
                device_context_expires_at:scenario==='expired'?10:Math.floor(Date.now()/1000)+300};
            if(r.body?.cmd!==1) return;
            if(scenario==='account') account.value='B';
            if(scenario==='malformed') return {hex_data:'aaff010908000000000000000000'};
            if(scenario==='swap') hid.unplug(target);
        }});
        await controller.start();
        await assert.rejects(controller.apply(choice()),e=>!e.unconfirmed);
        assert.deepEqual(target.sent,[3]); assert.equal(controller.state.confirmed,null);
    }
});
test('query timeout is distinct from missing, rejected, or undecodable EQ acknowledgement',async()=>{
    for(const scenario of ['query','timeout','negative','decode']) {
        const {controller,choice,target}=rig({custom:r=>{
            if(scenario==='decode' && r.body?.hex_data?.startsWith('FFAA0101')) throw new Error('离线');
        }});
        await controller.start();
        if(scenario==='query') target.noAck=3;
        if(scenario==='timeout') target.noAck=1;
        if(scenario==='negative') target.rejectAck=true;
        await assert.rejects(controller.apply(choice()),e=>scenario==='query'?/EQ 尚未发送/.test(e.message):e.unconfirmed===true);
        assert.equal(controller.state.confirmed,null); assert.equal(controller.state.busy,false); assert.equal(target.opened,false);
    }
});
test('multiple eligible interfaces cannot write and simultaneous applies do not overlap',async()=>{
    const {controller,choice,target,hid}=rig();
    hid.devices.push(new Headphone()); await controller.start();
    assert.equal(controller.state.canWrite,false); await assert.rejects(controller.apply(choice()));
    hid.devices=[target]; await controller.refresh();
    const first = controller.apply(choice());
    await assert.rejects(controller.apply(choice()),/正在处理/);
    await first; assert.deepEqual(target.sent,[3,1]);
});
test('unidentified or shared USB names require a common identity query confirmed by the website',async()=>{
    const target=new Headphone(); target.productName='USB Headset';
    const models=[product,{...product,id:9,short_name:'Other'}];
    const {controller,calls}=rig({target,products:models});
    await controller.start();
    assert.equal(controller.state.connectedProductID,6);
    assert.deepEqual(calls.filter(r=>r.path==='/eq/tuning/encode').map(r=>r.body.product_id),[6,9]);
    const mixed=rig({target,products:models,custom:r=>r.body?.product_id===9?{hex_data:'aaff010300ee'}:undefined});
    await mixed.controller.start(); assert.equal(mixed.controller.state.canWrite,false); assert.deepEqual(target.sent,[3]);
});
test('only declared Feaulle EQ interfaces and known headphone models are eligible',async()=>{
    const {controller,hid,target}=rig();
    target.collections=[]; await controller.start(); assert.equal(controller.state.canWrite,false);
    hid.devices=[Object.assign(new Headphone(),{vendorId:0x1234})]; await controller.refresh(); assert.equal(controller.state.canWrite,false);
});
test('custom gains respect the official band count, manual grid and auto compensation',()=>{
    assert.equal(effectiveOverallGain(settings,limits),-3);
    assert.throws(()=>effectiveOverallGain(settings,{...limits,filter_configs:[]}));
    assert.throws(()=>effectiveOverallGain(settings,{...limits,gain_protocol:{min_db:-1,max_db:10,step_db:3}}));
    assert.equal(effectiveOverallGain({...settings,preamp:3},{...limits,gain_settings:{auto_gain_enabled:false}}),3);
});

function deferred() {
    let resolve;
    const promise = new Promise(r => { resolve = r; });
    return {promise,resolve};
}

test('one immediate, physically verified USB firmware restart preserves the written preset while preview changes', async () => {
    let time = 1000;
    const entered = deferred(), verify = deferred(), replacementQuery = deferred(), nativeIdentity = deferred();
    let requests = 0;
    const {controller,target,hid,choice} = rig({clock:()=>time,deviceIdentity:async ids=>{
        assert.deepEqual(ids,{vendorId:target.vendorId,productId:target.productId});
        if (++requests === 1) return 'unit-A-port-4';
        replacementQuery.resolve();
        return nativeIdentity.promise;
    },custom:r=>{
        if (r.body?.hex_data?.startsWith('FFAA0101')) { entered.resolve(); return verify.promise; }
    }});
    await controller.start();
    const preview = choice();
    const applying = controller.apply(preview);
    await entered.promise;
    preview.title='预览其他曲线'; preview.selectionKey='local:preview'; preview.settings={preamp:1,bands:[]};
    hid.unplug(target); await controller.refresh();
    assert.equal(controller.state.confirmed,null);
    time += 1000;
    hid.plug(new Headphone());
    await replacementQuery.promise;
    time += 9000; // Slow native lookup finishes after the 5 s arrival window.
    nativeIdentity.resolve('unit-A-port-4');
    await controller.refresh();
    assert.equal(controller.state.confirmed,null); // OS identity alone cannot validate the write.
    verify.resolve({cmd:1,result:{code:0}});
    await applying;
    assert.equal(controller.state.confirmed.title,'测试');
    assert.equal(controller.state.confirmed.selectionKey,'local:test');
    assert.equal(controller.state.confirmed.settings.preamp,0);
    assert.equal(requests,2);
    const afterRestart=hid.devices[0];
    hid.unplug(afterRestart); await controller.refresh();
    hid.plug(new Headphone()); await controller.refresh();
    assert.equal(controller.state.confirmed,null);
    assert.equal(controller.state.lastWrite.title,'测试');
});

test('a different physical unit, different USB port, late arrival, or ambiguous attachment never inherits confirmation',async()=>{
    for (const reason of ['serial','port','late','unknown','ambiguous','failLookup']) {
        let token='unit-A-port-2',time=1000;
        const {controller,target,hid,choice}=rig({clock:()=>time,deviceIdentity:async()=>{
            if (token==='error') throw new Error('PnP unavailable');
            return token;
        }});
        await controller.start(); await controller.apply(choice());
        assert.equal(controller.state.confirmed.title,'测试');
        hid.unplug(target); await controller.refresh();
        time+=reason==='late'?5001:1000;
        const tokens={serial:'unit-B-port-2',port:'unit-A-port-3',unknown:null,failLookup:'error'};
        if (Object.hasOwn(tokens,reason)) token=tokens[reason];
        hid.plug(new Headphone());
        if(reason==='ambiguous') hid.plug(new Headphone());
        await controller.refresh();
        assert.equal(controller.state.confirmed,null,reason);
        if(reason==='ambiguous'){ hid.unplug(hid.devices[1]); await controller.refresh(); assert.equal(controller.state.confirmed,null); }
    }
});

test('starting a new app session never promotes even matching device history to current confirmation',async()=>{
    const store=new Map(),deviceIdentity=async()=>'unit-A-port-4';
    const first=rig({store,deviceIdentity});
    await first.controller.start(); await first.controller.apply(first.choice());
    first.controller.dispose();
    const next=rig({store,deviceIdentity});
    await next.controller.start();
    assert.equal(next.controller.state.confirmed,null); assert.equal(next.controller.state.lastWrite.title,'测试');
});

test('server rejection after a verified reconnect never restores an unverified write',async()=>{
    const entered=deferred(),verify=deferred();
    const {controller,target,hid,choice}=rig({deviceIdentity:async()=>'unit-A-port-4',custom:r=>{
        if(r.body?.hex_data?.startsWith('FFAA0101')){ entered.resolve(); return verify.promise; }
    }});
    await controller.start();
    const applying=controller.apply(choice());
    await entered.promise; hid.unplug(target); await controller.refresh();
    hid.plug(new Headphone()); await controller.refresh();
    verify.resolve({cmd:1,result:{code:9}});
    await assert.rejects(applying,/状态码/);
    assert.equal(controller.state.confirmed,null); assert.equal(controller.state.lastWrite,null);
});

test('pass filters ignore leftover gain for both the encoder and automatic headroom',async()=>{
    for (const type of ['lowpass','highpass']) {
        const {controller,choice,calls}=rig({custom:r=>r.path.endsWith('/preload')
            ? {...limits,gain_protocol:{min_db:-10,max_db:10,step_db:1}} : undefined});
        await controller.start();
        await controller.apply({...choice(),settings:{preamp:0,bands:[{type,frequency:1000,q:1,gain:16}]}});
        const payload=calls.find(r=>r.body?.cmd===1).body;
        assert.equal(payload.overall_gain,0);
        assert.equal(payload.eq_bands[0].gain,0);
    }
});

test('swapping unidentified devices starts the new query while the old query is pending', async()=>{
    const first=Object.assign(new Headphone(),{productName:'USB Headset'});
    const second=Object.assign(new Headphone(),{productName:'USB Headset'});
    const entered=deferred(), release=deferred();
    let firstRead=true;
    const {controller,hid}=rig({target:first,products:[product,{...product,id:9,short_name:'Other'}],custom:async r=>{
        if (firstRead && r.body?.cmd===3) {
            firstRead=false; entered.resolve(); await release.promise;
        }
    }});
    const initial=controller.start();
    await entered.promise;
    hid.unplug(first); hid.plug(second);
    try {
        for(let i=0;i<50 && !controller.state.canWrite;i++) await new Promise(r=>setTimeout(r,2));
        assert.equal(controller.state.connectedProductID,6);
        assert.deepEqual(second.sent,[3]);
    } finally { release.resolve(); await initial; }
    assert.deepEqual(first.sent,[]);
    assert.equal(controller.state.connectedProductID,6);
});

test('a new revision of an online preset cannot write against the earlier preview', async()=>{
    const {controller,choice,target}=rig({custom:r=>r.path==='/frontend/eqs/'+uuid
        ? {id:uuid,price:0,product:{id:6},...publicParams,overall_gain:-4}:undefined});
    await controller.start();
    await assert.rejects(controller.apply({...choice(),presetID:uuid}),/参数已更新/);
    assert.deepEqual(target.sent,[3]);
    assert.equal(controller.state.confirmed,null);
});

test('stored official preset writes using USB alone, preserving uncertain results for unknown receipts',async()=>{
    const {controller,choice,target,calls,account}=rig();
    account.value=null;
    target.productName='USB Audio';
    await controller.start();
    const offline={id:uuid,productID:6,settings,hex:write,reportID:0x54};
    const apply=()=>controller.apply({...choice(),presetID:uuid,offline});
    await assert.rejects(apply(),e=>e.unconfirmed);
    assert.equal(controller.state.confirmed,null);
    target.ackCRC=0x2b;
    await apply();
    assert.equal(controller.state.confirmed.title,'测试');
    offline.hex=query;
    await assert.rejects(apply(),/指令/);
    assert.deepEqual(target.sent,[1,1]);
    assert.deepEqual(calls,[]);
});

test('prepare a personal command without applying, then write it without any network request',async()=>{
    const {controller,choice,target,calls,account}=rig();
    await controller.start();
    target.ackCRC=0x2b;
    const request=choice(), packet=await controller.prepareCustom(request,'A');
    assert.deepEqual(target.sent,[3]);
    const before=calls.length;
    account.value=null;
    const offline={...packet,id:'mine',productID:6,settings:request.settings};
    await controller.apply({...request,customID:'mine',offline});
    assert.deepEqual(target.sent,[3,1]);
    assert.equal(calls.length,before);
    assert.equal(controller.state.confirmed.title,request.title);
    await assert.rejects(controller.apply({...request,customID:'mine',offline,settings:{...settings,preamp:-5}}),/不符/);
    assert.deepEqual(target.sent,[3,1]);
});
