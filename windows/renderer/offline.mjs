// Bind vendor commands to their source, device and exact parameter snapshot.
import {sameSettings} from './eq-settings.mjs';

const prefix = 'feaulle.offline-eq.v1.';
const custom = row => row?.source === 'draft' || (row?.source === 'personal' && !!row.account);
const key = row => custom(row) ? 'feaulle.custom-eq.v1.' + JSON.stringify([row.source,row.account ?? null,row.productID,row.id])
    : prefix + row.productID + '.' + row.id;
export const supportsOffline = id => [5,6,8].includes(id);
function eligible(row) {
    if (!row || !supportsOffline(row.productID) || !row.settings?.bands?.length) return false;
    if (custom(row)) return typeof row.id === 'string' && !!row.id;
    return row.source === 'preset' && row.price === 0 && /^[0-9a-f]{8}(?:-[0-9a-f]{4}){3}-[0-9a-f]{12}$/i.test(row.id);
}

export function commandBytes(packet, settings) {
    const hex = packet.hex;
    if (typeof hex !== 'string' || !/^(?:[0-9a-f]{2}){6,512}$/i.test(hex) ||
        !Number.isInteger(packet.reportID) || packet.reportID < 1 || packet.reportID > 255) throw Error('离线 EQ 文件无效。');
    const bytes = Uint8Array.from(hex.match(/../g), s => parseInt(s,16));
    const count = settings.bands.length;
    if (count < 1 || count > 8 || bytes[0] !== 0xaa || bytes[1] !== 0xff || bytes[2] !== 1 || bytes[3] !== 1 ||
        bytes[4] !== 2 + count * 6 || bytes.length < bytes[4]+6 || bytes.slice(bytes[4]+6).some(Boolean)) throw Error('离线指令与预设不匹配。');
    return bytes;
}

async function digest(payload) {
    const bytes = await crypto.subtle.digest('SHA-256',new TextEncoder().encode(payload));
    return Array.from(new Uint8Array(bytes), b => b.toString(16).padStart(2,'0')).join('');
}

export function offlineLibrary(storage) {
    async function read(row) {
        if (!eligible(row)) return null;
        try {
            const value = JSON.parse(storage.getItem(key(row)));
            if (!value || value.sum !== await digest(value.payload)) return null;
            const packet = JSON.parse(value.payload);
            if (packet.id !== row.id || packet.productID !== row.productID || (custom(row) ? packet.ownerKey !== key(row) : row.downloadSource ? (packet.reportID !== row.downloadSource.reportID ||
                (packet.configURL ?? '') !== (row.downloadSource.configURL ?? '')) : packet.revision !== row.updatedAt) ||
                !sameSettings(packet.settings,row.settings)) return null;
            commandBytes(packet,row.settings);
            return packet;
        } catch { return null; }
    }
    async function save(row, hex, reportID, configURL) {
        if (!eligible(row)) throw Error('此作品没有公开的耳机配置。');
        const packet = {ownerKey:custom(row) ? key(row) : undefined,id:row.id,productID:row.productID,revision:row.updatedAt,settings:row.settings,configURL,
            hex:typeof hex === 'string' ? hex.replace(/[ \t\r\n]/g,'') : null, reportID};
        commandBytes(packet,row.settings);
        const payload = JSON.stringify(packet);
        storage.setItem(key(row),JSON.stringify({payload,sum:await digest(payload)}));
    }
    function reconcile(id,rows) {
        const keep = new Set(rows.filter(eligible).map(key));
        for (let i=storage.length-1; i>=0; i--) {
            const name = storage.key(i);
            if (name?.startsWith(prefix+id+'.') && !keep.has(name)) storage.removeItem(name);
        }
    }
    return {read,save,reconcile,remove:row => storage.removeItem(key(row))};
}
