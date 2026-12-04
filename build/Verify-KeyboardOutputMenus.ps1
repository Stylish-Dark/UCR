$ErrorActionPreference = 'Stop'
$directory = Join-Path $env:RUNNER_TEMP 'UCR-Visual-Audit'
New-Item -ItemType Directory -Path $directory -Force | Out-Null
$sourceBuild = (Resolve-Path '.\UCR\bin\Release').Path
Copy-Item -LiteralPath $sourceBuild -Destination '.\release' -Recurse
$exe = (Resolve-Path '.\release\UCR.exe').Path
$mockPath = Join-Path (Split-Path $exe) 'Providers\UcrAuditOutput'
New-Item -ItemType Directory -Path $mockPath -Force | Out-Null
$originalVJoy = Join-Path (Split-Path $exe) 'Providers\Core_vJoyInterfaceWrap'
if (Test-Path -LiteralPath $originalVJoy) { Remove-Item -LiteralPath $originalVJoy -Recurse -Force }
$originalKeyboardProvider = Join-Path (Split-Path $exe) 'Providers\Core_Interception'
if (Test-Path -LiteralPath $originalKeyboardProvider) { Remove-Item -LiteralPath $originalKeyboardProvider -Recurse -Force }
$nativeViGEm = Join-Path (Split-Path $exe) 'Providers\Core_ViGEm'
if (Test-Path -LiteralPath $nativeViGEm) { Remove-Item -LiteralPath $nativeViGEm -Recurse -Force }
$mockSource = Join-Path $env:RUNNER_TEMP 'UcrAuditOutput.cs'
@'
using System.ComponentModel.Composition;
using HidWizards.IOWrapper.DataTransferObjects;
using HidWizards.IOWrapper.ProviderInterface.Interfaces;
[Export(typeof(IProvider))]
public class UcrAuditOutput : IOutputProvider
{
    public virtual string ProviderName { get { return "UcrAuditOutput"; } }
    public bool IsLive { get { return true; } }
    public void RefreshLiveState() { }
    public void RefreshDevices() { }
    public void Dispose() { }
    public bool SubscribeOutputDevice(OutputSubscriptionRequest request) { return true; }
    public bool UnSubscribeOutputDevice(OutputSubscriptionRequest request) { return true; }
    public bool SetOutputState(OutputSubscriptionRequest request, BindingDescriptor binding, int state) { return true; }
    public DeviceReport GetOutputDeviceReport(DeviceDescriptor descriptor)
    {
        var device = new DeviceReport {
            DeviceName = "Audit virtual controller",
            DeviceDescriptor = new DeviceDescriptor { DeviceHandle = "audit", DeviceInstance = 0 }
        };
        var node = new DeviceReportNode { Title = "Buttons" };
        for (var i = 0; i < 4; i++)
            node.Bindings.Add(new BindingReport {
                Title = "Audit " + (char)('A' + i), Category = BindingCategory.Momentary,
                BindingDescriptor = new BindingDescriptor { Type = BindingType.Button, Index = i }
            });
        device.Nodes.Add(node);
        var dpad = new DeviceReportNode { Title = "DPad" };
        for (var i = 0; i < 4; i++)
            dpad.Bindings.Add(new BindingReport {
                Title = new[] { "Up", "Right", "Down", "Left" }[i], Category = BindingCategory.Momentary,
                BindingDescriptor = new BindingDescriptor { Type = BindingType.POV, Index = i, SubIndex = 0 }
            });
        device.Nodes.Add(dpad);
        var axes = new DeviceReportNode { Title = "Axes" };
        foreach (var axis in new[] { "LX", "LY", "LT", "RT" })
            axes.Bindings.Add(new BindingReport {
                Title = axis, Category = BindingCategory.Signed,
                BindingDescriptor = new BindingDescriptor {
                    Type = BindingType.Axis, Index = System.Array.IndexOf(new[] { "LX", "LY", "LT", "RT" }, axis)
                }
            });
        device.Nodes.Add(axes);
        return device;
    }
    public virtual ProviderReport GetOutputList()
    {
        var report = new ProviderReport {
            Title = ProviderName, API = "Audit",
            ProviderDescriptor = new ProviderDescriptor { ProviderName = ProviderName }
        };
        var state = System.IO.Path.Combine(System.Environment.GetEnvironmentVariable("RUNNER_TEMP"),
            "ucr-output-fixture-state.txt");
        var mode = System.IO.File.Exists(state) ? System.IO.File.ReadAllText(state).Trim() : "";
        if (mode != "disconnected") {
            var device = GetOutputDeviceReport(default(DeviceDescriptor));
            if (mode == "reconnected") device.Nodes[0].Bindings[0].Title = "Reconnected A";
            report.Devices.Add(device);
        }
        if (mode != "disconnected") {
            var standby = GetOutputDeviceReport(default(DeviceDescriptor));
            standby.DeviceName = "Audit standby controller";
            standby.DeviceDescriptor = new DeviceDescriptor { DeviceHandle = "audit-standby", DeviceInstance = 0 };
            report.Devices.Add(standby);
        }
        var buttonsOnly = GetOutputDeviceReport(default(DeviceDescriptor));
        buttonsOnly.DeviceName = "Audit button-only output";
        buttonsOnly.DeviceDescriptor = new DeviceDescriptor { DeviceHandle = "audit-buttons", DeviceInstance = 0 };
        while (buttonsOnly.Nodes.Count > 1) buttonsOnly.Nodes.RemoveAt(buttonsOnly.Nodes.Count - 1);
        buttonsOnly.Nodes[0].Bindings[0].Title = "Primary A";
        report.Devices.Add(buttonsOnly);
        return report;
    }
}
[Export(typeof(IProvider))]
public sealed class UcrAuditVJoy : UcrAuditOutput
{
    public override string ProviderName { get { return "Core_vJoyInterfaceWrap"; } }
    public override ProviderReport GetOutputList() {
        var report = new ProviderReport {
            Title = ProviderName, API = "Audit",
            ProviderDescriptor = new ProviderDescriptor { ProviderName = ProviderName }
        };
        var secondary = GetOutputDeviceReport(default(DeviceDescriptor));
        secondary.DeviceName = "Audit secondary controller";
        secondary.DeviceDescriptor = new DeviceDescriptor { DeviceHandle = "audit-secondary", DeviceInstance = 0 };
        secondary.Nodes[2].Bindings[2].Title = "RX";
        secondary.Nodes[2].Bindings[3].Title = "RY";
        var secondHat = new DeviceReportNode { Title = "Hat 2" };
        for (var i = 0; i < 4; i++)
            secondHat.Bindings.Add(new BindingReport {
                Title = new[] { "Up", "Right", "Down", "Left" }[i],
                Category = BindingCategory.Momentary,
                BindingDescriptor = new BindingDescriptor { Type = BindingType.POV, Index = i + 4, SubIndex = 0 }
            });
        secondary.Nodes.Add(secondHat);
        report.Devices.Add(secondary);
        return report;
    }
}
// Descriptor tables match IOWrapper 4ef0a847, Core_ViGEm DeviceHandler,
// Xb360Handler and DS4Handler. This fixture tests UCR without installing a bus driver.
[Export(typeof(IProvider))]
public sealed class UcrAuditViGEm : UcrAuditOutput
{
    public override string ProviderName { get { return "Core_ViGEm"; } }
    private DeviceReport Gamepad(string handle)
    {
        bool sony = handle == "ds4";
        DeviceReport device = new DeviceReport {
            DeviceName = sony ? "Audit PlayStation output" : "Audit Xbox 360 output",
            DeviceDescriptor = new DeviceDescriptor { DeviceHandle = handle, DeviceInstance = 0 } };
        DeviceReportNode axes = new DeviceReportNode { Title = "Axes" };
        string[] names = sony ? new[] { "LX", "LY", "RX", "RY", "L2 (LT)", "R2 (RT)" }
            : new[] { "LX", "LY", "RX", "RY", "LT", "RT" };
        for (int i = 0; i < names.Length; i++) axes.Bindings.Add(new BindingReport {
            Title = names[i], Category = i < 4 ? BindingCategory.Signed : BindingCategory.Unsigned,
            BindingDescriptor = new BindingDescriptor { Type = BindingType.Axis, Index = i } });
        device.Nodes.Add(axes);
        DeviceReportNode buttons = new DeviceReportNode { Title = "Buttons" };
        names = sony ? new[] { "Cross", "Circle", "Square", "Triangle", "L1", "R1", "LS", "RS", "Share", "Options", "L2", "R2", "PS", "TouchPad Click" }
            : new[] { "A", "B", "X", "Y", "LB", "RB", "LS", "RS", "Back", "Start" };
        for (int i = 0; i < names.Length; i++) buttons.Bindings.Add(new BindingReport {
            Title = names[i], Category = BindingCategory.Momentary,
            BindingDescriptor = new BindingDescriptor { Type = BindingType.Button, Index = i } });
        device.Nodes.Add(buttons);
        DeviceReportNode dpad = new DeviceReportNode { Title = "DPad" };
        names = new[] { "Up", "Right", "Down", "Left" };
        for (int i = 0; i < names.Length; i++) dpad.Bindings.Add(new BindingReport {
            Title = names[i], Category = BindingCategory.Momentary,
            BindingDescriptor = new BindingDescriptor { Type = BindingType.POV, Index = i } });
        device.Nodes.Add(dpad);
        return device;
    }
    public override ProviderReport GetOutputList()
    {
        ProviderReport report = new ProviderReport { Title = ProviderName, API = "Audit",
            ProviderDescriptor = new ProviderDescriptor { ProviderName = ProviderName } };
        report.Devices.Add(Gamepad("xb360")); report.Devices.Add(Gamepad("ds4"));
        return report;
    }
}
[Export(typeof(IProvider))]
public sealed class UcrAuditKeyboard : IInputProvider, IBindModeProvider, IOutputProvider
{
    public string ProviderName { get { return "Core_Interception"; } }
    public void SetDetectionMode(DetectionMode mode, DeviceDescriptor device,
        System.Action<ProviderDescriptor, DeviceDescriptor, BindingReport, short> callback = null) { }
    public bool IsLive { get { return true; } }
    public void RefreshLiveState() { }
    public void RefreshDevices() { }
    public void Dispose() { }
    public bool SubscribeOutputDevice(OutputSubscriptionRequest request) { return true; }
    public bool UnSubscribeOutputDevice(OutputSubscriptionRequest request) { return true; }
    public bool SetOutputState(OutputSubscriptionRequest request, BindingDescriptor binding, int state) { return true; }
    public DeviceReport GetOutputDeviceReport(DeviceDescriptor descriptor) { return GetInputDeviceReport(descriptor); }
    public ProviderReport GetOutputList() { return GetInputList(); }
    public bool SubscribeInput(InputSubscriptionRequest request) { return true; }
    public bool UnsubscribeInput(InputSubscriptionRequest request) { return true; }
    public DeviceReport GetInputDeviceReport(DeviceDescriptor descriptor)
    {
        var device = new DeviceReport {
            DeviceName = "K: Audit keyboard",
            DeviceDescriptor = new DeviceDescriptor { DeviceHandle = "Keyboard_Audit", DeviceInstance = 0 }
        };
        var node = new DeviceReportNode { Title = "Keys" };
        var keys = new[] { "F", "K", "U", "J", "Shift", "A", "B", "C", "D", "E", "G", "H", "I", "L", "M", "N", "O", "P", "Q", "R", "S", "T", "V", "W", "X", "Y", "Z", "F1", "F2", "F10", "Left", "Enter" };
        for (var i = 0; i < keys.Length; i++)
            node.Bindings.Add(new BindingReport {
                Title = keys[i], Category = BindingCategory.Momentary, Blockable = true,
                BindingDescriptor = new BindingDescriptor { Type = BindingType.Button, Index = i }
            });
        device.Nodes.Add(node);
        return device;
    }
    public ProviderReport GetInputList()
    {
        var report = new ProviderReport {
            Title = ProviderName, API = "Audit",
            ProviderDescriptor = new ProviderDescriptor { ProviderName = ProviderName }
        };
        report.Devices.Add(GetInputDeviceReport(default(DeviceDescriptor)));
        return report;
    }
}
'@ | Set-Content -LiteralPath $mockSource -Encoding UTF8
$csc = Join-Path $env:WINDIR 'Microsoft.NET\Framework64\v4.0.30319\csc.exe'
$dto = (Resolve-Path '.\release\lib\IOWrapper.DTOs.dll').Path
$provider = (Resolve-Path '.\release\lib\IOWrapper.IProvider.dll').Path
& $csc /nologo /target:library /r:System.ComponentModel.Composition.dll "/r:$dto" "/r:$provider" "/out:$mockPath\UcrAuditOutput.dll" $mockSource
if ($LASTEXITCODE -ne 0) { throw 'Could not compile the Windows audit output fixture.' }


