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
    $toggle=$choice.GetCurrentPattern([Windows.Automation.TogglePattern]::Pattern)
    if($toggle.Current.ToggleState -ne 'Off'){throw 'Silent not opt-in'}
    $toggle.Toggle()
    if($toggle.Current.ToggleState -ne 'On'){throw 'Silent not selected'}
    Invoke-LabUiButton $action $preview
    $report=Wait-LabUi "report $id $action" {
        $popup=[LabUiProbe]::GetLastActivePopup($handle)
        if($popup -eq $handle -or $popup -eq [IntPtr]::Zero){return}
        $w=[Windows.Automation.AutomationElement]::FromHandle($popup)
        if($w.Current.Name -ne $action -or $w.Current.ProcessId -ne $proc.Id){return}
        $edit=Find-LabUiControl $w ([Windows.Automation.ControlType]::Edit) $null
        if(!$edit){return}
        $value=$edit.GetCurrentPattern([Windows.Automation.ValuePattern]::Pattern).Current.Value
        if($value.StartsWith($id+' ')){$value}
    } 700
    Write-Lab "RESULT $id $action $report"
    Close-LabUiReport $action $id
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
        if(Test-Path "$PSScriptRoot\office.msi"){
            Assert-Package "$PSScriptRoot\office.msi" '0E6918C273EABBDBBD800EE0DACBBF130A14C13C2E4CEC861B06DD59E015BF94'
            $msi=Start-Process msiexec.exe -ArgumentList "/i $PSScriptRoot\office.msi /qn /norestart" -Wait -PassThru
            $old=Version-Of $id
            if($old){
                if(!(Invoke-Ui Upgrade)){throw 'Upgrade failed'}
                $current=Version-Of $id
                Write-Lab "CHANGE $id $old -> $current"
                if(!$current -or $old -eq $current){throw 'Missing version change'}
                Remove-TestApp
            }
        }
        if(!(Invoke-Ui Install)){throw 'Install failed'}
        $latestApp=Version-Of $id
        if(!$latestApp){throw 'Missing after installation'}
        Write-Lab "INSTALLED $id $latestApp"
        if($current -and $latestApp -eq $current){
            Remove-TestApp
            Write-Lab "COMPLETE $id"
            continue
        }
        if($versions.Count -lt 2){
            $null=Invoke-Ui Upgrade
            Remove-TestApp
            throw 'No older version in catalog'
        }
        Remove-TestApp
        $before=$null
        foreach($version in ($versions | Select-Object -Skip 1 -First 3)){
            & $client install --id $id --exact --version $version --source winget --silent --disable-interactivity | Out-Null
            Write-Lab "BASELINE $id $version code=$LASTEXITCODE"
            $before=Version-Of $id
            if($before){break}
        }
        if(!$before){throw 'Older version installation failed'}
        $success=Invoke-Ui Upgrade
        $after=Version-Of $id
        Write-Lab "CHANGE $id $before -> $after expected $latestApp"
        if($after){Remove-TestApp}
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
