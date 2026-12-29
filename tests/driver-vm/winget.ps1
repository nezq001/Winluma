$ErrorActionPreference='Stop'
Confirm-LabGuest
$base='C:\Winluma-WinGet'
$exe="$env:ProgramFiles\7-Zip\7z.exe"
$key7='HKLM:\Software\Microsoft\Windows\CurrentVersion\Uninstall\7-Zip'
function Assert-Removed {
    if((Test-Path $exe) -or (Test-Path $key7)){throw 'Unexpected 7-Zip installation'}
}
Assert-Removed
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
Add-Type -AssemblyName UIAutomationClient,UIAutomationTypes
$buttons=[Windows.Automation.PropertyCondition]::new([Windows.Automation.AutomationElement]::ControlTypeProperty,[Windows.Automation.ControlType]::Button)
function Invoke-Queue($op){
    Write-Lab "Winluma starting $op"
    $job=Start-Job -ArgumentList $portable,$op -ScriptBlock {
        param($path,$operation)
        $ErrorActionPreference='Stop'
        $null=[Reflection.Assembly]::LoadFrom($path)
        [Wsm.SoftwareEngine]::Run([string[]]@('7zip.7zip'),$operation,$true)
    }
    $timer=[Diagnostics.Stopwatch]::StartNew()
    while($job.State -eq 'Running' -and $timer.Elapsed.TotalSeconds -lt 240){
        Start-Sleep -Milliseconds 700
        foreach($p in Get-Process | Where-Object {$_.MainWindowTitle -match '^7-Zip .* (Uninstall|Setup)$'}){
            try {
                $window=[Windows.Automation.AutomationElement]::FromHandle($p.MainWindowHandle)
                foreach($b in $window.FindAll([Windows.Automation.TreeScope]::Descendants,$buttons)){
                    $label=$b.Current.Name.Replace('&','')
                    if($b.Current.IsEnabled -and ($label -eq 'Close' -or ($label -eq 'Install' -and $op -ne 'uninstall') -or ($label -eq 'Uninstall' -and $op -eq 'uninstall'))){
                        Write-Lab "$($p.MainWindowTitle) $label"
                        $b.GetCurrentPattern([Windows.Automation.InvokePattern]::Pattern).Invoke()
                        break
                    }
                }
            }catch [Windows.Automation.ElementNotAvailableException]{}
        }
    }
    if($job.State -eq 'Running'){throw "Timed out $op"}
    $result=Receive-Job $job -ErrorAction Stop
    Write-Lab "$op $result"
    if("$result" -notmatch 'WinGet exit code: 0x00000000'){throw "Failed $op"}
}
function Read-Version {
    $appVersion=[version](Get-ItemProperty $key7).DisplayVersion
    $disk=(Get-Item $exe).VersionInfo
    Write-Lab "7-Zip registry=$appVersion file=$($disk.FileVersion)"
    if($disk.FileMajorPart -ne $appVersion.Major -or $disk.FileMinorPart -ne $appVersion.Minor){throw '7-Zip version mismatch'}
    & $exe i | Out-Null
    if($LASTEXITCODE){throw '7-Zip failed to run'}
    return $appVersion
}
try{
    Invoke-Queue install
    $latest7=Read-Version
    Invoke-Queue uninstall
    Assert-Removed
    Write-Lab 'Removed initial installation. Preparing older version for upgrade.'
    & $client install --id 7zip.7zip --exact --source winget --version 26.04 --silent --disable-interactivity | Out-Null
    if($LASTEXITCODE){throw "Baseline failed $LASTEXITCODE"}
    $before=Read-Version
    Invoke-Queue upgrade
    $after=Read-Version
    if($after -le $before -or $after -ne $latest7){throw 'Upgrade did not reach latest version'}
    Invoke-Queue uninstall
    Assert-Removed
    Write-Lab "WINLUMA-LAB PASS WINGET $before to $after removed"
} catch {
    Write-Lab "ERROR $_ $($_.ScriptStackTrace)"
    Get-Process | Where-Object MainWindowTitle | ForEach-Object {Write-Lab "Window $($_.MainWindowTitle)"}
    Get-ChildItem "$env:LOCALAPPDATA\Packages\Microsoft.DesktopAppInstaller_8wekyb3d8bbwe\LocalState\DiagOutputDir\*.log" | Sort-Object LastWriteTime -Descending | Select-Object -First 2 | ForEach-Object {
        Get-Content $_.FullName | Select-String 'error|failed|0x8|no applicable' | Select-Object -Last 5 | ForEach-Object {Write-Lab (($_.Line -split 'https?://')[0])}
    }
    throw
}
