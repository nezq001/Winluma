using namespace System.Windows.Automation
param([ValidateSet('Inspect','Download','Install','Rollback','Verify')][string]$Step,[switch]$Decline)
$ErrorActionPreference='Stop'
if($Step -eq 'Inspect'){
    $outputFile=Join-Path $env:USERPROFILE 'inspection.txt'
    try{
        if($env:COMPUTERNAME -ine 'WinlumaLab' -or $env:USERNAME -ine 'LabReader' -or
            (Get-CimInstance Win32_ComputerSystem).Model -cne 'Disposable driver VM'){throw 'Wrong lab account or machine'}
        $assembly=[Reflection.Assembly]::LoadFrom("$env:ProgramFiles\Windows Setup Manager\WindowsSetupManager.exe")
        $adapters=@([Wsm.VendorDrivers]::Devices() | Where-Object Vendor -EQ 'VirtIO' | Sort-Object Instance)
        if($adapters.Count -ne 2){throw 'Missing VirtIO devices'}
        $path=Join-Path $PSScriptRoot 'new'
        $inspection=[Wsm.VendorDrivers]::InspectDetailed($adapters[0],$path,$true)
        try{
            $candidate=$inspection.Candidates[0]
            if($inspection.Candidates.Length -ne 1 -or $candidate.Hash -ine (Get-FileHash "$path\netkvm.inf").Hash -or
                $candidate.Version -ne '100.103.104.30200'){throw 'Unexpected NetKVM preview'}
            $prepare=$assembly.GetType('Wsm.VendorPackage',$true).GetMethod('Prepare',[Reflection.BindingFlags]'NonPublic,Static')
            $ticket=$prepare.Invoke($null,[object[]]@($inspection.PSObject.BaseObject,$candidate.PSObject.BaseObject))
            [IO.File]::WriteAllText($outputFile,$ticket)
        }finally{$inspection.Dispose()}
    }catch{
        [IO.File]::WriteAllText($outputFile,$_.Exception.GetBaseException().Message+' '+$_.ScriptStackTrace)
        exit 1
    }
    exit 0
}
Confirm-LabGuest
. "$PSScriptRoot\desktop.ps1"

