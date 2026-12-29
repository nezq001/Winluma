$ErrorActionPreference='Stop'
Confirm-LabGuest
$base='C:\Winluma-WinGet'
$exe="$env:ProgramFiles\7-Zip\7z.exe"
function Get-Registration {
    Get-ItemProperty 'HKLM:\Software\Microsoft\Windows\CurrentVersion\Uninstall\*' | Where-Object {$_.DisplayName -like '7-Zip *'}
}
function Assert-Removed {
    if((Test-Path $exe) -or (Get-Registration)){throw 'Unexpected 7-Zip installation'}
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
function Invoke-Queue($op,$expected='WinGet exit code: 0x00000000'){
    Write-Lab "Winluma starting $op"
    $resultFile="$base\$op.txt"
    if(Test-Path $resultFile){throw "Duplicate lab output $op"}
    @'
param($path,$operation,$outFile)
$ErrorActionPreference='Stop'
$null=[Reflection.Assembly]::LoadFrom($path)
$result=[Wsm.SoftwareEngine]::Run([string[]]@('7zip.7zip'),$operation,$true)
[IO.File]::WriteAllText($outFile,$result)
'@ | Set-Content "$base\run.ps1" -Encoding ASCII
    $job=Start-Process powershell.exe -ArgumentList "-NoProfile -ExecutionPolicy RemoteSigned -File $base\run.ps1 $portable $op $resultFile" -WindowStyle Hidden -RedirectStandardOutput "$base\output.log" -RedirectStandardError "$base\error.log" -PassThru
    $timer=[Diagnostics.Stopwatch]::StartNew()
    $last=''
    while(!$job.HasExited -and $timer.Elapsed.TotalSeconds -lt 180){
        Start-Sleep -Milliseconds 900
        foreach($w in [Windows.Automation.AutomationElement]::RootElement.FindAll([Windows.Automation.TreeScope]::Children,[Windows.Automation.Condition]::TrueCondition)){
            try{
                $title=$w.Current.Name
                if($title -notmatch '^7-Zip\b|^Windows Installer$'){continue}
                $choices=$w.FindAll([Windows.Automation.TreeScope]::Descendants,$buttons)
                $labels=($choices | ForEach-Object {$_.Current.Name}) -join ','
                if("$title $labels" -ne $last){$last="$title $labels";Write-Lab $last}
                if($title -eq 'Windows Installer' -and ($op -ne 'uninstall' -or (Get-Process -Id $w.Current.ProcessId).Name -ne 'msiexec')){continue}
                foreach($b in $choices){
                    $label=$b.Current.Name.Replace('&','').Trim()
                    if($b.Current.AutomationId -eq "Close" -or !$b.Current.IsEnabled -or $b.Current.IsOffscreen){continue}
                    if(($label -match '^(Finish|Close) -or ($op -ne 'uninstall' -and $label -match '^(Next\s*>?|Install|Upgrade)$') -or ($op -eq 'uninstall' -and $label -match '^(Yes|Remove|Uninstall)$')){
                        Write-Lab "Click $title $label"
                        $b.GetCurrentPattern([Windows.Automation.InvokePattern]::Pattern).Invoke()
                        break
                    }
                }
            }catch [Windows.Automation.ElementNotAvailableException]{}
        }
    }
    if(!$job.HasExited){throw "Timed out $op"}
    if($job.ExitCode){throw (Get-Content "$base\error.log" -Raw)}
    $result=[IO.File]::ReadAllText($resultFile)
    Move-Item $resultFile "$base\$op-$([guid]::NewGuid()).txt"
    Write-Lab "$op $result"
    if("$result" -ne "7zip.7zip   $([char]0x2022)   $expected"){throw "Failed $op"}
}
function Read-Version {
    $appVersion=[version](Get-Registration).DisplayVersion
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
    Invoke-Queue install 'Already installed'
    if((Read-Version) -ne $before){throw 'Install upgraded an existing app'}
    Invoke-Queue upgrade
    $after=Read-Version
    if($after -le $before -or $after -ne $latest7){throw 'Upgrade did not reach latest version'}
    Invoke-Queue upgrade 'No applicable update'
    if((Read-Version) -ne $after){throw 'Unexpected version change'}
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
 -and $b.Current.AutomationId -match '^\d+ -or ($op -ne 'uninstall' -and $label -match '^(Next\s*>?|Install|Upgrade)$') -or ($op -eq 'uninstall' -and $label -match '^(Yes|Remove|Uninstall)$')){
                        Write-Lab "Click $title $label"
                        $b.GetCurrentPattern([Windows.Automation.InvokePattern]::Pattern).Invoke()
                        break
                    }
                }
            }catch [Windows.Automation.ElementNotAvailableException]{}
        }
    }
    if(!$job.HasExited){throw "Timed out $op"}
    if($job.ExitCode){throw (Get-Content "$base\error.log" -Raw)}
    $result=[IO.File]::ReadAllText($resultFile)
    Move-Item $resultFile "$base\$op-$([guid]::NewGuid()).txt"
    Write-Lab "$op $result"
    if("$result" -ne "7zip.7zip   $([char]0x2022)   $expected"){throw "Failed $op"}
}
function Read-Version {
    $appVersion=[version](Get-Registration).DisplayVersion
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
    Invoke-Queue install 'Already installed'
    if((Read-Version) -ne $before){throw 'Install upgraded an existing app'}
    Invoke-Queue upgrade
    $after=Read-Version
    if($after -le $before -or $after -ne $latest7){throw 'Upgrade did not reach latest version'}
    Invoke-Queue upgrade 'No applicable update'
    if((Read-Version) -ne $after){throw 'Unexpected version change'}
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
) -or ($op -ne 'uninstall' -and $label -match '^(Next\s*>?|Install|Upgrade)$') -or ($op -eq 'uninstall' -and $label -match '^(Yes|Remove|Uninstall)$')){
                        Write-Lab "Click $title $label"
                        $b.GetCurrentPattern([Windows.Automation.InvokePattern]::Pattern).Invoke()
                        break
                    }
                }
            }catch [Windows.Automation.ElementNotAvailableException]{}
        }
    }
    if(!$job.HasExited){throw "Timed out $op"}
    if($job.ExitCode){throw (Get-Content "$base\error.log" -Raw)}
    $result=[IO.File]::ReadAllText($resultFile)
    Move-Item $resultFile "$base\$op-$([guid]::NewGuid()).txt"
    Write-Lab "$op $result"
    if("$result" -ne "7zip.7zip   $([char]0x2022)   $expected"){throw "Failed $op"}
}
function Read-Version {
    $appVersion=[version](Get-Registration).DisplayVersion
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
    Invoke-Queue install 'Already installed'
    if((Read-Version) -ne $before){throw 'Install upgraded an existing app'}
    Invoke-Queue upgrade
    $after=Read-Version
    if($after -le $before -or $after -ne $latest7){throw 'Upgrade did not reach latest version'}
    Invoke-Queue upgrade 'No applicable update'
    if((Read-Version) -ne $after){throw 'Unexpected version change'}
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
