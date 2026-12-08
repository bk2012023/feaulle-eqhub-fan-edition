export const usesGain = type => type !== 'lowpass' && type !== 'highpass';
export const filterGain = band => usesGain(band.type) ? band.gain : 0;

export function sameSettings(a, b) {
    return !!a && !!b && a.preamp === b.preamp && Array.isArray(a.bands) && Array.isArray(b.bands)
        && a.bands.length === b.bands.length && a.bands.every((band, i) =>
            ['type', 'frequency', 'gain', 'q'].every(key => band[key] === b.bands[i]?.[key]));
}