$dataRoot = Join-Path ([Environment]::GetFolderPath('MyDocuments')) 'UCR'
$profileFolder = Join-Path $dataRoot 'Profiles'
New-Item -ItemType Directory -Path $profileFolder -Force | Out-Null
$primary = [guid]::NewGuid().ToString()
$controller = [guid]::NewGuid().ToString()
$keyboard = [guid]::NewGuid().ToString()
$vjoy = [guid]::NewGuid().ToString()
$xbox = [guid]::NewGuid().ToString()
$sony = [guid]::NewGuid().ToString()
$profileIds = @()
foreach ($case in @('Blank axis output', 'Blank button output', 'Explicit button-only output', 'Individual vJoy output', 'Custom signed axis output', 'Custom release axis output', 'Binding controls', 'Xbox stick directions', 'PlayStation stick directions', 'Reported four-way layout')) {
    $id = [guid]::NewGuid().ToString()
    $profileIds += $id
    $axis = $case -notin @('Blank button output', 'Individual vJoy output', 'Binding controls')
    $mapping = @{
        title = 'Output selection check'; inputRepresentation = 3; directionalCapacity = 1
        outputRepresentation = $(if ($axis) { 2 } else { 3 }); useInputExpression = $true
        deviceBindings = @(@{ guid = [guid]::NewGuid().ToString(); isBound = $false
            deviceConfigurationGuid = $keyboard; inputExpressionKindConfigured = $true })
        plugins = @(@{
            pluginType = $(if ($axis) { 'HidWizards.UCR.Plugins.Remapper.ButtonToAxis' } else { 'HidWizards.UCR.Plugins.Remapper.ButtonToButton' })
            data = @{ filters = @(); outputs = @(@{
                guid = [guid]::NewGuid().ToString(); isBound = $false
                deviceConfigurationGuid = $(if ($case -eq 'Explicit button-only output') { $primary } elseif ($case -eq 'Individual vJoy output') { $vjoy } else { [guid]::Empty.ToString() })
            }) }
        })
    }
    if ($case -like 'Custom *') {
        $data = $mapping.plugins[0].data
        $data.rangePressed = $(if ($case -eq 'Custom signed axis output') { -45.0 } else { -100.0 })
        $data.range = $(if ($case -eq 'Custom release axis output') { 20.0 } else { 0.0 })
        $data.outputs[0].isBound = $true
        $data.outputs[0].deviceConfigurationGuid = $controller
        $data.outputs[0].keyType = 0
        $data.outputs[0].keyValue = 1
        $data.outputs[0].assignedControlName = 'LY'
        $data.outputs[0].outputAxisDirection = -1
    }
    $profile = @{
        guid = $id; title = $case; childProfiles = @(); mappings = @($mapping); mappingGroups = @()
        autoActivateApplications = @()
        inputDeviceConfigurations = @(@{
            guid = $keyboard; shadowDevices = @()
            device = @{ title = 'K: Audit keyboard'; providerName = 'Core_Interception'; deviceHandle = 'Keyboard_Audit'; deviceNumber = 0 }
        })
        primaryInputDeviceConfigurationGuid = $keyboard
        outputDeviceConfigurations = @(
            @{ guid = $primary; shadowDevices = @()
               device = @{ title = 'Audit button-only output'; providerName = 'UcrAuditOutput'; deviceHandle = 'audit-buttons'; deviceNumber = 0 } }
            @{ guid = $controller; shadowDevices = @()
               device = @{ title = 'Audit virtual controller'; providerName = 'UcrAuditOutput'; deviceHandle = 'audit'; deviceNumber = 0 } }
            @{ guid = $vjoy; shadowDevices = @()
               device = @{ title = 'Audit secondary controller'; providerName = 'Core_vJoyInterfaceWrap'; deviceHandle = 'audit-secondary'; deviceNumber = 0 } }
        )
        primaryOutputDeviceConfigurationGuid = $primary
    }
    if ($case -in @('Xbox stick directions','PlayStation stick directions')) {
        $isXbox = $case -eq 'Xbox stick directions'
        $destination = $(if ($isXbox) { $xbox } else { $sony })
        $profile.outputDeviceConfigurations = @(@{ guid = $destination; shadowDevices = @()
            device = @{ title = $(if ($isXbox) { 'Audit Xbox 360 output' } else { 'Audit PlayStation output' })
                providerName = 'Core_ViGEm'; deviceHandle = $(if ($isXbox) { 'xb360' } else { 'ds4' }); deviceNumber = 0 } })
        $profile.primaryOutputDeviceConfigurationGuid = $destination
        $mapping.plugins[0].data.outputs[0].deviceConfigurationGuid = $destination
    }
    if ($case -eq 'Reported four-way layout') {
        $profile.outputDeviceConfigurations = @(
            @{ guid = $xbox; shadowDevices = @(); device = @{ title = 'Audit Xbox 360 output'; providerName = 'Core_ViGEm'; deviceHandle = 'xb360'; deviceNumber = 0 } },
            @{ guid = $keyboard; shadowDevices = @(); device = @{ title = 'K: Audit keyboard'; providerName = 'Core_Interception'; deviceHandle = 'Keyboard_Audit'; deviceNumber = 0 } })
        $profile.primaryOutputDeviceConfigurationGuid = $xbox
        $profile.compoundBindingPresets = @(1..20 | ForEach-Object {
            @{ name = ('Precision movement preset with a long readable name {0:00}' -f $_); capacity = 4; keys = @('A','D','W','S') }
        })
        $mapping.title = 'Reported 4-Way controls'
        $mapping.inputRepresentation = 1
        $mapping.outputRepresentation = 3
        $mapping.directionalCapacity = 4
        $mapping.compoundDigitalInput = $true
        $mapping.deviceBindings = @()
        $keyCodes = @(5,8,23,20)
        $keyNames = @('A','D','W','S')
        for ($i=0; $i -lt 4; $i++) {
            $mapping.deviceBindings += @{ guid = [guid]::NewGuid().ToString(); isBound = $true
                deviceConfigurationGuid = $keyboard; keyType = 1; keyValue = $keyCodes[$i]
                assignedControlName = $keyNames[$i]; inputExpressionInputKind = 0
                inputExpressionKindConfigured = $true; inputDirectionSlot = $i+1
                compoundPresetName = 'Precision movement preset with a long readable name 01' }
        }
        $mapping.deviceBindings += @{ guid = [guid]::NewGuid().ToString(); isBound = $true
            deviceConfigurationGuid = $keyboard; keyType = 1; keyValue = 4; assignedControlName = 'Shift'
            isDirectionalAndCondition = $true; inputExpressionKindConfigured = $true }
        $mapping.plugins = @()
        $pov = @(3,1,0,2)
        for ($i=0; $i -lt 4; $i++) {
            $mapping.plugins += @{ pluginType = 'HidWizards.UCR.Plugins.Remapper.ButtonToButton'
                data = @{ filters = @(); outputs = @(@{ guid = [guid]::NewGuid().ToString(); isBound = $true
                    deviceConfigurationGuid = $xbox; keyType = 2; keyValue = $pov[$i]
                    compoundPresetName = 'D-pad' }) } }
        }
    }
    if ($case -eq 'Binding controls') {
        $profile.outputDeviceConfigurations = @(@{ guid = $keyboard; shadowDevices = @()
            device = @{ title = 'K: Audit keyboard'; providerName = 'Core_Interception'; deviceHandle = 'Keyboard_Audit'; deviceNumber = 0 } })
        $profile.primaryOutputDeviceConfigurationGuid = $keyboard
        $mapping.plugins[0].data.outputs[0].deviceConfigurationGuid = $keyboard
        $mapping.plugins[0].data.outputs[0].isBound = $true
        $mapping.plugins[0].data.outputs[0].keyValue = 4
        $mapping.plugins[0].data.outputs[0].assignedControlName = 'Shift'
        $mapping.deviceBindings[0].isBound = $true
        $mapping.deviceBindings[0].assignedControlName = 'F'
        $mapping.deviceBindings += @(@{ guid = [guid]::NewGuid().ToString(); isBound = $false; isDirectionalAndCondition = $true
            deviceConfigurationGuid = [guid]::Empty.ToString(); inputExpressionKindConfigured = $true },
            @{ guid = [guid]::NewGuid().ToString(); isBound = $false; isDirectionalAndCondition = $true
            deviceConfigurationGuid = [guid]::Empty.ToString(); inputExpressionKindConfigured = $true },
            @{ guid = [guid]::NewGuid().ToString(); isBound = $false; inputExpressionGroup = 1
            deviceConfigurationGuid = [guid]::Empty.ToString(); inputExpressionKindConfigured = $true })
    }
    @{ schemaVersion = 1; profile = $profile } | ConvertTo-Json -Depth 20 |
        Set-Content -LiteralPath (Join-Path $profileFolder ($id + '.json')) -Encoding UTF8
}
@{ schemaVersion = 1; profileOrder = @($profileIds) } | ConvertTo-Json -Depth 10 |
    Set-Content -LiteralPath (Join-Path $dataRoot 'state.json') -Encoding UTF8
