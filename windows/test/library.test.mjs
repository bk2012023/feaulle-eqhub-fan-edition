import test from 'node:test';
import assert from 'node:assert/strict';
import {readFile} from 'node:fs/promises';
import {createLibrary} from '../renderer/library.mjs';
import {sameSettings} from '../renderer/eq-settings.mjs';
import {curveValues} from '../renderer/editor.mjs';

const resources = async name => JSON.parse(await readFile(new URL('../../Sources/PhantomStudio/Resources/'+name,import.meta.url)));
function storage() {
    const values = new Map();
    return {getItem:key=>values.get(key)??null,setItem:(key,value)=>values.set(key,value),removeItem:key=>values.delete(key)};
}
const page = (items,total=items.length,has_more=false) => ({items,total,has_more});
const id1 = '00000000-0000-4000-8000-000000000001', id2 = '00000000-0000-4000-8000-000000000002';
const raw = (id,overrides) => ({id,product:{id:6},title:'测试',author:{username:'作者'},is_official:false,price:0,...overrides});
const intro = (title='配置')=>({title,overall_gain:0,filter_configs:[{filter_type_name:'peak',frequency:100,gain:1,q_value:1}]});

test('bundled presets restore the active models, actual bands, official titles and local game icons',async()=>{
    const lib=await createLibrary({resources},storage());
    assert.deepEqual(lib.availableProducts.map(p=>p.id),[6,5,8,7]);
    const rows=lib.presets(6), folk=rows.find(row=>row.title==='民谣');
    assert.equal(folk.isOfficial,true);
    assert.equal((await lib.loadSettings(folk)).bands.length,6);
    assert.ok(rows.some(row=>row.gameTags.some(t=>t.icon?.endsWith('.png'))));
    assert.equal(lib.availableProducts.at(-1).decoderEditorURL,'https://eqhub.feaulle.com/eq/decoder');
});
test('paging follows has_more, guards product and duplicates, and preserves complete catalogue on failure',async()=>{
    let mode='ok';
    const api={resources,publicRequest:async path=>{
        if (path.startsWith('/frontend/eqs/')) return {...raw(path.split('/').at(-1)),...intro(),updated_at:'2026-12-02T10:00:00Z',stats:{downloads:25}};
        if (mode==='wrong') return page([raw(id1,{product:{id:5}})]);
        if (path.endsWith('page=1')) return page([raw(id1)],2,true);
        return page([raw(mode==='duplicate' ? id1 : id2)],2,false);
    }};
    const lib=await createLibrary(api,storage()); const rows=await lib.sync(6);
    assert.deepEqual(rows.map(r=>r.id),[id1,id2]); assert.equal(rows[0].downloads,25);
    assert.equal(rows[0].settings.bands[0].frequency,100);
    for (const invalid of ['duplicate','wrong']) {
        mode=invalid; await assert.rejects(lib.sync(6)); assert.deepEqual(lib.presets(6).map(r=>r.id),[id1,id2]);
    }
});
test('price updates revoke cached parameters, detail failures preserve paid status',async()=>{
    let price=0,fail=false;
    const api={resources,publicRequest:async path=>{
        if (!path.startsWith('/frontend/eqs/')) return page([raw(id1)]);
        if (fail) throw new Error('offline');
        return {...raw(id1,{price}),...intro()};
    }};
    const local=storage(),lib=await createLibrary(api,local);
    await lib.sync(6); assert.ok(lib.presets(6)[0].settings);
    price=10; await lib.sync(6);
    assert.equal(lib.presets(6)[0].settings,null);
    fail=true; await lib.sync(6);
    await assert.rejects(lib.loadSettings(lib.presets(6)[0]),/权限/);
    const reopened=await createLibrary(api,local);
    assert.equal(reopened.presets(6)[0].price,10);
});
test('local drafts are editable and persistent, validated, and separate from account configuration',async()=>{
    const local=storage(); let lib=await createLibrary({resources},local);
    const source=lib.presets(6)[0]; lib.toggleFavorite(source);
    let draft=lib.saveDraft({title:'草稿',productID:6,settings:source.settings});
    lib=await createLibrary({resources},local); assert.equal(lib.isFavorite(source),true);
    draft=lib.saveDraft({...lib.drafts(6)[0],title:'修改',summary:'第二版'});
    assert.equal(lib.drafts(6)[0].id,draft.id); assert.equal(lib.drafts(6).length,1);
    assert.throws(()=>lib.saveDraft({...draft,settings:{preamp:0,bands:[]}})); lib.deleteDraft(draft);
    assert.equal(lib.drafts(6).length,0); assert.ok(lib.presets(6).length>0);
});
test('remote data is account scoped, basic and professional deletes must revalidate target and title',async()=>{
    let name='官网配置', present=true;
    const requests=[],local=storage();
    const api={resources,accountRequest:async({account,path,method})=>{
        requests.push({account,path,method});
        if (path.includes('eq-configs')) return page(present ? [{id:id1,eq_type:'professional'},{id:21,eq_type:'basic'}] : []);
        if (path.includes('scene-presets')) return {auto_gain_enabled:true};
        if (path.includes('eq-basic-mode')) return {title:'基础',target_device_id:6,presets:[{freq:100,gain:2.1,q:1}]};
        if (path.includes('/author')) return {eq_intro:intro(name),target_device_id:6};
        return {};
    }};
    const lib=await createLibrary(api,local); lib.setAccount('a'); const {configurations}=await lib.syncPersonal();
    assert.equal(configurations[1].settings.preamp,-3);
    lib.setAccount('b'); assert.deepEqual(lib.personal(6),[]);
    await assert.rejects(lib.deletePersonal(configurations[0]),/账号/);
    lib.setAccount('a'); assert.equal(lib.personal(6).length,2);
    name='另一个名字'; await assert.rejects(lib.deletePersonal(configurations[0]),/更改/);
    assert.equal(requests.filter(r=>r.method==='DELETE').length,0);
    name='官网配置'; await lib.deletePersonal(configurations[0]); await lib.deletePersonal(configurations[1]);
    assert.deepEqual(requests.filter(r=>r.method==='DELETE').map(r=>r.path),['/frontend/personal/eqs/'+id1,'/frontend/personal/eq-basic-mode?eq_id=21']);
    assert.deepEqual(lib.personal(6),[]);
    present=false; await assert.rejects(lib.deletePersonal(configurations[0]),/不在/);
});
test('an earlier account refresh cannot resurrect an acknowledged deletion',async()=>{
    let fetches=0,release,started;
    const waiting = new Promise(r=>{started=r;});
    const api={resources,accountRequest:async({path})=>{
        if (path.includes('eq-configs')) return page([{id:id1,eq_type:'professional'}]);
        if (path.includes('/author')) {
            if (++fetches===2) { started(); await new Promise(r=>{release=r;}); }
            return {eq_intro:intro(),target_device_id:6};
        }
        return {};
    }};
    const lib=await createLibrary(api,storage()); lib.setAccount('a');
    const [item]=(await lib.syncPersonal()).configurations;
    const stale=lib.syncPersonal(); await waiting;
    await lib.deletePersonal(item); release(); await stale;
    assert.deepEqual(lib.personal(6),[]);
});
test('chart response matches flat preamp, narrow boosts and low-pass slope',()=>{
    const band={frequency:Math.sqrt(20*20000),q:1,gain:6,type:'peak'};
    const values=curveValues({preamp:-2,bands:[band]},3);
    assert.ok(Math.abs(values[1]-4)<1e-8);
    assert.deepEqual(curveValues({preamp:-2,bands:[{...band,gain:0}]},3),[-2,-2,-2]);
    const pass=curveValues({preamp:0,bands:[{...band,type:'lowpass',q:5}]},3);
    assert.ok(pass[0]>pass[2]+30);
});

