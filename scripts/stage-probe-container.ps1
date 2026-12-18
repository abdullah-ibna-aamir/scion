#requires -Version 7.0
# This script is called by the ARM64 probe only. Stage byte copies for the
# AppContainer so we never have to grant access to the original application,
# the installed host, the logs, or the test profile.
[CmdletBinding()]
param(
    [Parameter(Mandatory)][string]$Run,
    [Parameter(Mandatory)][string]$HostPath,
    [Parameter(Mandatory)][string]$App,
    [switch]$ReuseBundle
)
$ErrorActionPreference = 'Stop'
if (!('Scion.VerifiedProbe' -as [type])) {
    Add-Type -TypeDefinition @'
using System;
using System.Runtime.InteropServices;
using System.Security.Principal;
namespace Scion {
    public static class VerifiedProbe {
        [DllImport("userenv.dll", CharSet = CharSet.Unicode, ExactSpelling = true)]
        static extern int DeriveAppContainerSidFromAppContainerName(string name, out IntPtr result);
        [DllImport("advapi32.dll")]
        static extern IntPtr FreeSid(IntPtr sid);
        public static SecurityIdentifier Identity(Guid id) {
            IntPtr sid;
            int hr = DeriveAppContainerSidFromAppContainerName("Scion.Probe." + id.ToString("N"), out sid);
            Marshal.ThrowExceptionForHR(hr);
            if (sid == IntPtr.Zero) throw new InvalidOperationException("Missing AppContainer identity");
            try { return new SecurityIdentifier(sid); }
            finally { FreeSid(sid); }
        }
        public static void Verify(string a, string b) {
            var flags = System.IO.File.GetAttributes(a);
            var other = System.IO.File.GetAttributes(b);
            const System.IO.FileAttributes dir = System.IO.FileAttributes.Directory;
            if (((flags | other) & System.IO.FileAttributes.ReparsePoint) != 0 || (flags & dir) != (other & dir))
                throw new System.IO.IOException("Unsafe bundle entry");
            if ((flags & dir) != 0) {
                var src = System.IO.Directory.GetFileSystemEntries(a);
                var dst = System.IO.Directory.GetFileSystemEntries(b);
                Array.Sort(src, StringComparer.Ordinal);
                Array.Sort(dst, StringComparer.Ordinal);
                if (src.Length != dst.Length) throw new System.IO.IOException("Different bundle entry count");
                for (int i=0; i<src.Length; i++) {
                    if (System.IO.Path.GetFileName(src[i]) != System.IO.Path.GetFileName(dst[i]))
                        throw new System.IO.IOException("Unexpected cached bundle name");
                    Verify(src[i],dst[i]);
                }
            } else {
                using (var x = System.IO.File.OpenRead(a))
                using (var y = System.IO.File.OpenRead(b))
                using (var sha = System.Security.Cryptography.SHA256.Create()) {
                    if (x.Length != y.Length || !System.Linq.Enumerable.SequenceEqual(sha.ComputeHash(x),sha.ComputeHash(y)))
                        throw new System.IO.IOException("Cached bundle differs from source");
                }
            }
        }
    }
}
'@
}
function Copy-TrustedProbeTree([string]$From, [string]$To) {
    $item = Get-Item -LiteralPath $From -Force
    if ($item.Attributes -band [IO.FileAttributes]::ReparsePoint) {
        throw 'The isolated probe only accepts extracted regular files and a .scion-links sidecar'
    }
    if (!$item.PSIsContainer) {
        [IO.File]::Copy($item.FullName, $To, $false)
        return
    }
    if ($To.StartsWith($item.FullName + '\',[StringComparison]::OrdinalIgnoreCase)) {
        throw 'The staging directory must be outside the source tree'
    }
    [void][IO.Directory]::CreateDirectory($To)
    foreach ($child in $item.EnumerateFileSystemInfos()) {
        Copy-TrustedProbeTree $child.FullName ([IO.Path]::Combine($To,$child.Name))
    }
}
function New-ProbeDirectory([string]$Path, [Security.Principal.SecurityIdentifier]$Identity) {
$root = (New-Item -ItemType Directory -Path $Path).FullName
$acl = Get-Acl -LiteralPath $root
$acl.SetAccessRuleProtection($true, $false)
$acl.AddAccessRule([Security.AccessControl.FileSystemAccessRule]::new(
    [Security.Principal.WindowsIdentity]::GetCurrent().User, 'FullControl', 'ContainerInherit,ObjectInherit', 'None', 'Allow'))
$acl.AddAccessRule([Security.AccessControl.FileSystemAccessRule]::new(
    $identity, 'ReadAndExecute', 'ContainerInherit,ObjectInherit', 'None', 'Allow'))
Set-Acl -LiteralPath $root -AclObject $acl
return $root
}
$id = [guid]::NewGuid()
$existing = $false
if ($ReuseBundle) {
    $cache = Join-Path (Split-Path $Run) 'verified-bundle'
    $stamp = Join-Path $cache 'identity.txt'
    $existing = Test-Path -LiteralPath $cache
    if ($existing) {
        foreach ($path in $cache,$stamp) {
            if ((Get-Item -LiteralPath $path -Force).Attributes -band [IO.FileAttributes]::ReparsePoint) { throw 'Unsafe cache' }
        }
        $id = [guid]::ParseExact([IO.File]::ReadAllText($stamp),'N')
    }
}
$identity = [Scion.VerifiedProbe]::Identity($id)
$root = New-ProbeDirectory "$Run\container" $identity
$content = $root
if ($ReuseBundle) {
    if (!$existing) { $null = New-ProbeDirectory $cache $identity }
    $content = $cache
}
$bundle = Join-Path $content ([IO.Path]::GetFileName($App))
Copy-TrustedProbeTree $HostPath "$root\scion.exe"
Copy-TrustedProbeTree (Join-Path (Split-Path $HostPath) 'lib') "$root\lib"
$links = Test-Path -LiteralPath "$App.scion-links" -PathType Leaf
if (!$existing) {
    Copy-TrustedProbeTree $App $bundle
    if ($links) { Copy-TrustedProbeTree "$App.scion-links" "$bundle.scion-links" }
}
if ($ReuseBundle) {
    [Scion.VerifiedProbe]::Verify($App,$bundle)
    if ($links) { [Scion.VerifiedProbe]::Verify("$App.scion-links","$bundle.scion-links") }
    elseif (Test-Path -LiteralPath "$bundle.scion-links") { throw 'Unexpected cached link records' }
    if (!$existing) { [IO.File]::WriteAllText($stamp,$id.ToString('N')) }
}
[pscustomobject]@{ Sid = $identity.Value; HostPath = "$root\scion.exe"; App = $bundle; Root = $root }
