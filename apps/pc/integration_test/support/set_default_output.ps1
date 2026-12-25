# DEV/TEST ONLY: temporarily sets the Windows default render endpoint for S1-04
# real default-change verification. It uses the undocumented IPolicyConfig COM
# interface (SetDefaultEndpoint, console role only). Always restore the previous
# default in a finally block. ASCII-only for PowerShell 5.1.
param(
  [Parameter(Mandatory=$true)][string]$DeviceId,
  [int]$Role = 0
)
$ErrorActionPreference = 'Stop'
$source = @"
using System;
using System.Runtime.InteropServices;
[ComImport, Guid("870af99c-171d-4f9e-af0d-e63df40c2bc9")]
class PolicyConfigClient {}
[ComImport, Guid("f8679f50-850a-41cf-9c72-430f290290c8"), InterfaceType(ComInterfaceType.InterfaceIsIUnknown)]
interface IPolicyConfig {
  [PreserveSig] int GetMixFormat([MarshalAs(UnmanagedType.LPWStr)] string pszDeviceName, IntPtr ppFormat);
  [PreserveSig] int GetDeviceFormat([MarshalAs(UnmanagedType.LPWStr)] string pszDeviceName, int bDefault, IntPtr ppFormat);
  [PreserveSig] int ResetDeviceFormat([MarshalAs(UnmanagedType.LPWStr)] string pszDeviceName);
  [PreserveSig] int SetDeviceFormat([MarshalAs(UnmanagedType.LPWStr)] string pszDeviceName, IntPtr pEndpointFormat, IntPtr mixFormat);
  [PreserveSig] int GetProcessingPeriod([MarshalAs(UnmanagedType.LPWStr)] string pszDeviceName, int bDefault, out long pmftDefaultPeriod, out long pmftMinimumPeriod);
  [PreserveSig] int SetProcessingPeriod([MarshalAs(UnmanagedType.LPWStr)] string pszDeviceName, ref long pmftPeriod);
  [PreserveSig] int GetShareMode([MarshalAs(UnmanagedType.LPWStr)] string pszDeviceName, out int pMode);
  [PreserveSig] int SetShareMode([MarshalAs(UnmanagedType.LPWStr)] string pszDeviceName, ref int mode);
  [PreserveSig] int GetPropertyValue([MarshalAs(UnmanagedType.LPWStr)] string pszDeviceName, int bFxStore, IntPtr key, IntPtr pv);
  [PreserveSig] int SetPropertyValue([MarshalAs(UnmanagedType.LPWStr)] string pszDeviceName, int bFxStore, IntPtr key, IntPtr pv);
  [PreserveSig] int SetDefaultEndpoint([MarshalAs(UnmanagedType.LPWStr)] string pszDeviceName, int role);
  [PreserveSig] int SetEndpointVisibility([MarshalAs(UnmanagedType.LPWStr)] string pszDeviceName, int visible);
}
public static class PmDefaultOutput {
  public static int Set(string deviceId, int role) {
    var policy = (IPolicyConfig)new PolicyConfigClient();
    return policy.SetDefaultEndpoint(deviceId, role);
  }
}
"@
Add-Type -TypeDefinition $source -Language CSharp
$raw = $DeviceId
if ($raw.StartsWith('wasapi:')) { $raw = $raw.Substring(7) }
$hr = [PmDefaultOutput]::Set($raw, $Role)
Write-Output ("SetDefaultEndpoint hr=0x{0:X8}" -f $hr)
if ($hr -ne 0) { exit 1 }
