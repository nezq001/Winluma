$ErrorActionPreference='Stop'
Confirm-LabGuest
$base='C:\Winluma-WinGet'
New-Item $base -ItemType Directory | Out-Null
Expand-Archive "$PSScriptRoot\deps.zip" $base
$deps=@(Get-ChildItem $base -Recurse -File | Where-Object { $_.FullName -match '\\x64\\' -and $_.Extension -in '.appx','.msix' })
if(!$deps){throw 'Missing x64 dependencies'}
Write-Lab "Dependencies $($deps.Name -join ',')"
Add-AppxPackage -Path "$PSScriptRoot\app.msixbundle" -DependencyPath $deps.FullName
$client=Join-Path (Get-AppxPackage Microsoft.DesktopAppInstaller).InstallLocation 'winget.exe'
Write-Lab "WinGet $(& $client --version)"
$check=$type.GetMethod('TryCheckWinGet',[Reflection.BindingFlags]'NonPublic,Static')
$argsCheck=[object[]]@($true,$null)
if(!$check.Invoke($null,$argsCheck)){throw $argsCheck[1]}
Write-Lab "Verified $($argsCheck[1])"

. "$PSScriptRoot\desktop.ps1"
$settings=[Microsoft.Win32.Registry]::CurrentUser.CreateSubKey('Software\WindowsSetupManager\UI')
$settings.SetValue('Language','en')
$settings.Close()
$targets=(Get-Content "$PSScriptRoot\apps.txt" -Raw).Trim().Split(' ')
$failed=@()
function Version-Of($id){
    $file="$base\$([guid]::NewGuid()).json"
    & $client export -o $file --source winget --include-versions --disable-interactivity | Out-Null
    if($LASTEXITCODE){throw "export $LASTEXITCODE"}
    $data=Get-Content -Raw -Encoding UTF8 $file | ConvertFrom-Json
    $entry=@($data.Sources.Packages | Where-Object PackageIdentifier -eq $id)
    if($entry.Count -gt 1){throw 'Multiple registrations'}
    if($entry.Count){return $entry[0].Version}
}
function Invoke-Ui($action){
    Write-Lab "BEGIN $id $action"
    Invoke-LabUiButton $action
    $preview=Get-LabUiDialog $action $id
    $choice=Find-LabUiControl $preview ([Windows.Automation.ControlType]::CheckBox) 'Skip installer dialogs (default settings)'
    if($action -eq 'Uninstall' -and $id -in 'Mozilla.Firefox','Valve.Steam','Rustlang.Rustup','Microsoft.VisualStudio.2022.BuildTools'){
        if($choice){throw 'Silent uninstall still offered'}
    }else{
        $toggle=$choice.GetCurrentPattern([Windows.Automation.TogglePattern]::Pattern)
        if($toggle.Current.ToggleState -ne 'Off'){throw 'Silent not opt-in'}
        $toggle.Toggle()
        if($toggle.Current.ToggleState -ne 'On'){throw 'Silent not selected'}
    }
    Invoke-LabUiButton $action $preview
    $state=@{time=[datetime]::UtcNow;last=''}
    $report=Wait-LabUi "report $id $action" {
        if(([datetime]::UtcNow-$state.time).TotalSeconds -gt 1.5){
            $state.time=[datetime]::UtcNow
            $titles=@()
            foreach($win in [Windows.Automation.AutomationElement]::RootElement.FindAll([Windows.Automation.TreeScope]::Children,[Windows.Automation.Condition]::TrueCondition)){
                $title=$win.Current.Name
                if(!$title -or $win.Current.ProcessId -eq $proc.Id){continue}
                $titles+=$title
                if($action -ne 'Uninstall'){continue}
                if($id -eq 'Rustlang.Rustup' -and $title -eq "$env:USERPROFILE\.cargo\bin\rustup.exe"){
                    $task=Get-CimInstance Win32_Process -Filter "Name='rustup.exe'" | Where-Object {$_.ExecutablePath -eq $title}
                    $titles+="Rustup $($task.CommandLine) $($win.Current.ClassName)"
                    if($task -and $task.CommandLine -match 'uninstall'){
                        if(!$state.sent){
                            Start-Sleep -Seconds 2
                            $reply=Start-Job -ArgumentList $task.ProcessId -ScriptBlock {
                                param($target)
                                $ErrorActionPreference='Stop'
                                Add-Type -TypeDefinition @'
using System;
using System.Runtime.InteropServices;
public static class Reply {
 [StructLayout(LayoutKind.Explicit, Size=20)]
 public struct Key {
  [FieldOffset(0)] public ushort Type;
  [FieldOffset(4)] public int Down;
  [FieldOffset(8)] public ushort Count;
  [FieldOffset(10)] public ushort Code;
  [FieldOffset(12)] public ushort Scan;
  [FieldOffset(14)] public ushort Text;
 }
 [DllImport("kernel32.dll")] static extern bool FreeConsole();
 [DllImport("kernel32.dll",SetLastError=true)] static extern bool AttachConsole(int id);
 [DllImport("kernel32.dll",CharSet=CharSet.Unicode,SetLastError=true)] static extern IntPtr CreateFile(string name,uint access,uint share,IntPtr sa,uint mode,uint attrs,IntPtr template);
 [DllImport("kernel32.dll",SetLastError=true)] static extern bool WriteConsoleInputW(IntPtr h,Key[] keys,uint n,out uint written);
 public static void Confirm(int pid){
  FreeConsole();
  if(!AttachConsole(pid))throw new System.ComponentModel.Win32Exception();
  try {
   var h=CreateFile("CONIN$",0xC0000000,3,IntPtr.Zero,3,0,IntPtr.Zero);
   var keys=new Key[4];
   for(int i=0;i<4;i++) keys[i]=new Key{Type=1,Down=1-i%2,Count=1,Code=(ushort)(i<2?89:13),Scan=(ushort)(i<2?21:28),Text=(ushort)(i<2?121:13)};
   uint written;
   if(!WriteConsoleInputW(h,keys,4,out written)||written!=4)throw new System.ComponentModel.Win32Exception();
  }finally{FreeConsole();}
 }
}
'@
                                $p=Get-CimInstance Win32_Process -Filter "ProcessId=$target"
                                if($p.ExecutablePath -ne "$env:USERPROFILE\.cargo\bin\rustup.exe" -or $p.CommandLine -notmatch ' self uninstall$'){throw 'Unexpected console'}
                                [Reply]::Confirm($target)
                            }
                            $null=Wait-Job $reply -Timeout 30
                            Receive-Job $reply -ErrorAction Stop
                            $state.sent=$true
                            Write-Lab 'CONFIRM Rustup uninstall'
                        }
                    }
                }
            }
            if("$titles" -ne $state.last){Write-Lab "WINDOWS $id $titles";$state.last="$titles"}
        }
        $popup=[LabUiProbe]::GetLastActivePopup($handle)
        if($popup -eq $handle -or $popup -eq [IntPtr]::Zero){return}
        $w=[Windows.Automation.AutomationElement]::FromHandle($popup)
        if($w.Current.Name -ne $action -or $w.Current.ProcessId -ne $proc.Id){return}
        $edit=Find-LabUiControl $w ([Windows.Automation.ControlType]::Edit) $null
        if(!$edit){return}
        $value=$edit.GetCurrentPattern([Windows.Automation.ValuePattern]::Pattern).Current.Value
        if($value.StartsWith($id+' ')){$value}
    } 450
    Write-Lab "RESULT $id $action $report"
    Close-LabUiReport $action $id
    if($action -eq 'Upgrade' -and $id -eq 'Valve.Steam' -and $report.EndsWith('No applicable update')){return $true}
    if($report -notmatch '0x00000000$'){
        Get-ChildItem "$env:LOCALAPPDATA\Packages\Microsoft.DesktopAppInstaller_8wekyb3d8bbwe\LocalState\DiagOutputDir\WinGet-*.log" | Sort-Object LastWriteTime -Descending | Select-Object -First 1 | ForEach-Object {
            Get-Content $_.FullName | Select-String 'error|failed|0x8|no applicable|requires' | Select-Object -Last 4 | ForEach-Object {Write-Lab (($_.Line -split 'https?://')[0])}
        }
        return $false
    }
    return $true
}
function Remove-TestApp {
    if(!(Invoke-Ui Uninstall)){throw 'Uninstall failed'}
    & $client list --id $id --exact --source winget --disable-interactivity | Out-Null
    if($LASTEXITCODE -ne -1978335212){throw "Uninstall verification $LASTEXITCODE"}
    Write-Lab "REMOVED $id"
}
foreach($id in $targets){
    $proc=$null
    try{
        if($id -notin [Wsm.SoftwareEngine]::Ids){throw "Unknown ID $id"}
        $versions=@(& $client show --versions --source winget --id $id --exact --disable-interactivity | ForEach-Object {$_.Trim()} | Where-Object {$_ -match '^\d[\w.+-]*$'})
        Write-Lab "VERSIONS $id $($versions | Select-Object -First 4)"
        & $client list --id $id --exact --source winget --disable-interactivity | Out-Null
        if($LASTEXITCODE -ne -1978335212){throw "Unexpected initial status $LASTEXITCODE"}
        $proc=Start-Process $app -PassThru
        $handle=Wait-LabUi 'Winluma startup' {
            $proc.Refresh()
            if($proc.MainWindowHandle -ne [IntPtr]::Zero){$proc.MainWindowHandle}
        }
        $main=[Windows.Automation.AutomationElement]::FromHandle($handle)
        Invoke-LabUiButton 'Software center'
        $label=[Wsm.SoftwareEngine]::Label($id,$true)
        $box=Wait-LabUi $label {Find-LabUiControl $main ([Windows.Automation.ControlType]::CheckBox) $label}
        $selection=$box.GetCurrentPattern([Windows.Automation.TogglePattern]::Pattern)
        if($selection.Current.ToggleState -eq 'Off'){$selection.Toggle()}
        if($versions.Count -lt 2){
            if(!(Invoke-Ui Install)){throw 'Install failed'}
            $only=Version-Of $id
            Write-Lab "INSTALLED $id $only"
            if(!$only -or $id -ne 'Valve.Steam' -or !(Invoke-Ui Upgrade) -or (Version-Of $id) -ne $only){throw 'Single version check failed'}
            Remove-TestApp
            Write-Lab "SINGLE $id"
            continue
        }
        $before=$null
        if($id -eq 'TheDocumentFoundation.LibreOffice' -and (Test-Path "$PSScriptRoot\office.msi")){
            Assert-Package "$PSScriptRoot\office.msi" '0E6918C273EABBDBBD800EE0DACBBF130A14C13C2E4CEC861B06DD59E015BF94'
            $msi=Start-Process msiexec.exe -ArgumentList "/i $PSScriptRoot\office.msi /qn /norestart" -Wait -PassThru
            Write-Lab "BASELINE $id WinGet manifest checksum, MSI $($msi.ExitCode)"
            $before=Version-Of $id
        }
        foreach($version in ($versions | Select-Object -Skip 1 -First 5)){
            if($before){break}
            & $client install --id $id --exact --version $version --source winget --silent --disable-interactivity | Out-Null
            Write-Lab "BASELINE $id $version code=$LASTEXITCODE"
            $before=Version-Of $id
            if($before){break}
        }
        if(!$before){throw 'Older version installation failed'}
        Write-Lab "BEFORE $id $before"
        $success=Invoke-Ui Upgrade
        $after=Version-Of $id
        Write-Lab "CHANGE $id $before -> $after"
        if($after){Remove-TestApp}
        if(!(Invoke-Ui Install)){throw 'Install failed'}
        $latestApp=Version-Of $id
        Write-Lab "INSTALLED $id $latestApp"
        if(!$latestApp){throw 'Missing after installation'}
        Remove-TestApp
        if(!$success -or $before -eq $after -or $after -ne $latestApp){throw 'Version change not proven'}
        Write-Lab "COMPLETE $id"
    }catch{
        Write-Lab "ISSUE $id $_ $($_.ScriptStackTrace)"
        $failed+=$id
    }finally{
        if($proc -and !$proc.HasExited){
            $null=$proc.CloseMainWindow()
            if(!$proc.WaitForExit(12000)){throw "Busy $id"}
        }
    }
}
if($failed.Count){throw "Incomplete $failed"}
Write-Lab "WINLUMA-LAB PASS WINGET $targets"