function Read-Preview($title,[string[]]$expected) {
    $dialog=Get-LabUiDialog $title $expected[0]
    $box=Find-LabUiControl $dialog ([ControlType]::Edit) $null
    $detail=$box.GetCurrentPattern([ValuePattern]::Pattern).Current.Value
    foreach($field in $expected){
        if(!$field -or $detail.IndexOf($field,[StringComparison]::OrdinalIgnoreCase) -lt 0){throw "Unexpected $title plan. Missing $field"}
    }
    $dialog
}
function Get-DriverState {
    $ids=@(Get-LabAdapters)
    $active=@(Get-CimInstance Win32_PnPSignedDriver | Where-Object DeviceID -In $ids | Sort-Object DeviceID)
    if($active.Count -ne 2){throw 'Missing active driver'}
    foreach($row in $active){
        "$($row.DeviceID) $($row.InfName) $($row.DriverVersion) $((Get-FileHash "$env:windir\INF\$($row.InfName)").Hash)"
    }
    Get-ChildItem "$env:windir\INF\oem*.inf" | Sort-Object Name | ForEach-Object {"$($_.Name) $((Get-FileHash $_.FullName).Hash)"}
    foreach($key in 'DriverTransactions','DriverPublication'){
        $base="HKLM:\SOFTWARE\WindowsSetupManager\$key"
        if(Test-Path $base){
            foreach($node in @((Get-Item $base))+@(Get-ChildItem $base -Recurse | Sort-Object Name)){
                $node.Name
                foreach($name in ($node.GetValueNames() | Sort-Object)){"$name=$($node.GetValue($name) -join ',')"}
            }
        }
    }
    $dir="$env:ProgramData\WindowsSetupManager.DriverBackups"
    if(Test-Path $dir){
        Get-ChildItem $dir -Force -Recurse | Sort-Object FullName | ForEach-Object {
            $_.FullName
            if(!$_.PSIsContainer){(Get-FileHash $_.FullName).Hash}
        }
    }
}
function Confirm-UiPlan($dialog,$action,$verb,$button,[string[]]$expected){
    if(Get-Process -Name Wsm.DriverHost -ErrorAction SilentlyContinue){throw 'Unexpected broker before consent'}
    if($liveUac){
        $shell=New-Object -ComObject WScript.Shell
        $null=$shell.AppActivate($proc.Id)
        (Find-LabUiControl $dialog ([ControlType]::Button) $action).SetFocus()
        Start-Sleep -Milliseconds 500
    }
    if($Decline){
        if(!$liveUac){throw 'Refusal test requires the live guest'}
        $snapshot=(Get-DriverState) -join "`n"
        $caption=$dialog.Current.Name
        $verb="deny-$verb"
    }
    Invoke-LabUiButton $action $dialog
    if($liveUac){
        $null=Wait-LabUi 'Windows consent prompt' {
            Get-Process consent -ErrorAction SilentlyContinue | Where-Object { $_.SessionId -eq $proc.SessionId -and $_.Name -eq 'consent' }
        } 45
        Start-Sleep -Seconds 2
        $prompt=Get-Process consent -ErrorAction SilentlyContinue | Where-Object SessionId -EQ $proc.SessionId
        if($prompt.MainWindowHandle -ne [IntPtr]::Zero){$null=$shell.AppActivate($prompt.Id)}
        Write-Lab "UAC REQUEST $verb"
    }
    if($Decline){
        $cancelled='The operation was canceled.'
        $null=Read-Preview $caption @($cancelled)
        if(Get-Process Wsm.DriverHost -ErrorAction SilentlyContinue){throw 'Unexpected broker after refusal'}
        if(((Get-DriverState) -join "`n") -cne $snapshot){throw "Changed driver state after $verb"}
        Close-LabUiReport $caption $cancelled
        Write-Lab "UI PASS $verb unchanged active drivers, OEM INF files, journals and backups"
        return
    }
    $child=Wait-LabUi 'installed driver broker' {
        $matchesFound=@(Get-Process -Name Wsm.DriverHost -ErrorAction SilentlyContinue |
            Where-Object { $_.SessionId -eq $proc.SessionId -and $_.Path -ieq $broker })
        if($matchesFound.Count -eq 1){$matchesFound[0]}
    }
    Invoke-DriverBroker $verb '' $button $expected $child
}
function Check-ActiveInf($device){
    $name=$device.Instance+' '+[char]0x2014+' Active INF '+$device.Active.Inf
    $null=Wait-LabUi $name {Find-LabUiControl $main ([ControlType]::Text) $name}
    Write-Lab "UI $Step $name"
}
$key=[Microsoft.Win32.Registry]::CurrentUser.CreateSubKey('Software\WindowsSetupManager\UI')
try{$key.SetValue('Language','en')}finally{$key.Dispose()}
$failed=$false
if($liveUac){
    # Use a split-token account. Keep the elevated test observer outside the app.
    $start=@'
$ErrorActionPreference='Stop'
if(([Security.Principal.WindowsPrincipal][Security.Principal.WindowsIdentity]::GetCurrent()).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)){exit 9}
$key=[Microsoft.Win32.Registry]::CurrentUser.CreateSubKey('Software\WindowsSetupManager\UI')
$key.SetValue('Language','en')
$key.Dispose()
$exe=Join-Path $env:ProgramFiles 'Windows Setup Manager\WindowsSetupManager.exe'
Start-Process -FilePath $exe -Wait
'@
    $launcher=Start-Process powershell.exe -Credential $credential -LoadUserProfile -WorkingDirectory $root -WindowStyle Hidden -PassThru -ArgumentList ('-NoProfile -Command "'+$start+'"')
    $session=$launcher.SessionId
    $proc=$null
    for($i=0;$i -lt 90 -and !$proc;$i++){
        Start-Sleep -Milliseconds 500
        $proc=Get-Process WindowsSetupManager -ErrorAction SilentlyContinue | Where-Object { $_.Path -ieq $app -and $_.SessionId -eq $session }
    }
    if(!$proc){throw "Could not launch a non-elevated client. Exit $($launcher.ExitCode)"}
    Write-Lab "UAC STANDARD $Step"
}else{$proc=Start-Process -FilePath $app -PassThru}
try{
    $handle=Wait-LabUi 'Winluma startup' {
        $proc.Refresh()
        if($proc.MainWindowHandle -ne [IntPtr]::Zero){$proc.MainWindowHandle}
    }
    $main=[AutomationElement]::FromHandle($handle)
    Invoke-LabUiButton 'Drivers'
    Write-Lab "UI $Step opened Drivers"
    if($Step -eq 'Download'){
        Invoke-LabUiButton 'Search'
        $null=Wait-LabUi 'official ISO offer' {Find-LabUiControl $main ([ControlType]::Button) 'Download and verify'} 420
        Invoke-LabUiButton 'Download and verify'
        $license=Read-Preview 'License and download' @('https://fedorapeople.org/','virtio-win-0.1.302.iso','19.7 MiB','2e1347cc075ef1509394593e1b48b5e011dfe4dd4b1dede782f66eac6801c129')
        Invoke-LabUiButton 'Accept terms and download' $license
        Start-Sleep -Seconds 3
        $null=Wait-LabUi 'download and signed INF verification' {
            $item=Find-LabUiControl $main ([ControlType]::Button) 'Stage INF in Driver Store'
            if($item -and $item.Current.IsEnabled){return $item}
            if($main.Current.IsEnabled -and (Find-LabUiControl $main ([ControlType]::Button) 'Download and verify')){
                $texts=$main.FindAll([TreeScope]::Descendants,[PropertyCondition]::new([AutomationElement]::ControlTypeProperty,[ControlType]::Text))
                $names=@($texts | ForEach-Object {$_.Current.Name})
                throw ("Download did not produce a candidate. "+(($names | Select-Object -Last 16) -join " "))
            }
        } 800
        Invoke-LabUiButton 'Stage INF in Driver Store'
        $title='Stage package in Driver Store'
        $dialog=Read-Preview $title @('netkvm.inf','Red Hat, Inc.','100.103.104.30200',$newHash)
        $detail=(Find-LabUiControl $dialog ([ControlType]::Edit) $null).GetCurrentPattern([ValuePattern]::Pattern).Current.Value
        $target=@($devices | Where-Object {$detail.Contains($_)})
        if($target.Count -ne 1){throw 'Ambiguous staging target'}
        Confirm-UiPlan $dialog 'Stage in Driver Store' 'stage-vendor' 'Yes' @('VirtIO / Net',$target[0],'netkvm.inf','no binding')
        if($Decline){return}
        Close-LabUiReport $title 'Package verified in Driver Store'
        Write-Lab 'UI PASS live download, verification and stage'
    }elseif($Step -eq 'Install'){
        Invoke-LabUiButton 'Search'
        $null=Wait-LabUi 'search complete with eligible driver' {
            Find-LabUiControl $main ([ControlType]::Button) 'Select for installation'
        } 360
        Invoke-LabUiButton 'Select for installation'
        $null=Wait-LabUi 'two checked devices' {Find-LabUiControl $main ([ControlType]::Text) 'Selected 2 / 20'}
        $title='Selected driver update plan'
        $start='Back up and install selected drivers'
        $expected=$devices+@($plan.Inf)+@($plan.CurrentInf)+@('Devices selected 2')
        Invoke-LabUiButton $start
        $dialog=Read-Preview $title $expected
        Invoke-LabUiButton 'Cancel' $dialog
        $null=Wait-LabUi 'preview dismissed' {$main.Current.IsEnabled}
        if(@([Wsm.DriverJournal]::Records()).Count){throw 'Cancel created a transaction'}
        foreach($id in $devices){
            $current=Get-CimInstance Win32_PnPSignedDriver | Where-Object DeviceID -EQ $id
            if(!$current -or $current.InfName -ine ($plan | Where-Object Instance -EQ $id).CurrentInf){throw "Cancel changed $id"}
        }
        Write-Lab 'UI PASS Search, selection, cancel and unchanged INF'
        Invoke-LabUiButton $start
        $dialog=Read-Preview $title $expected
        Confirm-UiPlan $dialog 'Start verification and update' 'batch-backup' 'Back up and update' ($devices+@($plan.Inf))
        if($Decline){return}
        $null=Read-Preview $title ($devices+@('Original packages','Active INF ','Backup '))
        Close-LabUiReport $title 'Original packages'
        Write-Lab 'UI PASS two-driver plan and result'
    }else{
        Invoke-LabUiButton 'Verify active INFs'
        if($Step -eq 'Rollback'){
            foreach($device in $installed.Devices){
                Check-ActiveInf $device
                $before=$baseline.Devices | Where-Object Instance -EQ $device.Instance
                $expected=@($device.Instance,$device.Active.Inf,$before.Active.Inf)
                $target='DriverRollback.'+([guid]$device.TransactionId).ToString('N')
                $button=Wait-LabUi $target {
                    $found=$main.FindFirst([TreeScope]::Descendants,[PropertyCondition]::new([AutomationElement]::AutomationIdProperty,$target))
                    if($found -and $found.Current.IsEnabled -and $found.Current.ControlType -eq [ControlType]::Button -and $found.Current.ProcessId -eq $proc.Id){$found}
                }
                Write-Lab "UI Rollback matched $target"
                $button.GetCurrentPattern([InvokePattern]::Pattern).Invoke()
                $dialog=Read-Preview 'Driver rollback' $expected
                Confirm-UiPlan $dialog 'Restore original driver' 'rollback' 'Yes' $expected
                if($Decline){return}
                Close-LabUiReport 'Driver rollback' 'Check the driver transaction report'
            }
        }else{
            foreach($device in $restored.Devices){Check-ActiveInf $device}
            $null=Wait-LabUi 'restoration after restart' {
                Find-LabUiControl $main ([ControlType]::Text) 'Original INF verified after restart; PnP healthy.'
            }
            if(@([Wsm.DriverJournal]::Records() | Where-Object Status -EQ 'RolledBackAfterRestart').Count -ne 2){throw 'Incomplete UI recovery'}
        }
    }
}catch{
    $failed=$true
    if($liveUac -and $main){
        try{
            $visible=$main.FindAll([TreeScope]::Descendants,[PropertyCondition]::new([AutomationElement]::IsOffscreenProperty,$false))
            Write-Lab ('UI STATE '+(($visible | ForEach-Object {$_.Current.Name} | Where-Object {$_} | Select-Object -First 55) -join ' | '))
        }catch{}
    }
    if($Step -eq 'Rollback'){
        $buttons=$main.FindAll([TreeScope]::Descendants,[PropertyCondition]::new([AutomationElement]::ControlTypeProperty,[ControlType]::Button))
        foreach($b in $buttons){if($b.Current.Name -like 'Roll back*'){Write-Lab "BUTTON $($b.Current.AutomationId) enabled=$($b.Current.IsEnabled) $($b.Current.Name)"}}
    }
    Write-Lab ("UI ERROR "+$_.Exception.GetBaseException().Message+' '+$_.ScriptStackTrace)
    throw
}finally{
    if(!$proc.HasExited){
        $null=$proc.CloseMainWindow()
        if(!$proc.WaitForExit(15000) -and !$failed){throw 'UI did not close'}
    }
}
