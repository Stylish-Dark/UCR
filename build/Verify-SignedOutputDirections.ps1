$ErrorActionPreference = 'Stop'
$source = Join-Path $env:RUNNER_TEMP 'SignedOutputDirections.cs'
@'
using System;
using System.Collections.Generic;
using System.IO;
using System.Linq;
using System.Reflection;
using System.Windows;
using System.Windows.Threading;
using System.Threading;
using System.Threading.Tasks;
using HidWizards.IOWrapper.DataTransferObjects;
using HidWizards.IOWrapper.ProviderInterface.Interfaces;
using HidWizards.UCR.Core;
using HidWizards.UCR.Core.Managers;
using HidWizards.UCR.Core.Models;
using HidWizards.UCR.Core.Models.Binding;
using HidWizards.UCR.Plugins.Remapper;
using HidWizards.UCR.ViewModels.Dialogs;
using HidWizards.UCR.ViewModels.ProfileViewModels;
using HidWizards.UCR.ViewModels.Presentation;

internal static class SignedOutputDirections
{
    private static int checks;
    private static void Check(bool condition, string message)
    {
        if (!condition) throw new InvalidOperationException(message);
        Console.WriteLine("PASS " + message); checks++;
    }
    [STAThread]
    public static int Main()
    {
        AppDomain.CurrentDomain.AssemblyResolve += delegate(object sender, ResolveEventArgs args) {
            string file = new AssemblyName(args.Name).Name + ".dll";
            foreach (string path in new[] { Path.Combine("lib", file), Path.Combine("Plugins", "UCR.Plugins", file) })
                if (File.Exists(path)) return Assembly.LoadFrom(Path.GetFullPath(path));
            return null;
        };
        try { return Run(); }
        catch (Exception error) { Console.Error.WriteLine(error); return 1; }
    }
    private static DeviceBindingNode Node(string name, BindingType type, int index)
    {
        return new DeviceBindingNode { Title = name, DeviceBindingInfo = new DeviceBindingInfo {
            DeviceBindingCategory = type == BindingType.Axis ? DeviceBindingCategory.Range : DeviceBindingCategory.Momentary,
            KeyType = (int)type, KeyValue = index, KeySubValue = 0 } };
    }
    private static Device Cached(string title, string provider, string handle, List<DeviceBindingNode> menu)
    {
        return new Device(new DeviceCache { Title = title, ProviderName = provider,
            DeviceHandle = handle, DeviceNumber = 0, DeviceBindingMenu = menu });
    }
    private static Profile MakeProfile(Context context, string title, Device output)
    {
        Profile profile = context.ProfilesManager.CreateProfile(title, null, null);
        profile.AddDeviceConfigurations(new List<DeviceConfiguration> { new DeviceConfiguration(output) }, DeviceIoType.Output);
        context.ProfilesManager.AddProfile(profile);
        return profile;
    }
    private static Mapping AddRoute(Profile profile, string name, Plugin plugin)
    {
        Mapping mapping = profile.AddMapping(name);
        if (!mapping.AddPlugin(plugin)) throw new InvalidOperationException("Could not create route");
        mapping.InputRepresentation = 3; mapping.OutputRepresentation = plugin is ButtonToAxis ? 2 : 3;
        mapping.DirectionalCapacity = 1; mapping.UseInputExpression = true;
        mapping.DeviceBindings[0].InputExpressionInputKind = 0;
        mapping.DeviceBindings[0].InputExpressionKindConfigured = true;
        return mapping;
    }
    private static BindingVisualDescriptor Descriptor(MappingViewModel mapping)
    {
        DeviceBinding binding = mapping.Plugins[0].DeviceBindings[0].DeviceBinding;
        return new BindingVisualDescriptor { BindingGuid = binding.Guid, DeviceConfigurationGuid = binding.DeviceConfigurationGuid };
    }
    private static int Run()
    {
        new Application();
        SynchronizationContext.SetSynchronizationContext(new DispatcherSynchronizationContext());
        using (Context context = new Context())
        {
            foreach (string family in new[] { "xb360", "ds4", "vjoy" })
            {
                List<DeviceBindingNode> menu = new List<DeviceBindingNode> {
                    Node("LX", BindingType.Axis, 0), Node("LY", BindingType.Axis, 1),
                    Node("RX", BindingType.Axis, 2), Node("RY", BindingType.Axis, 3) };
                Device device = Cached(family + " direction fixture",
                    family == "vjoy" ? "Core_vJoyInterfaceWrap" : "Core_ViGEm", family, menu);
                Profile profile = MakeProfile(context, family + " direction profile", device);
                Mapping route = AddRoute(profile, "Signed output direction", new ButtonToAxis());
                using (ProfileViewModel vm = new ProfileViewModel(profile))
                {
                    MappingViewModel mapping = vm.MappingsList[0];
                    List<QuickBindingOption> choices = mapping.GetQuickOutputBindingOptions(Descriptor(mapping));
                    Check(choices.Count(item => item.OutputAxisDirection != 0) == 8,
                        family + " offers exactly eight named stick directions");
                    foreach (string stick in new[] { "Left", "Right" })
                    foreach (string name in new[] { "Up", "Down", "Left", "Right" })
                    {
                        QuickBindingOption choice = choices.Single(item => item.DisplayName == stick + " Stick " + name);
                        bool vertical = name == "Up" || name == "Down";
                        int expected = name == "Up" || name == "Left" ? -1 : 1;
                        if (family == "xb360" && vertical) expected = -expected;
                        Console.WriteLine("DIRECTION " + family + " " + choice.DisplayName +
                            " expected=" + expected + " actual=" + choice.OutputAxisDirection);
                        Check(choice.OutputAxisDirection == expected,
                            family + " " + choice.DisplayName + " uses the provider's physical polarity");
                        string glyph = name == "Up" ? "↑" : name == "Down" ? "↓" : name == "Left" ? "←" : "→";
                        Check(choice.DirectionGlyph == glyph, family + " " + choice.DisplayName + " retains its named arrow");
                        Check(mapping.ApplyQuickOutputBinding(Descriptor(mapping), choice),
                            family + " assigns " + choice.DisplayName);
                        DeviceBinding binding = route.Plugins[0].Outputs[0];
                        short received = 0;
                        binding.OutputSink = delegate(short value) { received = value; };
                        route.Plugins[0].Update((short)1);
                        Check(received == (expected < 0 ? short.MinValue : short.MaxValue),
                            family + " " + choice.DisplayName + " emits the expected signed extreme");
                        route.Plugins[0].Update((short)0);
                        Check(received == 0, family + " " + choice.DisplayName + " returns to neutral on release");
                        binding.WriteOutput(expected < 0 ? short.MaxValue : short.MinValue);
                        Check(received == 0, family + " " + choice.DisplayName + " rejects the opposite half axis");
                    }
                    QuickBindingOption full = choices.Single(item => item.Title == "LY" && item.OutputAxisDirection == 0);
                    Check(mapping.ApplyQuickOutputBinding(Descriptor(mapping), full), family + " can return to a full Y axis");
                    DeviceBinding unrestricted = route.Plugins[0].Outputs[0];
                    Check(unrestricted.OutputAxisDirection == 0, family + " full-axis choice clears the half-axis restriction");
                    short output = 0;
                    unrestricted.OutputSink = delegate(short value) { output = value; };
                    unrestricted.WriteOutput(short.MinValue);
                    Check(output == short.MinValue, family + " full axis retains the negative range");
                    unrestricted.WriteOutput(short.MaxValue);
                    Check(output == short.MaxValue, family + " full axis retains the positive range");
                }
            }
        }
        Console.WriteLine("Signed output direction passed " + checks + " checks.");
        return 0;
    }
}
'@ | Set-Content -LiteralPath $source -Encoding UTF8
$csc = Join-Path $env:WINDIR 'Microsoft.NET\Framework64\v4.0.30319\csc.exe'
$framework = Join-Path $env:WINDIR 'Microsoft.NET\Framework64\v4.0.30319'
$wpf = Join-Path $framework 'WPF'
$refs = @('.\release\UCR.exe', '.\release\lib\UCR.Core.dll', '.\release\Plugins\UCR.Plugins\UCR.Plugins.dll',
          '.\release\lib\IOWrapper.DTOs.dll', '.\release\lib\IOWrapper.IProvider.dll',
          (Join-Path $wpf 'PresentationFramework.dll'), (Join-Path $wpf 'PresentationCore.dll'),
          (Join-Path $wpf 'WindowsBase.dll'), 'System.Xaml.dll', 'System.Core.dll', 'Microsoft.CSharp.dll')
$compileArguments = @('/nologo', '/target:exe', '/out:.\release\UCR.DirectionTests.exe') + @($refs | ForEach-Object { '/r:' + $_ }) + @($source)
& $csc @compileArguments
if ($LASTEXITCODE -ne 0) { throw 'Could not compile the signed output direction verifier.' }
Copy-Item '.\release\UCR.exe.config' '.\release\UCR.DirectionTests.exe.config'
Push-Location '.\release'
try {
    & '.\UCR.DirectionTests.exe'
    if ($LASTEXITCODE -ne 0) { throw 'Signed output direction verification failed.' }
} finally { Pop-Location }
