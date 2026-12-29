# Gives Pro Control USB devices Windows' own WinUSB driver.
# Run by the "Pro Control USB driver" scheduled task. Writes bind.log beside this file.
$ErrorActionPreference = 'Stop'

# Interface ID that Pro Control Studio searches for (from the vendor's own driver).
$studioGuid = '{87EC2245-3477-4698-AEE2-9BC640A0FFE7}'
$log = Join-Path $PSScriptRoot 'bind.log'
function Log($m) { "$(Get-Date -Format s) $m" | Add-Content -LiteralPath $log }

# Only devices with no driver (problem code 28). Working devices are left alone.
$todo = @(Get-PnpDevice -PresentOnly | Where-Object {
    $_.InstanceId -match '^USB\\VID_13BD&PID_(8000|8100|8101|8102)\\' -and [int]$_.Problem -eq 28 })
if (-not $todo) { return }

Add-Type -TypeDefinition @'
using System; using System.ComponentModel; using System.Runtime.InteropServices; using System.Text;
public static class Bind {
  [StructLayout(LayoutKind.Sequential)]
  struct DevInfo { public int cb; public Guid cls; public int inst; public IntPtr r; }
  [StructLayout(LayoutKind.Sequential, CharSet = CharSet.Unicode)]
  struct Params { public int cb; public int Flags; public int FlagsEx; public IntPtr hwnd, h1, ctx, q, cir; public int res;
    [MarshalAs(UnmanagedType.ByValTStr, SizeConst = 260)] public string path; }
  [StructLayout(LayoutKind.Sequential, CharSet = CharSet.Unicode)]
  struct Driver { public int cb; public int type; public IntPtr r;
    [MarshalAs(UnmanagedType.ByValTStr, SizeConst = 256)] public string desc;
    [MarshalAs(UnmanagedType.ByValTStr, SizeConst = 256)] public string mfg;
    [MarshalAs(UnmanagedType.ByValTStr, SizeConst = 256)] public string prov; public long date; public ulong ver; }

  [DllImport("setupapi", SetLastError = true)] static extern IntPtr SetupDiCreateDeviceInfoList(IntPtr g, IntPtr h);
  [DllImport("setupapi", SetLastError = true)] static extern bool SetupDiDestroyDeviceInfoList(IntPtr s);
  [DllImport("setupapi", SetLastError = true, CharSet = CharSet.Unicode)] static extern bool SetupDiOpenDeviceInfoW(IntPtr s, string id, IntPtr h, int f, ref DevInfo d);
  [DllImport("setupapi", SetLastError = true, CharSet = CharSet.Unicode)] static extern bool SetupDiGetDeviceInstallParamsW(IntPtr s, ref DevInfo d, ref Params p);
  [DllImport("setupapi", SetLastError = true, CharSet = CharSet.Unicode)] static extern bool SetupDiSetDeviceInstallParamsW(IntPtr s, ref DevInfo d, ref Params p);
  [DllImport("setupapi", SetLastError = true, CharSet = CharSet.Unicode)] static extern bool SetupDiSetDeviceRegistryPropertyW(IntPtr s, ref DevInfo d, int prop, byte[] b, int n);
  [DllImport("setupapi", SetLastError = true)] static extern bool SetupDiBuildDriverInfoList(IntPtr s, ref DevInfo d, int t);
  [DllImport("setupapi", SetLastError = true, CharSet = CharSet.Unicode)] static extern bool SetupDiEnumDriverInfoW(IntPtr s, ref DevInfo d, int t, int i, ref Driver v);
  [DllImport("setupapi", SetLastError = true, CharSet = CharSet.Unicode)] static extern bool SetupDiSetSelectedDriverW(IntPtr s, ref DevInfo d, ref Driver v);
  [DllImport("newdev", SetLastError = true)] static extern bool DiInstallDevice(IntPtr h, IntPtr s, ref DevInfo d, ref Driver v, int f, out bool reboot);

  static void Check(bool ok, string what) {
    if (ok) return;
    int e = Marshal.GetLastWin32Error();
    throw new Exception(what + " failed 0x" + e.ToString("X8") + " " + new Win32Exception(e).Message);
  }

  // Same as Device Manager's "Let me pick from a list" > Universal Serial Bus devices > WinUsb Device.
  public static string Run(string id, string inf, string want) {
    IntPtr s = SetupDiCreateDeviceInfoList(IntPtr.Zero, IntPtr.Zero);
    try {
      DevInfo d = new DevInfo(); d.cb = Marshal.SizeOf(typeof(DevInfo));
      Check(SetupDiOpenDeviceInfoW(s, id, IntPtr.Zero, 0, ref d), "open device");
      byte[] cls = Encoding.Unicode.GetBytes("{88BAE032-5A81-49f0-BC3D-A4FF138216D6}\0");
      Check(SetupDiSetDeviceRegistryPropertyW(s, ref d, 8, cls, cls.Length), "set class"); // SPDRP_CLASSGUID
      Params p = new Params(); p.cb = Marshal.SizeOf(typeof(Params));
      Check(SetupDiGetDeviceInstallParamsW(s, ref d, ref p), "get install params");
      p.Flags |= 0x10000;   // DI_ENUMSINGLEINF
      p.FlagsEx |= 0x800;   // DI_FLAGSEX_ALLOWEXCLUDEDDRVS
      p.path = inf;
      Check(SetupDiSetDeviceInstallParamsW(s, ref d, ref p), "set install params");
      Check(SetupDiBuildDriverInfoList(s, ref d, 1), "list drivers"); // SPDIT_CLASSDRIVER
      for (int i = 0; ; i++) {
        Driver v = new Driver(); v.cb = Marshal.SizeOf(typeof(Driver));
        if (!SetupDiEnumDriverInfoW(s, ref d, 1, i, ref v)) break;
        if (v.desc != want) continue;
        Check(SetupDiSetSelectedDriverW(s, ref d, ref v), "select driver");
        bool reboot;
        Check(DiInstallDevice(IntPtr.Zero, s, ref d, ref v, 0, out reboot), "install driver");
        return "installed " + v.desc + " from " + v.prov + ", reboot needed: " + reboot;
      }
      throw new Exception("'" + want + "' not found in " + inf);
    } finally { SetupDiDestroyDeviceInfoList(s); }
  }
}
'@

foreach ($dev in $todo) {
    $id = $dev.InstanceId
    try {
        Log "$id has no driver; binding"
        $key = "HKLM:\SYSTEM\CurrentControlSet\Enum\$id\Device Parameters"
        # Set the ID before installing, so the device starts once, already carrying it.
        if (-not (Test-Path -LiteralPath $key)) { New-Item -Path $key -Force | Out-Null }
        New-ItemProperty -LiteralPath $key -Name DeviceInterfaceGUIDs -PropertyType MultiString -Value $studioGuid -Force | Out-Null
        $result = [Bind]::Run($id, "$env:WINDIR\INF\winusb.inf", 'WinUsb Device')
        if ((Get-ItemProperty -LiteralPath $key).DeviceInterfaceGUIDs -notcontains $studioGuid) {
            New-ItemProperty -LiteralPath $key -Name DeviceInterfaceGUIDs -PropertyType MultiString -Value $studioGuid -Force | Out-Null
            pnputil /restart-device "$id" | Out-Null
        }
        Log "$id $result"
    } catch { Log "$id ERROR $_" }
}
