# Use real Catalog responses and CABs on disposable runners. No staging or binding.
param([Parameter(Mandatory)][ValidateSet('NVIDIA','AMD','Intel','Realtek')][string]$Vendor)
$ErrorActionPreference='Stop'
if($env:COMPUTERNAME -ine 'WinlumaLab' -or $env:USERNAME -ine 'LabOperator' -or
    (Get-CimInstance Win32_ComputerSystem).Model -cne 'Disposable driver VM' -or
    (Get-CimInstance Win32_OperatingSystem).ProductType -ne 1 -or
    ([Security.Principal.WindowsPrincipal][Security.Principal.WindowsIdentity]::GetCurrent()).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)){
    throw 'Requires the non-elevated Windows client lab account'
}
$log=Join-Path $env:USERPROFILE "catalog-$Vendor.txt"
function Write-Result([string]$message){Add-Content -LiteralPath $log -Value $message -Encoding UTF8}
trap {Write-Result ("FAIL "+$_.Exception.GetBaseException().Message+' '+$_.ScriptStackTrace);exit 1}
$ids=@{
    NVIDIA='PCI\VEN_10DE&DEV_1E02'
    AMD='PCI\VEN_1002&DEV_1506&SUBSYS_16031043&REV_C1'
    Intel='PCI\VEN_8086&DEV_7D55&SUBSYS_0C911028'
    Realtek='USB\VID_0BDA&PID_8156&REV_3101'
}
$id=$ids[$Vendor]
$cls=if($Vendor -eq 'Realtek'){'Net'}else{'Display'}
$assembly=[Reflection.Assembly]::LoadFrom("$env:ProgramFiles\Windows Setup Manager\WindowsSetupManager.exe")
$flags=[Reflection.BindingFlags]'Static,NonPublic'
$source=$assembly.GetType('Wsm.VendorDrivers',$true)
$device=[Wsm.VendorDrivers]::Match('Catalog fixture',($id+'\FIXTURE'),$cls,[string[]]@($id),$null)
if(!$device -or $device.Vendor -ne $Vendor){throw 'Device mapping failed'}
$source.GetMethod('FindCatalogOffer',$flags).Invoke($null,[object[]]@($device.PSObject.BaseObject,26100))
if(!$device.CatalogSource -or !$device.Sha256){throw "No verified 24H2 offer for $id"}
Write-Result "OFFER $Vendor $id $($device.PackageVersion) $($device.CatalogSource) $($device.CatalogBytes)"
$work=New-Item -ItemType Directory -Path (Join-Path $env:TEMP ([guid]::NewGuid().ToString('N')))
$file=Join-Path $work.FullName 'driver.cab'
$output=(New-Item -ItemType Directory -Path (Join-Path $work.FullName 'payload')).FullName
$stream=[IO.File]::OpenWrite($file)
try{
    $null=$source.GetMethod('Transfer',$flags).Invoke($null,[object[]]@($device.PSObject.BaseObject,[string]$device.Download,$stream.PSObject.BaseObject,[long]$device.CatalogBytes))
}finally{$stream.Dispose()}
if((Get-Item $file).Length -ne $device.CatalogBytes -or (Get-FileHash $file).Hash -ine $device.Sha256){throw 'Payload changed'}
Write-Result "VERIFIED $Vendor CAB SHA256 $($device.Sha256)"
$assembly.GetType('Wsm.Cabinet').GetMethod('ExtractBounded',$flags).Invoke($null,[object[]]@([string]$file,[string]$output,($cls -eq 'Display')))
$scan=$assembly.GetType('Wsm.VendorPackage').GetMethod('FindCandidates',$flags)
$versionMatches=$source.GetMethod('CatalogVersionMatches',$flags)
$found=@($scan.Invoke($null,[object[]]@($device.PSObject.BaseObject,[string]$output)) | Where-Object {$_.HardwareId -ieq $id -and $versionMatches.Invoke($null,[object[]]@([string]$device.PackageVersion,[string]$_.Version))})
if(!$found.Count){
    Get-ChildItem $output -Recurse -Filter '*.inf' | ForEach-Object {
        $file=$_.FullName
        $models=$assembly.GetType('Wsm.InfModels')
        $matched=$models.GetMethod('MatchingId',$flags).Invoke($null,[object[]]@($file,[string[]]@($id)))
        $provider=$models.GetMethod('VersionField',$flags).Invoke($null,[object[]]@($file,'Provider',[uint32]1))
        $valid=$assembly.GetType('Wsm.VendorSignature').GetMethod('VendorInfMatches',$flags).Invoke($null,[object[]]@($file,$Vendor,$cls))
        Write-Result "INF $($_.Name) matching=$matched provider=$provider valid=$valid"
        Write-Result ("Class "+$models.GetMethod('VersionField',$flags).Invoke($null,[object[]]@($file,'Class',[uint32]1)))
    }
    throw "No signed exact INF for $id version $($device.PackageVersion)"}
$device.HardwareIds=[string[]]@('PCI\VEN_0000&DEV_FFFF')
if($scan.Invoke($null,[object[]]@($device.PSObject.BaseObject,[string]$output)).Length){throw 'Unrelated hardware accepted'}
Write-Result "PASS $Vendor signed $($found[0].RelativePath) $($found[0].Version) $($found[0].Hash), unrelated hardware rejected"
