// WebHID objects are replaced when the DSP resets. Compare the physical Windows
// USB parent and port before carrying one freshly acknowledged write across it.
const { execFile } = require('node:child_process');
const path = require('node:path');
const { promisify } = require('node:util');

const execute = promisify(execFile);
const query = String.raw`
$ErrorActionPreference = 'Stop'
$prefix = 'USB\VID_' + $env:FEAULLE_ID_VID + '&PID_' + $env:FEAULLE_ID_PID + '\'
$devices = @(Get-PnpDevice -PresentOnly | Where-Object { $_.InstanceId.StartsWith($prefix, [System.StringComparison]::OrdinalIgnoreCase) })
if ($devices.Count -ne 1) { return }
$id = $devices[0].InstanceId
$props = @{}
Get-PnpDeviceProperty -InstanceId $id -KeyName 'DEVPKEY_Device_Capabilities','DEVPKEY_Device_LocationPaths' | ForEach-Object { $props[$_.KeyName] = $_.Data }
$serial = $id.Substring($prefix.Length)
if (([int]$props['DEVPKEY_Device_Capabilities'] -band 0x10) -eq 0 -or !$serial -or $serial.Contains('&') -or $serial -match '^0+$') { return }
$ports = @($props['DEVPKEY_Device_LocationPaths'] | Where-Object { $_ } | Sort-Object -Unique)
if (!$ports.Count) { return }
$inputBytes = [Text.Encoding]::UTF8.GetBytes(($id + '|' + ($ports -join '|')).ToUpperInvariant())
$hash = [Security.Cryptography.SHA256]::Create()
try { [BitConverter]::ToString($hash.ComputeHash($inputBytes)).Replace('-','').ToLowerInvariant() } finally { $hash.Dispose() }
`;

function createIdentityReader(products) {
  const supported = new Set(products.filter(p => p.product_type === 'headphone')
    .map(p => Number(p.vendor_id) + '/' + Number(p.device_product_id)));
  return async function deviceIdentity(device) {
    const vid = device?.vendorId, pid = device?.productId;
    if (process.platform !== 'win32' || !Number.isInteger(vid) || !Number.isInteger(pid) ||
        !supported.has(vid + '/' + pid)) return null;
    const hex = n => n.toString(16).toUpperCase().padStart(4, '0');
    const powershell = path.join(process.env.SystemRoot, 'System32', 'WindowsPowerShell', 'v1.0', 'powershell.exe');
    try {
      const { stdout } = await execute(powershell, ['-NoProfile','-NonInteractive','-Command',query], {
        windowsHide: true, timeout: 10000, maxBuffer: 16384,
        env: {...process.env, FEAULLE_ID_VID: hex(vid), FEAULLE_ID_PID: hex(pid)}
      });
      const identity = stdout.trim();
      return /^[0-9a-f]{64}$/.test(identity) ? identity : null;
    } catch { return null; }
  };
}

module.exports = { createIdentityReader };