@{ schemaVersion = 1; deviceAliases = @() } | ConvertTo-Json |
    Set-Content -LiteralPath (Join-Path $dataRoot 'devices.json') -Encoding UTF8

# Capture the real compiled WPF window, not a generated mockup
# or a screenshot from the user's computer.
Add-Type -ReferencedAssemblies @('System.Drawing','System.Windows.Forms') -TypeDefinition @'
using System;
using System.Collections.Generic;
using System.Drawing;
using System.Drawing.Imaging;
using System.Runtime.InteropServices;
public static class UcrWindowCapture {
    [StructLayout(LayoutKind.Sequential)]
    public struct Rect { public int Left, Top, Right, Bottom; }
    [DllImport("user32.dll")]
    private static extern bool GetWindowRect(IntPtr hwnd, out Rect rectangle);
    [DllImport("user32.dll")]
    private static extern bool PrintWindow(IntPtr hwnd, IntPtr dc, uint flags);
    [DllImport("user32.dll")]
    public static extern bool MoveWindow(IntPtr hwnd, int x, int y, int width, int height, bool repaint);
    [DllImport("user32.dll")]
    private static extern bool SetCursorPos(int x, int y);
    [DllImport("user32.dll")]
    private static extern void mouse_event(uint flags, uint x, uint y, uint data, UIntPtr extra);

    [StructLayout(LayoutKind.Sequential, CharSet = CharSet.Unicode)]
    private struct DisplayMode {
        [MarshalAs(UnmanagedType.ByValTStr, SizeConst = 32)] public string DeviceName;
        public ushort SpecVersion, DriverVersion, Size, DriverExtra;
        public uint Fields;
        public int PositionX, PositionY;
        public uint Orientation, FixedOutput;
        public short Color, Duplex, YResolution, TTOption, Collate;
        [MarshalAs(UnmanagedType.ByValTStr, SizeConst = 32)] public string FormName;
        public ushort LogPixels;
        public uint BitsPerPel, Width, Height, Flags, Frequency;
        public uint IcmMethod, IcmIntent, MediaType, DitherType, Reserved1, Reserved2, PanningWidth, PanningHeight;
    }
    [DllImport("user32.dll", CharSet = CharSet.Unicode)]
    private static extern bool EnumDisplaySettings(string deviceName, int mode, ref DisplayMode display);
    [DllImport("user32.dll", CharSet = CharSet.Unicode)]
    private static extern int ChangeDisplaySettings(ref DisplayMode display, uint flags);
    [DllImport("dwmapi.dll")]
    private static extern int DwmGetWindowAttribute(IntPtr hwnd, int attribute, out Rect bounds, int size);
    public static Rectangle VisibleWindowBounds(IntPtr hwnd) {
        Rect bounds;
        if (DwmGetWindowAttribute(hwnd,9,out bounds,Marshal.SizeOf(typeof(Rect))) != 0)
            GetWindowRect(hwnd,out bounds);
        return Rectangle.FromLTRB(bounds.Left,bounds.Top,bounds.Right,bounds.Bottom);
    }
    [StructLayout(LayoutKind.Sequential)]
    private struct Source { public uint AdapterLow; public int AdapterHigh; public uint Id; }
    [StructLayout(LayoutKind.Sequential)]
    private struct DisplayRequest { public int Type; public uint Size; public Source Source; }
    [StructLayout(LayoutKind.Sequential)]
    private struct ScaleRange { public DisplayRequest Header; public int Minimum, Current, Maximum; }
    [StructLayout(LayoutKind.Sequential)]
    private struct ScaleChange { public DisplayRequest Header; public int Position; }
    [DllImport("user32.dll")]
    private static extern int GetDisplayConfigBufferSizes(uint flags, out uint paths, out uint modes);
    [DllImport("user32.dll")]
    private static extern int QueryDisplayConfig(uint flags, ref uint count, IntPtr paths, ref uint modeCount, IntPtr modes, IntPtr topology);
    [DllImport("user32.dll")]
    private static extern int DisplayConfigGetDeviceInfo(ref ScaleRange range);
    [DllImport("user32.dll")]
    private static extern int DisplayConfigSetDeviceInfo(ref ScaleChange change);
    [DllImport("user32.dll")]
    public static extern uint GetDpiForWindow(IntPtr hwnd);

