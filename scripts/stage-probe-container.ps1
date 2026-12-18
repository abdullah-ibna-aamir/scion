#requires -Version 7.0
# This script is called by the ARM64 probe only. Stage byte copies for the
# AppContainer so we never have to grant access to the original application,
# the installed host, the logs, or the test profile.
[CmdletBinding()]
param(
    [Parameter(Mandatory)][string]$Run,
    [Parameter(Mandatory)][string]$HostPath,
    [Parameter(Mandatory)][string]$App
)
$ErrorActionPreference = 'Stop'
if (!('Scion.ProbeIdentity' -as [type])) {
    Add-Type -TypeDefinition @'
using System;
using System.Runtime.InteropServices;
using System.Security.Principal;
namespace Scion {
    public static class ProbeIdentity {
        [DllImport("userenv.dll", CharSet = CharSet.Unicode, ExactSpelling = true)]
        static extern int DeriveAppContainerSidFromAppContainerName(string name, out IntPtr result);
        [DllImport("advapi32.dll")]
        static extern IntPtr FreeSid(IntPtr sid);
        public static SecurityIdentifier Fresh() {
            IntPtr sid;
            int hr = DeriveAppContainerSidFromAppContainerName("Scion.Probe." + Guid.NewGuid().ToString("N"), out sid);
            Marshal.ThrowExceptionForHR(hr);
            if (sid == IntPtr.Zero) throw new InvalidOperationException("Missing AppContainer identity");
            try { return new SecurityIdentifier(sid); }
            finally { FreeSid(sid); }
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
$identity = [Scion.ProbeIdentity]::Fresh()
$root = (New-Item -ItemType Directory -Path "$Run\container").FullName
$acl = Get-Acl -LiteralPath $root
$acl.SetAccessRuleProtection($true, $false)
$acl.AddAccessRule([Security.AccessControl.FileSystemAccessRule]::new(
    [Security.Principal.WindowsIdentity]::GetCurrent().User, 'FullControl', 'ContainerInherit,ObjectInherit', 'None', 'Allow'))
$acl.AddAccessRule([Security.AccessControl.FileSystemAccessRule]::new(
    $identity, 'ReadAndExecute', 'ContainerInherit,ObjectInherit', 'None', 'Allow'))
Set-Acl -LiteralPath $root -AclObject $acl
$bundle = Join-Path $root ([IO.Path]::GetFileName($App))
Copy-TrustedProbeTree $HostPath "$root\scion.exe"
Copy-TrustedProbeTree (Join-Path (Split-Path $HostPath) 'lib') "$root\lib"
Copy-TrustedProbeTree $App $bundle
if (Test-Path -LiteralPath "$App.scion-links" -PathType Leaf) {
    Copy-TrustedProbeTree "$App.scion-links" "$bundle.scion-links"
}
[pscustomobject]@{ Sid = $identity.Value; HostPath = "$root\scion.exe"; App = $bundle; Root = $root }