test('same-ID updates replace the disk snapshot; offline startup keeps the last successful date and parameters',async()=>{
    let gain=2, offline=false;
    const local=storage();
    const api={resources,publicRequest:async path=>{
        if(offline)throw new Error('offline');
        if(path.includes('/frontend/eqs/'))return {...raw(id1),...intro(),overall_gain:gain};
        return page([raw(id1,{is_official:true})]);
    }};
    let lib=await createLibrary(api,local);
    await lib.sync(6);
    const written=lib.presets(6)[0].settings;
    assert.ok(sameSettings(written,structuredClone(written)));
    gain=3;
    await lib.sync(6);
    assert.equal(sameSettings(lib.presets(6)[0].settings,written),false);
    assert.equal(sameSettings(null,written),false);
    const stamp=lib.syncedAt(6);
    assert.ok(Number.isFinite(stamp));
    offline=true;
    lib=await createLibrary(api,local);
    await assert.rejects(lib.sync(6),/offline/);
    assert.equal(lib.syncedAt(6),stamp);
    assert.equal((await lib.loadSettings(lib.presets(6)[0])).preamp,3);
    assert.equal(lib.presets(6).length,1);
});

test('initial download, incremental changes, restart, revocation and retry use one file per eligible preset',async()=>{
    const disk=new Map();
    const local={get length(){return disk.size;},key:i=>[...disk.keys()][i],getItem:k=>disk.get(k),
        setItem:(k,v)=>disk.set(k,v),removeItem:k=>disk.delete(k)};
    const settings={preamp:0,bands:[{type:'peak',frequency:100,gain:1,q:1}]};
    const make=id=>({id,productID:6,price:0,settings,source:'preset',updatedAt:'v1'});
    const rows=[make(id1),make(id2)];
    const downloaded=[];
    const api={resources,accountRequest:async({path,body})=>{
        if(body){downloaded.push(body.eq_id);return {encode_data:'aaff010108000000000000000000'};}
        const row=rows.find(r=>path.endsWith(r.id));
        return {id:row.id,product:{id:6},price:0,updated_at:row.updatedAt,...intro()};
    }};
    let lib=await createLibrary(api,local);
    lib.setAccount('a');
    assert.deepEqual(await lib.syncOffline(6,rows),{ready:2,missing:0});
    lib=await createLibrary(api,local);
    assert.ok(await lib.offlinePacket(rows[0]));
    lib.setAccount('a');
    await lib.syncOffline(6,rows);
    assert.deepEqual(downloaded,[id1,id2]);
    rows[0].downloadSource={configURL:'',reportID:0x54};
    rows[0].updatedAt='download-counter-update';
    assert.equal(await lib.offlinePacket({...rows[0],settings:{...settings,preamp:2}}),null);
    assert.equal(await lib.offlinePacket({...rows[0],downloadSource:{configURL:null,reportID:0x53}}),null);
    await lib.syncOffline(6,rows);
    assert.deepEqual(downloaded,[id1,id2]);
    rows[1].updatedAt='v2';
    assert.equal(await lib.offlinePacket(rows[1]),null);
    await lib.syncOffline(6,rows);
    assert.deepEqual(downloaded,[id1,id2,id2]);
    disk.set([...disk.keys()].find(k=>k.endsWith(id1)),'corrupt');
    assert.equal(await lib.offlinePacket(rows[0]),null);
    await lib.syncOffline(6,rows);
    assert.deepEqual(downloaded,[id1,id2,id2,id1]);
    await lib.syncOffline(6,[{...rows[0],price:1}]);
    assert.equal(await lib.offlinePacket(rows[0]),null);
    assert.equal(await lib.offlinePacket(rows[1]),null);
});

test('offline draft commands survive restart and edits invalidate the old command',async()=>{
    const backing=storage(), api={resources}, lib=await createLibrary(api,backing);
    lib.setAccount('A');
    const draft=lib.saveDraft({productID:6,title:'copy',settings:{preamp:0,bands:[{type:'peak',frequency:80,q:1,gain:2}]}});
    let preparations=0;
    const encode=async()=>{preparations++;return {hex:'aaff010108000000000000000000',reportID:84};};
    await lib.prepareCustomFiles(6,encode);await lib.prepareCustomFiles(6,encode);
    assert.equal(preparations,1);
    const reopened=await createLibrary(api,backing);
    assert.ok(await reopened.offlinePacket(reopened.drafts(6)[0]));
    const edited=reopened.saveDraft({...draft,settings:{...draft.settings,preamp:-1}});
    assert.equal(await reopened.offlinePacket(edited),null);
});