    private static void CheckDisplayResult(string action, int result) {
        if (result != 0) throw new Exception(action + " returned Win32 error " + result);
    }
    [DllImport("user32.dll")]
    private static extern IntPtr SetThreadDpiAwarenessContext(IntPtr context);
    public static void CapturePhysicalWindow(IntPtr hwnd, string filename) {
        var previous = SetThreadDpiAwarenessContext(new IntPtr(-4));
        if (previous == IntPtr.Zero) throw new Exception("Cannot request screen coordinates in physical pixels");
        try {
            var bounds = VisibleWindowBounds(hwnd);
            using (var bitmap = new Bitmap(bounds.Width, bounds.Height))
            {
                using (var graphics = Graphics.FromImage(bitmap))
                    graphics.CopyFromScreen(bounds.Left, bounds.Top, 0, 0, bounds.Size);
                bitmap.Save(filename, ImageFormat.Png);
            }
        } finally {
            SetThreadDpiAwarenessContext(previous);
        }
    }
    public static uint CurrentDesktopHeight() {
        var mode = new DisplayMode();
        mode.Size = (ushort)Marshal.SizeOf(typeof(DisplayMode));
        if (!EnumDisplaySettings(null, -1, ref mode)) throw new Exception("Cannot read desktop resolution");
        return mode.Height;
    }
    public static int SetDesktopScale(int percent) {
        const uint activePaths = 2;
        uint count, modeCount;
        CheckDisplayResult("Enumerate active display paths", GetDisplayConfigBufferSizes(activePaths, out count, out modeCount));
        if (count != 1) throw new Exception("Expected a single active display path, got " + count);
        // DISPLAYCONFIG_PATH_INFO begins with the source LUID and ID.
        var paths = Marshal.AllocHGlobal(checked((int)count * 72));
        var modes = Marshal.AllocHGlobal(checked((int)modeCount * 64));
        try {
            CheckDisplayResult("Read active display paths", QueryDisplayConfig(activePaths, ref count, paths, ref modeCount, modes, IntPtr.Zero));
            var source = (Source)Marshal.PtrToStructure(paths, typeof(Source));
            var range = new ScaleRange { Header = new DisplayRequest { Type = -3, Size = 32, Source = source } };
            CheckDisplayResult("Read display scaling range", DisplayConfigGetDeviceInfo(ref range));
            var values = new[] { 100, 125, 150, 175, 200, 225, 250, 300, 350, 400, 450, 500 };
            var prior = values[range.Current - range.Minimum];
            var position = Array.IndexOf(values, percent) + range.Minimum;
            if (position < range.Minimum || position > range.Maximum)
                throw new Exception("The active display does not support scale " + percent);
            if (position != range.Current) {
                var change = new ScaleChange {
                    Header = new DisplayRequest { Type = -4, Size = 24, Source = source }, Position = position
                };
                CheckDisplayResult("Set display scaling", DisplayConfigSetDeviceInfo(ref change));
                CheckDisplayResult("Read back display scaling", DisplayConfigGetDeviceInfo(ref range));
                if (range.Current != position) throw new Exception("Windows did not apply scale " + percent);
            }
            return prior;
        } finally {
            Marshal.FreeHGlobal(modes);
            Marshal.FreeHGlobal(paths);
        }
    }
    public static void PrepareDesktop() { SetDesktop(1920,1080); }
    public static void SetDesktop(uint width, uint height) {
        var mode = new DisplayMode();
        mode.Size = (ushort)Marshal.SizeOf(typeof(DisplayMode));
        if (!EnumDisplaySettings(null, -1, ref mode)) throw new Exception("Cannot inspect runner display");
        mode.Width = width; mode.Height = height; mode.Fields = 0x180000;
        int result = ChangeDisplaySettings(ref mode, 0);
        if (result != 0) throw new Exception("Cannot resize audit desktop: " + result);
    }
    public static void CaptureDesktop(string filename) {
        var bounds = System.Windows.Forms.Screen.PrimaryScreen.Bounds;
        using (var bitmap = new Bitmap(bounds.Width, bounds.Height)) {
            using (var graphics = Graphics.FromImage(bitmap))
                graphics.CopyFromScreen(bounds.Left, bounds.Top, 0, 0, bounds.Size);
            bitmap.Save(filename, ImageFormat.Png);
        }
    }
    public static void MovePointerAway() { SetCursorPos(5, 5); }
    public static void RightClick(int x, int y) {
        if (!SetCursorPos(x, y)) throw new Exception("Could not move to the profile row");
        mouse_event(8, 0, 0, 0, UIntPtr.Zero);
        mouse_event(16, 0, 0, 0, UIntPtr.Zero);
    }
    public static int Capture(IntPtr hwnd, string filename) {
        Rect r;
        if (!GetWindowRect(hwnd, out r)) throw new Exception("GetWindowRect failed");
        bool sidebar = filename.IndexOf("-sidebar", StringComparison.OrdinalIgnoreCase) >= 0;
        int captureLeft = sidebar ? Math.Max(0, r.Left) : r.Left;
        int w = r.Right - captureLeft, h = r.Bottom - r.Top;
        if (w < 300 || h < 250 || w > 6000 || h > 4000)
            throw new Exception("Implausible application window dimensions: " + w + "x" + h);
        using (var bitmap = new Bitmap(w, h, PixelFormat.Format32bppArgb)) {
            using (var g = Graphics.FromImage(bitmap)) {
                g.Clear(Color.Black);
                bool popup = filename.IndexOf("visual-", StringComparison.OrdinalIgnoreCase) >= 0 ||
                    filename.IndexOf("picker", StringComparison.OrdinalIgnoreCase) >= 0 ||
                    filename.IndexOf("add-device", StringComparison.OrdinalIgnoreCase) >= 0 ||
                    filename.IndexOf("about-dialog", StringComparison.OrdinalIgnoreCase) >= 0 ||
                    filename.IndexOf("profile-rename", StringComparison.OrdinalIgnoreCase) >= 0 ||
                    filename.IndexOf("-menu", StringComparison.OrdinalIgnoreCase) >= 0;
                if (popup || sidebar) {
                    g.CopyFromScreen(captureLeft, r.Top, 0, 0, new Size(w, h));
                } else {
                    IntPtr dc = g.GetHdc();
                    try {
                        if (!PrintWindow(hwnd, dc, 2) && !PrintWindow(hwnd, dc, 0))
                            throw new Exception("PrintWindow could not render UCR");
                    } finally { g.ReleaseHdc(dc); }
                }
            }
            var colors = new HashSet<int>();
            for (int y = 8; y < h - 8; y += Math.Max(1, h / 35))
                for (int x = 8; x < w - 8; x += Math.Max(1, w / 35))
                    colors.Add(bitmap.GetPixel(x,y).ToArgb());
            if (colors.Count < 12)
                throw new Exception("Screenshot blank or unrendered (" + colors.Count + " sampled colors)");
            bitmap.Save(filename, ImageFormat.Png);
            return colors.Count;
        }
    }
}
'@

