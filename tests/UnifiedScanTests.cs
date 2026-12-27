using System;
using System.Linq;
using Wsm;

internal static class UnifiedScanTests
{
    private static void Assert(bool value,string name){
        if(!value) throw new InvalidOperationException("Unified driver scan: "+name);
        Console.WriteLine("PASS unified driver scan: "+name);
    }
    internal static void Run(){
        var ok=new DriverInventory{Name="Working network",Instance="OK",Class="Net",Inf="oem2.inf",Provider="Intel",Version="1.0",HardwareIds=new[]{"PCI\\EXACT"},CompatibleIds=new[]{"PCI\\COMPAT"},Problem=0};
        var missing=new DriverInventory{Name="Unbound device",Instance="MISSING",Class="Net",HardwareIds=new[]{"PCI\\EXACT"},Problem=28};
        var issue=new DriverInventory{Name="Faulty device",Instance="ISSUE",Class="Net",Inf="oem8.inf",Version="1.0",Problem=10};
        var bridge=new DriverInventory{Name="Bridge",Instance=@"PCI\BRIDGE",Class="System",Inf="pci.inf",Version="1.0",
            HardwareIds=new[]{"PCI\\BRIDGE"},CompatibleIds=new[]{@"PCI\CC_060400"},Problem=0};
        var newer=new DriverCandidate{Name="Working network",Instance="OK",Provider="Intel",CurrentProvider="Intel",CurrentInf="oem2.inf",Inf="oem3.inf",Version="2.0",CurrentVersion="1.0"};
        var alternate=new DriverCandidate{Name="Working network",Instance="OK",Provider="Different",CurrentProvider="Intel",CurrentInf="oem2.inf",Inf="oem4.inf",Version="9.0",CurrentVersion="1.0"};
        var offers=new[]{
            new DriverUpdateOffer{Key="first",Title="WUA offer",Class="Net",HardwareId="PCI\\EXACT",StageAllowed=true},
            new DriverUpdateOffer{Key="compatible",Title="WUA compatible",Class="Net",HardwareId="PCI\\COMPAT",StageAllowed=true},
            new DriverUpdateOffer{Key="bridge",Title="Bridge",Class="System",HardwareId="PCI\\BRIDGE",StageAllowed=true},
            new DriverUpdateOffer{Key="unknown",Title="Other",Class="Net",HardwareId="PCI\\UNKNOWN",StageAllowed=true}
        };
        var vendor=new VendorDevice{Vendor="Intel",Name="Working network",Instance="OK",Download="https://downloadmirror.intel.com/file.zip"};
        var portal=new VendorDevice{Vendor="Realtek",Name="Realtek Ethernet",Instance=@"PCI\VEN_10EC&DEV_8125\TEST",Class="Net",
            HardwareIds=new[]{@"PCI\VEN_10EC&DEV_8125"},Portal="https://www.realtek.com/Download/ToDownload?downloadid=1",PackageVersion="11.034.50"};
        var result=UnifiedDriverScan.Compose(new[]{ok,missing,issue,bridge},new[]{newer,alternate},offers,new[]{vendor,portal},true);
        Assert(result.DeviceCount==4 && result.Local.Length==2,"preserves inventory and install candidates");
        Assert(result.Offers.Any(r=>r.Status=="missing" && r.Instance=="MISSING") && result.Offers.Any(r=>r.Status=="problem" && r.Instance=="ISSUE"),"separates missing and faulty devices");
        Assert(result.Offers.Any(r=>r.Status=="update" && r.Candidate==newer) && result.Offers.Any(r=>r.Status=="alternate" && r.Candidate==alternate),"version comparison respects provider");
        Assert(result.Offers.Any(r=>r.WuaKey=="first" && r.Instance=="OK") && result.Offers.Any(r=>r.WuaKey=="compatible" && r.Instance=="OK"),"exact and compatible hardware ID matching");
        Assert(result.Offers.Any(r=>r.BatchEligible&&r.WuaKey=="first"&&r.ClassGuid==DriverTicket.ClassId("Net")),"eligible WUA offer can enter mixed selection");
        Assert(!result.Offers.Any(r=>r.Instance=="MISSING" && r.WuaKey!=null) && !result.Offers.Any(r=>r.WuaKey=="bridge"),"no unsafe queue for missing driver or chipset bridge");
        Assert(result.Offers.Any(r=>r.Title=="Other" && r.Status=="unavailable") && result.Offers.Any(r=>r.Vendor==vendor && r.Status=="vendor"),"unmatched and provisional source distinction");
        Assert(result.Offers.Any(r=>r.Vendor==portal && r.Status=="portal" && r.WuaKey==null),"portal requiring verification remains distinct");
        Assert(!result.Offers.Any(r=>r.Status=="portal"&&r.BatchEligible),"portal cannot enter automatic queue");
        const string nv=@"PCI\VEN_10DE&DEV_1E02", amd=@"pci\ven_1002&dev_1506", intel=@"PCI\VEN_8086&DEV_7D55&SUBSYS_123410DE";
        const string usb=@"USB\VID_1234&PID_5678&MI_01";
        var gpu=new DriverInventory{Instance=nv+@"\GPU",Class="Display",HardwareIds=new[]{nv},CompatibleIds=new[]{@"PCI\CC_0300"},Problem=10};
        var unknown=new DriverInventory{Instance=usb+@"\SERIAL",HardwareIds=new[]{usb+@"\SERIAL",usb},Problem=28};
        var unboundGpu=new DriverInventory{Instance=amd+@"\GPU",HardwareIds=new[]{amd},CompatibleIds=new[]{@"PCI\CC_030000"},Problem=28};
        var video=new[]{VendorDrivers.Match("NVIDIA GeForce RTX 4060",gpu.Instance,"Display",new[]{nv}),
            VendorDrivers.Match("AMD Radeon RX 7800 XT",unboundGpu.Instance,"display",new[]{amd}),
            VendorDrivers.Match("Intel Arc A380",intel+@"\TEST","Display",new[]{intel})};
        Assert(VendorDrivers.SearchAll(video).Single().Vendor=="Intel","skip NVIDIA and Radeon before vendor network lookups, retain Intel");
        var filtered=UnifiedDriverScan.Compose(new[]{gpu,unboundGpu,unknown,ok},
            new[]{new DriverCandidate{Instance=gpu.Instance},new DriverCandidate{Instance=amd,ClassGuid=DriverTicket.ClassId("Display")},newer},
            new[]{new DriverUpdateOffer{Class="DISPLAY",HardwareId=amd},new DriverUpdateOffer{Class="Display",HardwareId=@"PCI\CC_0300"},
                new DriverUpdateOffer{Class="Display",Manufacturer="NVIDIA Corporation"},offers[0]},video,true);
        Assert(filtered.Local.Single()==newer && filtered.Vendors.Single().Vendor=="Intel" && filtered.Offers.Single(r=>r.Status=="wua").WuaKey=="first" &&
            !filtered.Offers.Any(r=>r.Status=="unavailable"||r.Candidate!=null&&r.Candidate!=newer),"no GPU offers via local, catalog, unmatched or generic Windows Update IDs");
        Assert(filtered.DeviceCount==4 && filtered.Offers.Count(r=>r.Status=="missing"||r.Status=="problem")==3 &&
            filtered.Offers.Single(r=>r.CatalogModel!=null).CatalogModel==usb,"keep PnP issues and expose only the non-GPU model for lookup");
        Assert(DriverTicket.UsesVendorApp("Display",null,"Advanced Micro Devices, Inc.") &&
            !DriverTicket.UsesVendorApp("System",@"PCI\VEN_1022&DEV_790B","AMD") && !DriverTicket.UsesVendorApp("Media",nv,"NVIDIA") &&
            !DriverTicket.UsesVendorApp("Net",amd) && !DriverTicket.UsesVendorApp("Display",intel),"preserve chipset, audio, network and unrelated graphics");
        Assert(VendorDrivers.CatalogModel(new[]{usb+@"\SERIAL",usb+"&x=y",usb+"#tracking",nv+@"\PRIVATE"})==null &&
            VendorDrivers.CatalogModel(new[]{intel})==intel,"never send an instance path or arbitrary suffix to Catalog");
        Assert(UnifiedDriverScan.Compose(new DriverInventory[0],new DriverCandidate[0],new DriverUpdateOffer[0],new VendorDevice[0],false).Offers.Length==0,"empty search is valid");
    }
}