[UcrWindowCapture]::PrepareDesktop()
$process = $null
try {
    $process = Start-Process -FilePath $exe -WorkingDirectory (Split-Path $exe) -PassThru
    $handle = [IntPtr]::Zero
    $title = ''
    $deadline = (Get-Date).AddSeconds(65)
    do {
        Start-Sleep -Milliseconds 900
        $process.Refresh()
        if ($process.HasExited) {
            Get-WinEvent -FilterHashtable @{ LogName = 'Application'; StartTime = (Get-Date).AddMinutes(-3) } -ErrorAction SilentlyContinue |
                Where-Object { $_.ProviderName -eq '.NET Runtime' -and $_.Message -match 'UCR.exe' } |
                Select-Object -First 2 -ExpandProperty Message | Write-Host
            throw "UCR exited during visual audit with code $($process.ExitCode)"
        }
        $title = $process.MainWindowTitle
        if ($process.MainWindowHandle -ne [IntPtr]::Zero -and
            $title -match '(Universal Control Remapper|UCR)' -and
            $title -notmatch '(Splash|Starting)') {
            $handle = $process.MainWindowHandle
            break
        }
    } while ((Get-Date) -lt $deadline)
    if ($handle -eq [IntPtr]::Zero) {
        Get-ChildItem -LiteralPath (Join-Path (Split-Path $exe) 'logs') -Filter '*.log' -ErrorAction SilentlyContinue |
            ForEach-Object { Get-Content -LiteralPath $_.FullName -Tail 25 | Write-Host }
        throw "UCR did not expose its main window within 65 seconds (last title: '$title')."
    }
    Start-Sleep -Seconds 3
    Add-Type -AssemblyName UIAutomationClient
    Add-Type -AssemblyName System.Windows.Forms
    $root = [System.Windows.Automation.AutomationElement]::FromHandle($handle)
    $processCondition = [System.Windows.Automation.PropertyCondition]::new(
        [System.Windows.Automation.AutomationElement]::ProcessIdProperty, $process.Id)
    function Find-UcrElement($property, [string]$value) {
        $condition = [System.Windows.Automation.PropertyCondition]::new($property, $value)
        for ($attempt = 0; $attempt -lt 20; $attempt++) {
            $windows = [System.Windows.Automation.AutomationElement]::RootElement.FindAll(
                [System.Windows.Automation.TreeScope]::Children, $processCondition)
            foreach ($window in $windows) {
                $matches = $window.FindAll([System.Windows.Automation.TreeScope]::Descendants, $condition)
                foreach ($element in $matches) {
                    if (-not $element.Current.IsOffscreen -and $element.Current.ControlType -ne
                        [System.Windows.Automation.ControlType]::ToolTip -and
                        ($value -notin @('Left trigger','Right trigger') -or
                         $element.Current.ControlType -eq [System.Windows.Automation.ControlType]::Button)) {
                        return $element
                    }
                }
            }
            Start-Sleep -Milliseconds 150
        }
        throw "Visible UI element missing: $value"
    }
    function Find-UcrControl([string]$id) {
        Find-UcrElement ([System.Windows.Automation.AutomationElement]::AutomationIdProperty) $id
    }
    function Invoke-UcrControl([string]$id) {
        $element = Find-UcrControl $id
        $element.GetCurrentPattern([System.Windows.Automation.InvokePattern]::Pattern).Invoke()
    }
    function Set-UcrText([string]$id, [string]$text) {
        $element = Find-UcrControl $id
        $element.GetCurrentPattern([System.Windows.Automation.ValuePattern]::Pattern).SetValue($text)
    }
    function Get-UcrControls([string]$id) {
        $condition = [System.Windows.Automation.PropertyCondition]::new(
            [System.Windows.Automation.AutomationElement]::AutomationIdProperty, $id)
        return $root.FindAll([System.Windows.Automation.TreeScope]::Descendants, $condition)
    }
    function Assert-UcrDirectionCross([string]$id) {
        $bounds = @(Get-UcrControls $id | Where-Object { -not $_.Current.IsOffscreen } |
            ForEach-Object { $_.Current.BoundingRectangle } |
            Sort-Object Y, X)
        if ($bounds.Count -ne 4 -or
            $bounds[0].Y -ge $bounds[1].Y -or $bounds[2].Y -ge $bounds[3].Y -or
            [Math]::Abs($bounds[1].Y - $bounds[2].Y) -gt 2 -or
            [Math]::Abs($bounds[0].X - $bounds[3].X) -gt 2 -or
            $bounds[1].X -ge $bounds[0].X -or $bounds[2].X -le $bounds[0].X) {
            throw "Expected four direction buttons arranged in a cross ($id)."
        }
    }
    function Find-UcrProfileRow([string]$name) {
        $condition = [System.Windows.Automation.AndCondition]::new(
            [System.Windows.Automation.PropertyCondition]::new(
                [System.Windows.Automation.AutomationElement]::NameProperty, $name),
            [System.Windows.Automation.PropertyCondition]::new(
                [System.Windows.Automation.AutomationElement]::ControlTypeProperty,
                [System.Windows.Automation.ControlType]::TreeItem))
        return $root.FindFirst([System.Windows.Automation.TreeScope]::Descendants, $condition)
    }
    function Assert-UcrSelectedProfile([string]$name) {
        $item = Find-UcrProfileRow $name
        if ($null -eq $item -or -not $item.GetCurrentPattern(
            [System.Windows.Automation.SelectionItemPattern]::Pattern).Current.IsSelected) {
            throw "Profile tree did not select '$name'."
        }
    }
    $nameProperty = [System.Windows.Automation.AutomationElement]::NameProperty
    function Read-UcrState {
        $lastError = $null
        for ($attempt = 0; $attempt -lt 60; $attempt++) {
            try {
                return (Get-Content -LiteralPath (Join-Path $dataRoot 'state.json') -Raw -Encoding UTF8 | ConvertFrom-Json)
            } catch { $lastError = $_; Start-Sleep -Milliseconds 80 }
        }
        throw $lastError
    }
    function Save-UcrIfNeeded {
        if ((Find-UcrControl 'UiToolbarSave').Current.IsEnabled) {
            Invoke-UcrControl 'UiToolbarSave'
            Start-Sleep -Milliseconds 400
        }
    }
    function Open-OutputPicker([string]$profileName) {
        $row = Find-UcrProfileRow $profileName
        if ($null -eq $row) { throw "Missing fixture profile: $profileName" }
        $row.GetCurrentPattern([System.Windows.Automation.SelectionItemPattern]::Pattern).Select()
        Start-Sleep -Milliseconds 400
        if (@(Get-UcrControls 'UiMappingOutputHeading' | Where-Object { -not $_.Current.IsOffscreen }).Count -eq 0) {
            Invoke-UcrControl 'UiExpandMapping'
        }
        Find-UcrControl 'UiMappingOutputHeading' | Out-Null
        $buttons = @(Get-UcrControls 'BindButton' | Where-Object { -not $_.Current.IsOffscreen } |
            Sort-Object -Property { $_.Current.BoundingRectangle.X })
        if ($buttons.Count -lt 2) { throw "Missing binding row in $profileName" }
        $buttons[-1].SetFocus()
        [System.Windows.Forms.SendKeys]::SendWait(' ')
    }

    [UcrWindowCapture]::MoveWindow($handle, 30, 30, 1600, 980, $true) | Out-Null
    function Select-Representation([string]$name) {
        $choice = Find-UcrElement $nameProperty $name
        $choice.SetFocus()
        [System.Windows.Forms.SendKeys]::SendWait(' ')
        Start-Sleep -Milliseconds 300
        $selected = Find-UcrElement $nameProperty $name
        if (-not $selected.GetCurrentPattern([System.Windows.Automation.SelectionItemPattern]::Pattern).Current.IsSelected) {
            throw "Representation did not switch back to $name."
        }
    }
    function Assert-AxisGlyph([string]$name,[string]$glyph) {
        $choice = Find-UcrElement $nameProperty $name
        if ($choice.Current.ItemStatus -ne $glyph) { throw "$name retained the wrong axis glyph: $($choice.Current.ItemStatus)" }
    }
    function Assert-ReportedNotCount([int]$expected) {
        $buttons = @($root.FindAll([System.Windows.Automation.TreeScope]::Descendants,
            [System.Windows.Automation.PropertyCondition]::new($nameProperty,'NOT')) |
            Where-Object { -not $_.Current.IsOffscreen -and $_.Current.ControlType -eq [System.Windows.Automation.ControlType]::Button })
        if ($buttons.Count -ne $expected) { throw "Expected $expected independent NOT guard(s), got $($buttons.Count)." }
    }
    function Find-MenuPrefix([string]$prefix) {
        for ($attempt=0; $attempt -lt 20; $attempt++) {
            $windows = [System.Windows.Automation.AutomationElement]::RootElement.FindAll(
                [System.Windows.Automation.TreeScope]::Children,$processCondition)
            foreach($window in $windows) {
                foreach($item in $window.FindAll([System.Windows.Automation.TreeScope]::Descendants,
                    [System.Windows.Automation.PropertyCondition]::new(
                        [System.Windows.Automation.AutomationElement]::ControlTypeProperty,
                        [System.Windows.Automation.ControlType]::MenuItem))) {
                    if (-not $item.Current.IsOffscreen -and $item.Current.Name.StartsWith($prefix)) { return $item }
                }
            }
            Start-Sleep -Milliseconds 100
        }
        throw "Missing output preset menu item $prefix"
    }
    (Find-UcrProfileRow 'Reported four-way layout').GetCurrentPattern(
        [System.Windows.Automation.SelectionItemPattern]::Pattern).Select()
    Start-Sleep -Milliseconds 400
    if (@(Get-UcrControls 'UiMappingOutputHeading' | Where-Object { -not $_.Current.IsOffscreen }).Count -eq 0) { Invoke-UcrControl 'UiExpandMapping' }
    Assert-ReportedNotCount 1
    $addInput = Find-UcrControl 'UiMappingAddInput'
    $addOr = Find-UcrControl 'UiMappingAddOrCondition'
    if ($addInput.Current.BoundingRectangle.Bottom -ge $addOr.Current.BoundingRectangle.Top) {
        throw '+Input is still beside +OR instead of inside its input panel.'
    }
    [xml]$card = Get-Content '.\UCR\Views\Controls\MappingCardControl.xaml' -Raw
    foreach($pair in @(@('UiMappingAddInput','InputBodySurface'),@('UiMappingAddOutput','OutputBodySurface'))) {
        $node = $card.SelectSingleNode("//*[@*[local-name()='Name' and .='$($pair[0])']]")
        $found = $false
        for($parent=$node.ParentNode; $null -ne $parent; $parent=$parent.ParentNode) {
            if ($parent.Attributes | Where-Object { $_.LocalName -eq 'Name' -and $_.Value -eq $pair[1] }) { $found=$true;break }
        }
        if (-not $found) { throw "$($pair[0]) is not inside $($pair[1])." }
    }
    Find-UcrControl 'UiMappingCompassOutputPreset' | Out-Null
    [UcrWindowCapture]::MovePointerAway()
    [UcrWindowCapture]::Capture($handle,(Join-Path $directory 'UCR-reported-four-way-layout.png')) | Out-Null
    Write-Host 'PASS Four-way directions have no NOT controls; AND guard keeps NOT; input/output additions are inside their panels; output preset is visible'

    Assert-AxisGlyph 'Axis output' '↔↔'
    Select-Representation 'Axis input'
    Assert-AxisGlyph 'Axis output' '↔'
    Select-Representation 'Button input'
    Assert-AxisGlyph 'Axis output' '↔'
    Select-Representation '4-Way input'
    Assert-AxisGlyph 'Axis output' '↔↔'
    Select-Representation 'Axis output'
    Select-Representation '4-Way output'
    Assert-AxisGlyph 'Axis input' '↔↔'
    Select-Representation 'Button output'
    Assert-AxisGlyph 'Axis input' '↔'
    Select-Representation 'Axis input'
    Assert-AxisGlyph 'Axis output' '↔'
    [UcrWindowCapture]::Capture($handle,(Join-Path $directory 'UCR-axis-selector-single-axis.png')) | Out-Null
    Select-Representation 'Button input'
    Select-Representation '4-Way input'
    Assert-ReportedNotCount 1
    Write-Host 'PASS Real clicks switch 4-Way, Axis and Button in both directions; axis glyph returns to a single axis'

    Invoke-UcrControl 'UiMappingCompassOutputPreset'
    $wasd = Find-MenuPrefix 'WASD'
    [UcrWindowCapture]::CaptureDesktop((Join-Path $directory 'UCR-output-four-way-preset-menu.png'))
    $wasd.GetCurrentPattern([System.Windows.Automation.InvokePattern]::Pattern).Invoke()
    Start-Sleep -Milliseconds 300
    Save-UcrIfNeeded
    $state = Read-UcrState
    $reported = @($state.profiles | Where-Object title -eq 'Reported four-way layout')[0]
    $route = $reported.mappings[0]
    if ($route.outputRepresentation -ne 1 -or $route.plugins.Count -ne 4 -or
        @($route.plugins | Where-Object { $_.data.outputs[0].compoundPresetName -ne 'WASD' -or
            $_.data.outputs[0].deviceConfigurationGuid -ne $keyboard -or -not $_.data.outputs[0].isBound }).Count -gt 0) {
        throw 'Output 4-Way preset did not assign the complete keyboard bank.'
    }
    $core = @($route.deviceBindings | Where-Object { -not $_.isDirectionalAndCondition })
    if ($core.Count -ne 4 -or @($core | Where-Object { -not $_.isBound }).Count -ne 0) { throw 'Type switching lost the saved four-way input bank.' }
    [UcrWindowCapture]::Capture($handle,(Join-Path $directory 'UCR-output-four-way-preset-applied.png')) | Out-Null
    Write-Host 'PASS Output preset chooses and saves the complete WASD destination while type switching restores the bound input bank'
    Invoke-UcrControl 'UiMappingAddOrCondition'
    Start-Sleep -Milliseconds 300
    Save-UcrIfNeeded
    $state=Read-UcrState
    $reported=@($state.profiles | Where-Object title -eq 'Reported four-way layout')[0]
    $groups=@($reported.mappings[0].deviceBindings | Group-Object { [int]$_.inputExpressionGroup })
    if ($groups.Count -ne 2) { throw '+OR did not create a separate alternative input group.' }
    $localAdd=@($root.FindAll([System.Windows.Automation.TreeScope]::Descendants,
        [System.Windows.Automation.PropertyCondition]::new($nameProperty,'+ Input')) |
        Where-Object { -not $_.Current.IsOffscreen -and $_.Current.ControlType -eq [System.Windows.Automation.ControlType]::Button } |
        Sort-Object { $_.Current.BoundingRectangle.Top })
    if ($localAdd.Count -ne 2) { throw 'Each OR group must contain its own +Input action.' }
    $localAdd[-1].GetCurrentPattern([System.Windows.Automation.InvokePattern]::Pattern).Invoke()
    Start-Sleep -Milliseconds 300
    Save-UcrIfNeeded
    $state=Read-UcrState
    $reported=@($state.profiles | Where-Object title -eq 'Reported four-way layout')[0]
    $guards=@($reported.mappings[0].deviceBindings | Where-Object isDirectionalAndCondition)
    if ($guards.Count -ne 2 -or @($guards | Where-Object { [int]$_.inputExpressionGroup -eq 1 }).Count -ne 1) {
        throw 'The second group Add Input did not add a guard to that group only.'
    }
    Assert-ReportedNotCount 2
    [UcrWindowCapture]::Capture($handle,(Join-Path $directory 'UCR-or-groups-contained-add-actions.png')) | Out-Null
    Write-Host 'PASS +OR creates a separate group; each +Input adds only to its own panel and preserves independent guard NOT'

    $filters = Find-UcrElement $nameProperty 'Filters'
    $presets = Find-UcrControl 'UiCompoundPresetSection'
    $devices = Find-UcrControl 'ProfileDevicesExpander'
    if ($filters.Current.BoundingRectangle.Top -ge $presets.Current.BoundingRectangle.Top -or
        $presets.Current.BoundingRectangle.Top -ge $devices.Current.BoundingRectangle.Top) { throw 'Sidebar order is not Filters, 4-Way presets, Devices.' }
    $presets.GetCurrentPattern([System.Windows.Automation.ExpandCollapsePattern]::Pattern).Expand()
    Start-Sleep -Milliseconds 300
    $name = @(Get-UcrControls 'UiCompoundPresetName' | Where-Object { -not $_.Current.IsOffscreen -and $_.Current.Name -eq 'Precision movement preset with a long readable name 01' })[0]
    if ($null -eq $name) { throw 'Saved preset row is not visible in its sidebar.' }
    if ($name.Current.BoundingRectangle.Width -lt 230) { throw 'Preset title is still cramped by edit/remove actions.' }
    [UcrWindowCapture]::Capture($handle,(Join-Path $directory 'UCR-presets-sidebar-readable.png')) | Out-Null
    Write-Host 'PASS Sidebar order restored and long preset names use the full sidebar width'
    $sidebar = Find-UcrControl 'SidebarScrollViewer'
    $scroll = $sidebar.GetCurrentPattern([System.Windows.Automation.ScrollPattern]::Pattern)
    $scroll.SetScrollPercent(-1,100)
    Start-Sleep -Milliseconds 250
    if ((Find-UcrControl 'ProfileDevicesExpander').Current.IsOffscreen) { throw 'Devices cannot be reached after 20 preset rows.' }
    $scroll.SetScrollPercent(-1,0)
    Invoke-UcrControl 'UiInspectorAddPreset'
    $values = @('New movement preset with a long readable name','A','D','W','S')
    for($i=0;$i -lt 5;$i++) { (Find-UcrControl ('UiPresetField'+$i)).GetCurrentPattern(
        [System.Windows.Automation.ValuePattern]::Pattern).SetValue($values[$i]) }
    Start-Sleep -Milliseconds 250
    for($i=0; $i -lt 5; $i++) {
        $field=Find-UcrControl ('UiPresetField'+$i)
        $bounds=$field.Current.BoundingRectangle
        $textPattern=$field.GetCurrentPattern([System.Windows.Automation.TextPattern]::Pattern)
        $textBounds=$textPattern.DocumentRange.GetBoundingRectangles()
        if ($textBounds.Length -lt 4 -or $textBounds[3] -lt 12 -or
            $textBounds[1] -lt ($bounds.Top-1) -or ($textBounds[1]+$textBounds[3]) -gt ($bounds.Bottom+1)) {
            throw "Preset editor field $i clips its rendered text."
        }
    }
    [UcrWindowCapture]::CaptureDesktop((Join-Path $directory 'UCR-preset-editor-created.png'))
    (Find-UcrElement $nameProperty 'Save preset').GetCurrentPattern([System.Windows.Automation.InvokePattern]::Pattern).Invoke()
    Start-Sleep -Milliseconds 250
    Save-UcrIfNeeded
    $state=Read-UcrState
    $reported=@($state.profiles | Where-Object title -eq 'Reported four-way layout')[0]
    if (@($reported.compoundBindingPresets | Where-Object name -eq $values[0]).Count -ne 1) { throw 'Preset editor did not save the new preset.' }
    $edits=@(Get-UcrControls 'UiEditCompoundPreset' | Where-Object { -not $_.Current.IsOffscreen } | Sort-Object { $_.Current.BoundingRectangle.Top })
    $edits[0].GetCurrentPattern([System.Windows.Automation.InvokePattern]::Pattern).Invoke()
    (Find-UcrControl 'UiPresetField0').GetCurrentPattern([System.Windows.Automation.ValuePattern]::Pattern).SetValue('Edited movement preset with readable details')
    (Find-UcrElement $nameProperty 'Save preset').GetCurrentPattern([System.Windows.Automation.InvokePattern]::Pattern).Invoke()
    Start-Sleep -Milliseconds 250
    Save-UcrIfNeeded
    $state=Read-UcrState
    $reported=@($state.profiles | Where-Object title -eq 'Reported four-way layout')[0]
    if (@($reported.compoundBindingPresets | Where-Object name -eq 'Edited movement preset with readable details').Count -ne 1) { throw 'Preset editor did not persist the edited preset.' }
    Write-Host 'PASS Preset sidebar scrolls through 20 entries to Devices; create and edit actions save real presets'
    (Find-UcrControl 'UiCompoundPresetSection').GetCurrentPattern([System.Windows.Automation.ExpandCollapsePattern]::Pattern).Collapse()
    $scroll.SetScrollPercent(-1,0)
    (Find-UcrProfileRow 'Binding controls').GetCurrentPattern(
        [System.Windows.Automation.SelectionItemPattern]::Pattern).Select()
    Start-Sleep -Milliseconds 500
    if (@(Get-UcrControls 'UiMappingOutputHeading' | Where-Object { -not $_.Current.IsOffscreen }).Count -eq 0) {
        Invoke-UcrControl 'UiExpandMapping'
    }
    $options = @(Get-UcrControls 'UiBindingOptions' | Where-Object { -not $_.Current.IsOffscreen })
    if ($options.Count -ne 5) { throw "Expected four input menus and one output menu, got $($options.Count)." }
    $inputOptions = @($options | Where-Object { $_.Current.Name -eq 'Input binding options' } | Sort-Object { $_.Current.BoundingRectangle.Top })
    $outputOptions = @($options | Where-Object { $_.Current.Name -eq 'Output binding options' })[0]
    if ($inputOptions.Count -ne 4 -or $null -eq $outputOptions) { throw 'Input/output binding menus are missing.' }
    $inputOptions[0].GetCurrentPattern([System.Windows.Automation.InvokePattern]::Pattern).Invoke()
    Find-UcrElement $nameProperty 'Clear binding' | Out-Null
    [System.Windows.Forms.SendKeys]::SendWait('{ESC}')
    Write-Host 'PASS Every input and output row has its own working vertical ellipsis menu'
    foreach ($block in @(Get-UcrControls 'UiBindingBlockSwitch' | Where-Object { -not $_.Current.IsOffscreen })) {
        if (-not $block.Current.IsEnabled -or $block.Current.HelpText -like '*cannot*') {
            throw 'An available Block switch has an unavailable tooltip.'
        }
    }
    [UcrWindowCapture]::MovePointerAway()
    [UcrWindowCapture]::Capture($handle,(Join-Path $directory 'UCR-binding-controls-restored.png')) | Out-Null
    function Expand-KeyboardCategory([string]$category) {
        $group = Find-UcrElement $nameProperty $category
        if ($group.Current.ControlType -ne [System.Windows.Automation.ControlType]::MenuItem) {
            throw "Keyboard category is not a text submenu: $category"
        }
        $group.GetCurrentPattern([System.Windows.Automation.ExpandCollapsePattern]::Pattern).Expand()
        Start-Sleep -Milliseconds 200
    }
    function Select-KeyboardMenuKey([string]$key) {
        $item = Find-UcrElement $nameProperty $key
        if ($item.Current.ControlType -ne [System.Windows.Automation.ControlType]::MenuItem) {
            throw "Keyboard secondary menu created a graphical key control: $key"
        }
        $item.GetCurrentPattern([System.Windows.Automation.InvokePattern]::Pattern).Invoke()
    }
    function Assert-SavedKeyboardKey([string]$key, [int]$index) {
        Start-Sleep -Milliseconds 200
        Save-UcrIfNeeded
        $saved = Read-UcrState
        $profile = @($saved.profiles | Where-Object title -eq 'Binding controls')[0]
        $output = $profile.mappings[0].plugins[0].data.outputs[0]
        if (-not $output.isBound -or $output.keyValue -ne $index -or
            $output.assignedControlName -ne $key -or $output.deviceConfigurationGuid -ne $keyboard) {
            throw "Keyboard text menu failed to save $key on its assigned output device."
        }
    }
    $outputOptions.GetCurrentPattern([System.Windows.Automation.InvokePattern]::Pattern).Invoke()
    Expand-KeyboardCategory 'Letters'
    [UcrWindowCapture]::MovePointerAway()
    [UcrWindowCapture]::CaptureDesktop((Join-Path $directory 'UCR-keyboard-output-ellipsis-text-menu.png'))
    Select-KeyboardMenuKey 'J'
    Assert-SavedKeyboardKey 'J' 3
    Write-Host 'PASS Output ellipsis opens grouped text submenus and saves J on the original output device'

    $outputBind = @(Get-UcrControls 'BindButton' | Where-Object { -not $_.Current.IsOffscreen } |
        Sort-Object { $_.Current.BoundingRectangle.Left })[-1]
    $rect = $outputBind.Current.BoundingRectangle
    [UcrWindowCapture]::RightClick([int]($rect.Left + $rect.Width/2), [int]($rect.Top + $rect.Height/2))
    Expand-KeyboardCategory 'Letters'
    [UcrWindowCapture]::MovePointerAway()
    [UcrWindowCapture]::CaptureDesktop((Join-Path $directory 'UCR-keyboard-output-right-click-text-menu.png'))
    Select-KeyboardMenuKey 'K'
    Assert-SavedKeyboardKey 'K' 1
    Write-Host 'PASS Actual right-click opens the same grouped text menu and saves K'

    $outputBind.SetFocus()
    [System.Windows.Forms.SendKeys]::SendWait('+{F10}')
    Expand-KeyboardCategory 'Function keys'
    $f10 = Find-UcrElement $nameProperty 'F10'
    if ($f10.Current.ControlType -ne [System.Windows.Automation.ControlType]::MenuItem) {
        throw 'Shift+F10 did not open the grouped text menu.'
    }
    [System.Windows.Forms.SendKeys]::SendWait('{ESC}{ESC}')
    Write-Host 'PASS Shift+F10 preserves access to the same nested keyboard categories'

    $outputBind.GetCurrentPattern([System.Windows.Automation.InvokePattern]::Pattern).Invoke()
    Find-UcrElement $nameProperty '●  PRESS INPUT' | Out-Null
    [UcrWindowCapture]::MovePointerAway()
    [UcrWindowCapture]::Capture($handle,(Join-Path $directory 'UCR-keyboard-output-bind-listening.png')) | Out-Null
    $outputBind.GetCurrentPattern([System.Windows.Automation.InvokePattern]::Pattern).Invoke()
    Assert-SavedKeyboardKey 'K' 1
    Write-Host 'PASS Ordinary keyboard Bind listens for input; cancellation preserves the saved key'

    Open-OutputPicker 'Explicit button-only output'
    $controllerKey = Find-UcrElement $nameProperty 'Primary A'
    if ($controllerKey.Current.ControlType -ne [System.Windows.Automation.ControlType]::Button) {
        throw 'Controller primary Bind no longer opens the graphical control picker.'
    }
    [UcrWindowCapture]::MovePointerAway()
    [UcrWindowCapture]::CaptureDesktop((Join-Path $directory 'UCR-controller-output-picker-preserved.png'))
    [System.Windows.Forms.SendKeys]::SendWait('{ESC}')
    Write-Host 'PASS Controller Bind retains its graphical picker'
    function Select-PickerTab([string]$name) {
        $tab = Find-UcrElement $nameProperty $name
        $tab.GetCurrentPattern([System.Windows.Automation.SelectionItemPattern]::Pattern).Select()
        Start-Sleep -Milliseconds 150
    }
    # The pinned DTO declares Axis=0, Button=1, POV=2. JSON omits zero-valued
    # properties, so read them as integers before comparing descriptor fields.
    function Assert-SavedDirection([string]$profileName, [int]$axis, [int]$sign) {
        Start-Sleep -Milliseconds 200
        Save-UcrIfNeeded
        $saved = Read-UcrState
        $profile = @($saved.profiles | Where-Object title -eq $profileName)[0]
        $plugin = $profile.mappings[0].plugins[0].data
        $output = $plugin.outputs[0]
        if (-not $output.isBound -or [int]$output.keyType -ne 0 -or $output.keyValue -ne $axis -or
            $output.outputAxisDirection -ne $sign -or $plugin.rangePressed -ne (100 * $sign)) {
            throw "Incorrect saved provider polarity for $profileName axis $axis sign $sign."
        }
    }
    foreach ($family in @('Xbox','PlayStation')) {
        $profileName = $family + ' stick directions'
        Open-OutputPicker $profileName
        Select-PickerTab 'Axes'
        (Find-UcrElement $nameProperty 'Left trigger').GetCurrentPattern(
            [System.Windows.Automation.InvokePattern]::Pattern).Invoke()
        Start-Sleep -Milliseconds 200
        Save-UcrIfNeeded
        $state = Read-UcrState
        $profile = @($state.profiles | Where-Object title -eq $profileName)[0]
        $trigger = $profile.mappings[0].plugins[0].data.outputs[0]
        if ([int]$trigger.keyType -ne 0 -or $trigger.keyValue -ne 4 -or $profile.mappings[0].outputRepresentation -ne 4) {
            throw ("$family analogue trigger was not saved as its own range control: " + ($profile.mappings[0] | ConvertTo-Json -Depth 15 -Compress))
        }
        Write-Host "PASS $family analogue trigger stays in Axes and saves the correct trigger descriptor"
        if ($family -eq 'PlayStation') {
            Open-OutputPicker $profileName
            Select-PickerTab 'Buttons'
            (Find-UcrElement $nameProperty 'Left trigger button').GetCurrentPattern(
                [System.Windows.Automation.InvokePattern]::Pattern).Invoke()
            Start-Sleep -Milliseconds 200
            Save-UcrIfNeeded
            $state = Read-UcrState
            $profile = @($state.profiles | Where-Object title -eq $profileName)[0]
            $digital = $profile.mappings[0].plugins[0].data.outputs[0]
            if ([int]$digital.keyType -ne 1 -or $digital.keyValue -ne 10 -or $profile.mappings[0].outputRepresentation -ne 3) {
                throw 'PlayStation digital trigger button was confused with its analogue trigger axis.'
            }
            Write-Host 'PASS PlayStation trigger button stays in Buttons and retains its separate descriptor'
        }
        foreach ($stick in @('Left','Right')) {
            foreach ($direction in @('Up','Down')) {
                Open-OutputPicker $profileName
                Select-PickerTab 'Directions'
                $caption = $stick + ' Stick ' + $direction
                (Find-UcrElement $nameProperty $caption).GetCurrentPattern(
                    [System.Windows.Automation.InvokePattern]::Pattern).Invoke()
                $axis = $(if ($stick -eq 'Left') { 1 } else { 3 })
                $sign = $(if ($direction -eq 'Up') { -1 } else { 1 })
                if ($family -eq 'Xbox') { $sign = -$sign }
                Assert-SavedDirection $profileName $axis $sign
                Open-OutputPicker $profileName
                $current = Find-UcrElement $nameProperty $caption
                if ($current.Current.ItemStatus -ne 'Current binding') {
                    throw "Reopened picker did not retain selected direction $caption for $family."
                }
                if ($stick -eq 'Left' -and $direction -eq 'Up') {
                    Start-Sleep -Milliseconds 250
                    [UcrWindowCapture]::MovePointerAway()
                    [UcrWindowCapture]::CaptureDesktop((Join-Path $directory ('UCR-' + $family + '-stick-up-selected.png')))
                }
                [System.Windows.Forms.SendKeys]::SendWait('{ESC}')
                Write-Host "PASS $family $caption saves physical sign $sign and reopens on the selected direction"
            }
        }
        Open-OutputPicker $profileName
        Select-PickerTab 'Axes'
        (Find-UcrElement $nameProperty 'Left stick Y axis').GetCurrentPattern(
            [System.Windows.Automation.InvokePattern]::Pattern).Invoke()
        Start-Sleep -Milliseconds 200
        Save-UcrIfNeeded
        $state = Read-UcrState
        $profile = @($state.profiles | Where-Object title -eq $profileName)[0]
        $full = $profile.mappings[0].plugins[0].data.outputs[0]
        if ($full.keyValue -ne 1 -or [int]$full.outputAxisDirection -ne 0) { throw 'Full-axis rebinding did not clear the signed restriction.' }
        Write-Host "PASS $family full-axis choice clears the signed restriction"
    }


}
catch {
    $_ | Out-String | Set-Content -LiteralPath (Join-Path $directory 'capture-error.txt')
    Copy-Item -LiteralPath (Join-Path $dataRoot 'state.json') -Destination (Join-Path $directory 'saved-fixture-state.json') -ErrorAction SilentlyContinue
    Get-ChildItem -LiteralPath $dataRoot -Recurse -ErrorAction SilentlyContinue |
        Select-Object FullName,Length,LastWriteTime | Out-String -Width 300 |
        Set-Content -LiteralPath (Join-Path $directory 'fixture-files.txt')
    try { [UcrWindowCapture]::Capture($handle, (Join-Path $directory 'UCR-visual-audit-failure.png')) | Out-Null } catch {}
    Write-Error $_
    throw
}
finally {
    if ($null -ne $process) {
        try { if (-not $process.HasExited) { Stop-Process -Id $process.Id -Force } } catch {}
    }
}
