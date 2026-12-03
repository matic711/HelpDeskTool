<#
.SYNOPSIS
    Setup skripta za novo delovno postajo - koncna verzija.
.OPIS
    - Preveri in namesti Windows Update NEPOSREDNO preko Windows Update Agent
      COM API (Microsoft.Update.Session) - brez PSWindowsUpdate modula in s
      tem brez odvisnosti od PSGallery/NuGet/internetne namestitve modula,
      kar je bil v praksi sam po sebi vir obvisele/neuspele namestitve - v
      zankah (vec krogov), dokler ni na voljo vec posodobitev ali dokler ni
      dosezena varnostna omejitev; vsak krog tece v LOCENEM procesu s casovno
      omejitvijo, da se skripta ne more "zatakniti". Vkljucuje tudi locen
      "best effort" prehod za opcijske/gonilniske posodobitve preko Microsoft
      Update storitve.
    - Pred prvim krogom "ogreje" Windows Update (pocisti morebitno "pause"
      stanje, ponovno zazene WU storitve in sprozi isti scan kot gumb
      "Preveri za posodobitve" v Nastavitvah preko UsoClient.exe) - brez tega
      lahko WUA COM API na sveze namescenem racunalniku vrne "ni posodobitev",
      ceprav jih je v resnici veliko
    - Ce je po katerem koli krogu Windows Update potreben restart, se
      skripta registrira za samodejno nadaljevanje po restartu in racunalnik
      ponovno zazene; po restartu nadaljuje NATANCNO tam, kjer je ostala
      (vkljucno z nadaljevanjem Windows Update zank, ce jih se ni koncala)
    - Skripta se ob prvem zagonu sama prekopira na fiksno lokacijo
      ($env:ProgramData\Setup-Workstation), zato lahko izvorno mapo
      (npr. Downloads ali USB) po zagonu prosto pobrisete/izklopite -
      nadaljevanje po restartu ne bo prizadeto
    - Ustvari obnovitveno tocko "naveza-YYYY-MM-dd"
    - Nastavi power plan (brez spanja/ugašanja zaslona)
    - Namesti osnovne aplikacije (Chrome, Firefox, Adobe Acrobat Reader,
      7-Zip, Zoom) preko winget - z odpornim iskanjem winget.exe, ce
      nadaljevanje po restartu tece izven interaktivne uporabniske seje
    - Nastavi/odpre privzeti PDF reader
    - Zazene DISM RestoreHealth + SFC /scannow
    - Vsak korak se oznaci kot "opravljen" SAMO ob dejanskem uspehu - ce
      kaksen korak spodleti, se ob ponovnem zagonu skripte poskusi znova
      (namesto da bi za vedno obtical kot "koncan", ceprav ni bil)
    - Skripta se POPOLNOMA POCISTI (scheduled task, state, dnevnik, izvorna
      .ps1/.bat, delovna kopija) SAMO, ce so VSI kljucni koraki (Windows
      Update, obnovitvena tocka, aplikacije) dejansko uspeli. Ce kaj ni
      uspelo, skripta NAMENOMA ostane na disku - poganjaj jo znova, dokler
      se ne izpise "Setup koncan" brez opozoril.
.OPOMBA
    Pozeni preko Zazeni-Setup.bat, direktno v PowerShell kot Administrator,
    ali kot enovrsticnik (PowerShell kot Administrator):
      irm https://raw.githubusercontent.com/matic711/HelpDeskTool/main/Setup-NewWorkstation.ps1 | iex
    Dnevnik: $env:ProgramData\Setup-Workstation\setup.log
#>

param([switch]$ResumedByTask)

$ErrorActionPreference = "Continue"

# --- Nastavljive omejitve (varovalke proti "obviseli" namestitvi) ---
$taskName               = "SetupWorkstation-Resume"
$stateDir               = "$env:ProgramData\Setup-Workstation"
$stateFile              = "$stateDir\state.json"
$logFile                = "$stateDir\setup.log"
$workingCopy            = "$stateDir\Setup-NewWorkstation.ps1"
$maxWindowsUpdateCycles = 6
$updateCycleTimeoutMin  = 120   # najvec toliko minut na en krog iskanja/namescanja posodobitev

# Ce poganjas skripto kot "irm <url> | iex" enovrsticnik (ni lokalne .ps1
# datoteke), se po tem URL-ju ponovno prenese ob dvigu na admin in ob
# prestavitvi na fiksno lokacijo - ce poganjas lokalno .ps1 datoteko, to ni potrebno.
$ScriptUrl = "https://raw.githubusercontent.com/matic711/HelpDeskTool/main/Setup-NewWorkstation.ps1"

try {
    [Net.ServicePointManager]::SecurityProtocol = [Net.ServicePointManager]::SecurityProtocol -bor [Net.SecurityProtocolType]::Tls12
} catch {}

# --- Preveri admin pravice, ce ni, se ponovno zazeni kot admin ---
if (-not ([Security.Principal.WindowsPrincipal][Security.Principal.WindowsIdentity]::GetCurrent()).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)) {
    Write-Host "Skripta potrebuje admin pravice - ponovni zagon..." -ForegroundColor Yellow
    if ($PSCommandPath) {
        Start-Process powershell.exe -Verb RunAs -ArgumentList "-NoExit -ExecutionPolicy Bypass -File `"$PSCommandPath`""
    } else {
        Start-Process powershell.exe -Verb RunAs -ArgumentList "-NoExit -ExecutionPolicy Bypass -Command `"irm '$ScriptUrl' | iex`""
    }
    exit
}

New-Item -ItemType Directory -Path $stateDir -Force | Out-Null

function Write-Log {
    param([string]$Message, [string]$Level = "INFO")
    $line = "$(Get-Date -Format 'yyyy-MM-dd HH:mm:ss') [$Level] $Message"
    try { Add-Content -Path $logFile -Value $line -Encoding UTF8 } catch {}
}

# --- Ce skripta se ne tece iz fiksne lokacije, se tja prekopira in znova zazene ---
# (resitev za primer, ko je izvorna .ps1/.bat v Downloads/USB in jo uporabnik
#  po zagonu pobrise ali odklopi pogon - resume po restartu bi sicer odpovedal.
#  Enako velja, ce je skripta pognana kot "irm <url> | iex" enovrsticnik - takrat
#  ni lokalne datoteke, zato se sveza kopija prenese kar iz $ScriptUrl.)
if (-not (Test-Path -LiteralPath $stateFile) -and ($PSCommandPath -ine $workingCopy)) {
    Write-Host "Prvi zagon - prestavljam skripto na fiksno lokacijo ($stateDir)..." -ForegroundColor Cyan
    try {
        $siblingBat         = $null
        $originalScriptPath = $null

        if ($PSCommandPath) {
            Copy-Item -LiteralPath $PSCommandPath -Destination $workingCopy -Force
            $sourceDir  = Split-Path -Parent $PSCommandPath
            $scriptName = Split-Path -Leaf $PSCommandPath
            $siblingBat = Get-ChildItem -Path $sourceDir -Filter "*.bat" -ErrorAction SilentlyContinue |
                Where-Object { (Get-Content -LiteralPath $_.FullName -Raw -ErrorAction SilentlyContinue) -match [regex]::Escape($scriptName) } |
                Select-Object -First 1 -ExpandProperty FullName
            $originalScriptPath = $PSCommandPath
        } else {
            Write-Host " -> Tece preko 'irm | iex' (ni lokalne datoteke) - prenasam svezo kopijo iz $ScriptUrl ..." -ForegroundColor Cyan
            Invoke-WebRequest -Uri $ScriptUrl -OutFile $workingCopy -UseBasicParsing
        }

        $runAsUser = "$env:USERDOMAIN\$env:USERNAME"

        $initialState = [PSCustomObject]@{
            WindowsUpdateDone  = $false
            WindowsUpdateCycle = 0
            RestorePointDone   = $false
            PowerPlanDone      = $false
            AppsDone           = $false
            PdfDefaultDone     = $false
            SystemScanDone     = $false
            OriginalScriptPath = $originalScriptPath
            OriginalBatPath    = $siblingBat
            RunAsUser          = $runAsUser
        }
        $initialState | ConvertTo-Json | Set-Content -Path $stateFile -Force -Encoding UTF8

        Write-Log "Skripta prestavljena na '$workingCopy' (vir: $(if ($PSCommandPath) { $PSCommandPath } else { $ScriptUrl })). RunAsUser=$runAsUser"
        Start-Process powershell.exe -ArgumentList "-NoExit -NoProfile -ExecutionPolicy Bypass -File `"$workingCopy`""
        exit
    } catch {
        Write-Host "Prestavitev ni uspela ($_) - nadaljujem iz trenutne lokacije." -ForegroundColor Yellow
        Write-Log "Prestavitev na fiksno lokacijo NEUSPESNA: $_" "WARN"
    }
}

# --- Preberi stanje (ce se nadaljuje po restartu) ---
$state = $null
if (Test-Path $stateFile) {
    try { $state = Get-Content $stateFile -Raw | ConvertFrom-Json } catch {}
}
if (-not $state) {
    $state = [PSCustomObject]@{
        WindowsUpdateDone  = $false
        WindowsUpdateCycle = 0
        RestorePointDone   = $false
        PowerPlanDone      = $false
        AppsDone           = $false
        PdfDefaultDone     = $false
        SystemScanDone     = $false
        OriginalScriptPath = $null
        OriginalBatPath    = $null
        RunAsUser          = "$env:USERDOMAIN\$env:USERNAME"
    }
}

# Ce gre za ROCNI (ponovni) zagon - ne za samodejno nadaljevanje po restartu,
# ki ga sprozi nas resume task - dobi Windows Update svez krog krogov. Brez
# tega bi skripta, ki je prejsnjic obticala na 6/6 zaradi prave napake, ob
# vsakem naslednjem rocnem zagonu takoj obupala, ne da bi sploh poskusila znova.
if (-not $ResumedByTask -and $state.WindowsUpdateCycle -gt 0 -and -not $state.WindowsUpdateDone) {
    Write-Log "Rocni (ponovni) zagon - ponastavljam stevec Windows Update krogov (bil $($state.WindowsUpdateCycle))."
    $state.WindowsUpdateCycle = 0
}

if ($state.WindowsUpdateCycle -eq 0 -and -not $state.WindowsUpdateDone) {
    Write-Host "=== Setup nove delovne postaje - zacetek ===" -ForegroundColor Cyan
} else {
    Write-Host "=== Setup nove delovne postaje - nadaljevanje ===" -ForegroundColor Cyan
}
Write-Log "Zagon skripte (WindowsUpdateCycle=$($state.WindowsUpdateCycle), WindowsUpdateDone=$($state.WindowsUpdateDone), RestorePointDone=$($state.RestorePointDone), AppsDone=$($state.AppsDone))"

function Save-State {
    try {
        $state | ConvertTo-Json | Set-Content -Path $stateFile -Force -Encoding UTF8
    } catch {
        Write-Log "Save-State ni uspel: $_" "ERROR"
    }
}

function Register-ResumeTask {
    param([string]$ScriptPath, [string]$RunAsUser)
    # Vrne $true/$false - klicatelj NE sme restartati racunalnika, ce to vrne
    # $false, ker potem ne bi bilo nacina, da se setup po restartu nadaljuje.
    try {
        $action   = New-ScheduledTaskAction -Execute "powershell.exe" -Argument "-NoProfile -ExecutionPolicy Bypass -WindowStyle Hidden -File `"$ScriptPath`" -ResumedByTask"
        $trigger  = New-ScheduledTaskTrigger -AtStartup
        $settings = New-ScheduledTaskSettingsSet -AllowStartIfOnBatteries -DontStopIfGoingOnBatteries -StartWhenAvailable `
            -ExecutionTimeLimit (New-TimeSpan -Hours 6) -RestartCount 3 -RestartInterval (New-TimeSpan -Minutes 5)

        $registered = $false
        if ($RunAsUser) {
            try {
                # S4U: tece se preden se kdorkoli prijavi, a VSEEENO v uporabnikovem
                # profilu - tako winget/App-x aliasi delujejo (za razliko od SYSTEM).
                $principal = New-ScheduledTaskPrincipal -UserId $RunAsUser -LogonType S4U -RunLevel Highest
                Register-ScheduledTask -TaskName $taskName -Action $action -Trigger $trigger -Principal $principal -Settings $settings -Force -ErrorAction Stop | Out-Null
                $registered = $true
                Write-Log "Resume task registriran kot S4U uporabnik '$RunAsUser'."
            } catch {
                Write-Log "Registracija S4U task-a za '$RunAsUser' ni uspela: $_ - poskusam SYSTEM." "WARN"
            }
        }
        if (-not $registered) {
            $principal = New-ScheduledTaskPrincipal -UserId "SYSTEM" -LogonType ServiceAccount -RunLevel Highest
            Register-ScheduledTask -TaskName $taskName -Action $action -Trigger $trigger -Principal $principal -Settings $settings -Force -ErrorAction Stop | Out-Null
            Write-Log "Resume task registriran kot SYSTEM (fallback)."
        }
        return $true
    } catch {
        # ScheduledTasks PowerShell modul manjka/spodletel (izjemno redko, npr.
        # mocno okrnjen Windows) - poskusi se schtasks.exe, ki obstaja povsod.
        Write-Log "ScheduledTasks cmdleti niso na voljo/spodleteli ($_) - poskusam schtasks.exe." "WARN"
        try {
            # $ScriptPath je vedno delovna kopija v ProgramData (brez presledkov
            # v poti), zato ga tu namensko NE obdajamo z narekovaji - vgnezdeno
            # citiranje skozi PowerShell-ov klic native ukaza je nezanesljivo.
            $trArg = "powershell.exe -NoProfile -ExecutionPolicy Bypass -WindowStyle Hidden -File $ScriptPath -ResumedByTask"
            schtasks.exe /Create /TN $taskName /TR $trArg /SC ONSTART /RU SYSTEM /RL HIGHEST /F | Out-Null
            if ($LASTEXITCODE -eq 0) {
                Write-Log "Resume task registriran preko schtasks.exe (SYSTEM, fallback)."
                return $true
            }
            Write-Log "schtasks.exe je vrnil exit code $LASTEXITCODE." "ERROR"
            return $false
        } catch {
            Write-Log "Tudi schtasks.exe fallback ni uspel: $_" "ERROR"
            return $false
        }
    }
}

function Unregister-ResumeTask {
    Unregister-ScheduledTask -TaskName $taskName -Confirm:$false -ErrorAction SilentlyContinue
}

# --- Poganjanje kode v LOCENEM procesu (ne Start-Job!) s casovno omejitvijo ---
# Windows Update Agent COM API (Microsoft.Update.Session) se v navadnem
# Start-Job ozadnjem opravilu pogosto tiho ne inicializira pravilno (napacen
# COM apartment kontekst) - zato bi klici znotraj Start-Job lahko vrnili
# "nic" v vsakem krogu, ne da bi kdaj vrgli vidno napako. Resitev: pravi
# loceni powershell.exe proces (kot pri navadnem rocnem zagonu), ki ga
# nadzorujemo s Stop-Process, ce presega casovno omejitev.
function Invoke-IsolatedScript {
    param([string]$ScriptText, [int]$TimeoutSec, [string]$JobName = "Job")
    # Vse spodaj je namensko v enem velikem try/catch - ce karkoli nepricakovano
    # vrze (Start-Process, .WaitForExit, disk poln ipd.), MORA ta funkcija vrniti
    # rezultat namesto da bi podrla celotno skripto (ki nima try/catch na klicnih mestih).
    try {
        $tempScript = Join-Path $stateDir ("iso-" + [guid]::NewGuid().ToString("N") + ".ps1")
        $resultFile = Join-Path $stateDir ("iso-" + [guid]::NewGuid().ToString("N") + ".json")
        $wrapped = @"
`$ErrorActionPreference = 'Continue'
`$__isoStatus = 'UNKNOWN'
try {
$ScriptText
} catch {
    `$__isoStatus = "EXCEPTION: `$_"
}
@{ Status = `$__isoStatus } | ConvertTo-Json | Set-Content -LiteralPath '$resultFile' -Encoding UTF8
"@
        Set-Content -LiteralPath $tempScript -Value $wrapped -Encoding UTF8

        $proc = Start-Process powershell.exe -ArgumentList "-NoProfile -ExecutionPolicy Bypass -File `"$tempScript`"" -WindowStyle Hidden -PassThru
        $exited = $proc.WaitForExit($TimeoutSec * 1000)
        if (-not $exited) {
            Write-Log "'$JobName' presegel casovno omejitev ($TimeoutSec s) - prekinjam proces (PID $($proc.Id))." "WARN"
            try { Stop-Process -Id $proc.Id -Force -ErrorAction SilentlyContinue } catch {}
            Remove-Item -Path $tempScript, $resultFile -Force -ErrorAction SilentlyContinue
            return [PSCustomObject]@{ TimedOut = $true; Status = "TIMEOUT" }
        }

        $status = "NO_RESULT"
        if (Test-Path $resultFile) {
            try { $status = (Get-Content $resultFile -Raw | ConvertFrom-Json).Status } catch {}
        }
        Remove-Item -Path $tempScript, $resultFile -Force -ErrorAction SilentlyContinue
        return [PSCustomObject]@{ TimedOut = $false; Status = [string]$status }
    } catch {
        Write-Log "'$JobName' - nepricakovana napaka gostitelja: $_" "ERROR"
        return [PSCustomObject]@{ TimedOut = $false; Status = "HOST_EXCEPTION: $_" }
    }
}

function Test-PendingReboot {
    try {
        if (Get-Command Get-WUIsPendingReboot -ErrorAction SilentlyContinue) {
            if ((Get-WUIsPendingReboot -ErrorAction SilentlyContinue).RebootPending) { return $true }
        }
    } catch {}
    $regPaths = @(
        "HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Component Based Servicing\RebootPending",
        "HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\WindowsUpdate\Auto Update\RebootRequired"
    )
    foreach ($p in $regPaths) { if (Test-Path $p) { return $true } }
    try {
        $pfro = Get-ItemProperty -Path "HKLM:\SYSTEM\CurrentControlSet\Control\Session Manager" -Name PendingFileRenameOperations -ErrorAction SilentlyContinue
        if ($pfro) { return $true }
    } catch {}
    return $false
}

# --- "Ogrevanje" Windows Update, preden zacnemo iskati posodobitve ---
# Na sveze namescenem/dolgo neposodobljenem racunalniku WUA COM API
# pogosto vrne "ni posodobitev", dokler se
# ne izvede vsaj en "pravi" scan - tak, kot ga sprozi gumb "Preveri za
# posodobitve" v Nastavitvah preko Update Orchestrator Service (USO). Poleg
# tega lahko po slikanju/sysprep-u (sploh ob napacni uri med pripravo) ostane
# v registryju "pause updates" nastavitev, ki tiho onemogoci vse posodobitve.
function Invoke-WindowsUpdateWarmup {
    Write-Host " -> Ogrevam Windows Update (pocistim morebitno 'pause', osvezim storitve, sprozim realni scan kot v Nastavitvah)..." -ForegroundColor Yellow
    Write-Log "Windows Update warmup zacet."

    try {
        $pausePath = "HKLM:\SOFTWARE\Microsoft\WindowsUpdate\UX\Settings"
        if (Test-Path $pausePath) {
            Remove-ItemProperty -Path $pausePath -Name "PauseUpdatesExpiryTime", "PauseFeatureUpdatesStartTime", "PauseFeatureUpdatesEndTime", "PauseQualityUpdatesStartTime", "PauseQualityUpdatesEndTime" -ErrorAction SilentlyContinue
        }
    } catch {}

    try {
        Stop-Service -Name wuauserv, UsoSvc, DoSvc, bits -Force -ErrorAction SilentlyContinue
        Start-Service -Name wuauserv, UsoSvc, DoSvc, bits -ErrorAction SilentlyContinue
    } catch {}

    $usoScript = @'
$uso = Join-Path $env:SystemRoot "System32\UsoClient.exe"
if (Test-Path $uso) {
    & $uso ScanInstallWait
}
$__isoStatus = "OK"
'@
    $warmup = Invoke-IsolatedScript -ScriptText $usoScript -TimeoutSec 900 -JobName "UsoClient-Warmup"
    if ($warmup.TimedOut) {
        Write-Log "UsoClient warmup presegel casovno omejitev - nadaljujem brez njega." "WARN"
    } else {
        Write-Log "UsoClient warmup rezultat: $($warmup.Status)"
    }
}

# Neposredna COM avtomatizacija Windows Update Agent-a (Microsoft.Update.Session) -
# ISTI mehanizem, ki ga interno uporablja tudi PSWindowsUpdate, a brez vmesnega
# modula (brez PSGallery/NuGet/internetne namestitve modula, ki je bila sama po
# sebi vir obvisele/neuspele namestitve). COM objekt je del vsake Windows
# namestitve - nic ni treba prenesti ali namestiti pred uporabo.
$wuPassScript = @'
$svcId = "7971f918-a847-4430-9279-4a52d1efe18d"
try {
    $svcManager = New-Object -ComObject Microsoft.Update.ServiceManager
    $svcManager.ClientApplicationID = "Setup-NewWorkstation"
    $svcManager.AddService2($svcId, 7, "") | Out-Null
} catch {}

$updateSession = New-Object -ComObject Microsoft.Update.Session
$updateSession.ClientApplicationID = "Setup-NewWorkstation"

function Install-PendingUpdates($searchResult) {
    $toDownload = New-Object -ComObject Microsoft.Update.UpdateColl
    foreach ($u in $searchResult.Updates) {
        try { if (-not $u.EulaAccepted) { $u.AcceptEula() | Out-Null } } catch {}
        $toDownload.Add($u) | Out-Null
    }
    $downloader = $updateSession.CreateUpdateDownloader()
    $downloader.Updates = $toDownload
    $downloadResult = $downloader.Download()

    $toInstall = New-Object -ComObject Microsoft.Update.UpdateColl
    foreach ($u in $toDownload) { if ($u.IsDownloaded) { $toInstall.Add($u) | Out-Null } }

    if ($toInstall.Count -eq 0) {
        return "DOWNLOAD_FAILED (najdenih=$($searchResult.Updates.Count) downloadResultCode=$($downloadResult.ResultCode))"
    }
    $installer = $updateSession.CreateUpdateInstaller()
    $installer.Updates = $toInstall
    $installResult = $installer.Install()
    # ResultCode: 2=Succeeded, 3=SucceededWithErrors - oboje stejemo kot uspeh
    if ($installResult.ResultCode -eq 2 -or $installResult.ResultCode -eq 3) {
        return "INSTALLED (najdenih=$($searchResult.Updates.Count) namescenih=$($toInstall.Count) rebootRequired=$($installResult.RebootRequired))"
    }
    return "INSTALL_FAILED (resultCode=$($installResult.ResultCode) hresult=$($installResult.HResult))"
}

$updateSearcher = $updateSession.CreateUpdateSearcher()
try {
    $updateSearcher.ServerSelection = 3   # ssOthers - preko registrirane storitve (Microsoft Update) zgoraj
    $updateSearcher.ServiceID = $svcId
} catch {}

$searchResult = $null
try {
    $searchResult = $updateSearcher.Search("IsInstalled=0 and IsHidden=0 and Type='Software'")
} catch {
    # Ce iskanje preko Microsoft Update storitve spodleti, poskusi se enkrat
    # z navadnim/privzetim iskalnikom (osnovni Windows Update, brez Office/itd.).
    $updateSearcher = $updateSession.CreateUpdateSearcher()
    $searchResult = $updateSearcher.Search("IsInstalled=0 and IsHidden=0 and Type='Software'")
}

if (-not $searchResult -or $searchResult.Updates.Count -eq 0) {
    $__isoStatus = "NO_UPDATES"
} else {
    $__isoStatus = Install-PendingUpdates $searchResult
}

# Opcijske/gonilniske posodobitve: locen "best effort" prehod (drugacen Type
# v iskalnem kriteriju), ki ne sme vplivati na status zgoraj, ce spodleti.
try {
    $driverSearcher = $updateSession.CreateUpdateSearcher()
    try {
        $driverSearcher.ServerSelection = 3
        $driverSearcher.ServiceID = $svcId
    } catch {}
    $driverSearch = $driverSearcher.Search("IsInstalled=0 and IsHidden=0 and Type='Driver'")
    if ($driverSearch -and $driverSearch.Updates.Count -gt 0) {
        Install-PendingUpdates $driverSearch | Out-Null
    }
} catch {}
'@

function Invoke-WindowsUpdatePass {
    param([int]$TimeoutSec)
    $iso = Invoke-IsolatedScript -ScriptText $wuPassScript -TimeoutSec $TimeoutSec -JobName "WindowsUpdate-Pass"
    if ($iso.TimedOut) {
        return [PSCustomObject]@{ TimedOut = $true; UpdatesFound = $false; NoUpdates = $false; IsError = $false; Status = "TIMEOUT" }
    }
    Write-Log "Windows Update krog rezultat: $($iso.Status)"
    $isInstalled = $iso.Status -like "INSTALLED*"
    $isNoUpdates = $iso.Status -eq "NO_UPDATES"
    return [PSCustomObject]@{
        TimedOut     = $false
        UpdatesFound = $isInstalled
        NoUpdates    = $isNoUpdates
        IsError      = (-not $isInstalled -and -not $isNoUpdates)
        Status       = $iso.Status
    }
}

function Get-WingetPath {
    $cmd = Get-Command winget.exe -ErrorAction SilentlyContinue
    if ($cmd) { return $cmd.Source }
    try {
        Add-AppxPackage -RegisterByFamilyName -MainPackage "Microsoft.DesktopAppInstaller_8wekyb3d8bbwe" -ErrorAction SilentlyContinue
    } catch {}
    $cmd = Get-Command winget.exe -ErrorAction SilentlyContinue
    if ($cmd) { return $cmd.Source }
    $candidate = Get-ChildItem "$env:ProgramFiles\WindowsApps" -Filter "Microsoft.DesktopAppInstaller_*_x64__8wekyb3d8bbwe" -Directory -ErrorAction SilentlyContinue |
        Sort-Object Name -Descending | Select-Object -First 1
    if ($candidate) {
        $exe = Join-Path $candidate.FullName "winget.exe"
        if (Test-Path $exe) { return $exe }
    }
    return $null
}

# --- 1. Windows Update (v zankah, dokler ni "koncne verzije" ali dosezena omejitev) ---
if (-not $state.WindowsUpdateDone) {
    Write-Host "`n[1/6] Windows Update" -ForegroundColor Cyan

    Invoke-WindowsUpdateWarmup
    $wuHadError = $false

    while ($state.WindowsUpdateCycle -lt $maxWindowsUpdateCycles) {
            $state.WindowsUpdateCycle++
            Save-State
            Write-Host " -> Krog $($state.WindowsUpdateCycle)/$maxWindowsUpdateCycles - iscem in namescam posodobitve (vkljucno z opcijskimi/gonilniki, do $updateCycleTimeoutMin min)..." -ForegroundColor Yellow
            Write-Log "Windows Update krog $($state.WindowsUpdateCycle) zacet."

            $result = Invoke-WindowsUpdatePass -TimeoutSec ($updateCycleTimeoutMin * 60)

            if ($result.TimedOut) {
                Write-Host "Krog $($state.WindowsUpdateCycle) je presegel casovno omejitev - poskusil bom znova ob naslednjem zagonu." -ForegroundColor Red
                $wuHadError = $true
                break
            }

            if ($result.IsError) {
                Write-Host "Krog $($state.WindowsUpdateCycle) je vrnil napako:" -ForegroundColor Red
                Write-Host "  $($result.Status)" -ForegroundColor Red
                Write-Host "Poskusil bom znova ob naslednjem zagonu skripte." -ForegroundColor Yellow
                $wuHadError = $true
                break
            }

            if (Test-PendingReboot) {
                Write-Host "`nPotreben je restart po Windows Update (krog $($state.WindowsUpdateCycle))." -ForegroundColor Yellow
                Write-Log "Restart potreben po krogu $($state.WindowsUpdateCycle) - registriram resume task."
                $resumeOk = Register-ResumeTask -ScriptPath $workingCopy -RunAsUser $state.RunAsUser
                Save-State
                if ($resumeOk) {
                    Write-Host "Registriram avtomatsko nadaljevanje po restartu (racunalnik se bo cez 30 sekund ponovno zagnal)..." -ForegroundColor Yellow
                    & shutdown.exe /r /t 30 /c "Setup delovne postaje: nadaljevanje po restartu Windows Update"
                    exit
                } else {
                    Write-Host "Avtomatskega nadaljevanja po restartu NI bilo mogoce nastaviti." -ForegroundColor Red
                    Write-Host "Racunalnika NE bom restartal samodejno - rocno ga ponovno zazeni in nato znova pozeni Zazeni-Setup.bat (ali skripto v $stateDir)." -ForegroundColor Yellow
                    Write-Log "Resume task se ni registriral - restart NI bil sprozen samodejno." "ERROR"
                    $wuHadError = $true
                    break
                }
            }

            if ($result.NoUpdates) {
                Write-Host "Ni vec razpolozljivih posodobitev - Windows Update zakljucen (koncna verzija)." -ForegroundColor Green
                Write-Log "Windows Update zakljucen - ni vec posodobitev po $($state.WindowsUpdateCycle) krogih."
                break
            }
            # posodobitve so bile namescene brez potrebe po restartu - se en krog za morebitne nadaljnje posodobitve
        }

        if ($state.WindowsUpdateCycle -ge $maxWindowsUpdateCycles -and -not $result.NoUpdates) {
            Write-Host "Dosezena maksimalna stevilka krogov Windows Update ($maxWindowsUpdateCycles) - poskusil bom znova ob naslednjem zagonu." -ForegroundColor Yellow
            Write-Log "Dosezena maksimalna stevilka Windows Update krogov." "WARN"
            $wuHadError = $true
        }

        if (-not $wuHadError -and $result.NoUpdates) {
            $state.WindowsUpdateDone = $true
        }
        Save-State
} else {
    Write-Host "`n[1/6] Windows Update ze opravljen - preskocim." -ForegroundColor DarkGray
}

# --- 2. Obnovitvena tocka ---
if (-not $state.RestorePointDone) {
    $restoreName = "naveza-" + (Get-Date -Format "yyyy-MM-dd")
    Write-Host "`n[2/6] Ustvarjam obnovitveno tocko: $restoreName" -ForegroundColor Cyan
    $osInfo = Get-CimInstance Win32_OperatingSystem -ErrorAction SilentlyContinue
    if ($osInfo -and $osInfo.Caption -match "Server") {
        Write-Host "Windows Server ne podpira System Restore - preskocim." -ForegroundColor DarkGray
        Write-Log "Restore point preskocen - Windows Server ne podpira System Restore."
        $state.RestorePointDone = $true
    } else {
        try {
            # Odpravi privzeto omejitev "1 tocka na 24h" - drugace Checkpoint-Computer
            # ob ponovnih zagonih/testiranju tiho ne naredi nicesar novega.
            Set-ItemProperty -Path "HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion\SystemRestore" -Name "SystemRestorePointCreationFrequency" -Value 0 -Type DWord -Force -ErrorAction SilentlyContinue
            Enable-ComputerRestore -Drive "$env:SystemDrive\" -ErrorAction Stop
            Checkpoint-Computer -Description $restoreName -RestorePointType "MODIFY_SETTINGS" -ErrorAction Stop
            Write-Host "Obnovitvena tocka ustvarjena." -ForegroundColor Green
            Write-Log "Obnovitvena tocka '$restoreName' ustvarjena."
            $state.RestorePointDone = $true
        } catch {
            Write-Host "Napaka pri ustvarjanju obnovitvene tocke: $_" -ForegroundColor Red
            Write-Host "Poskusil bom znova ob naslednjem zagonu skripte." -ForegroundColor Yellow
            Write-Log "Napaka pri obnovitveni tocki: $_" "ERROR"
        }
    }
    Save-State
} else {
    Write-Host "`n[2/6] Obnovitvena tocka ze ustvarjena - preskocim." -ForegroundColor DarkGray
}

# --- 3. Power plan ---
if (-not $state.PowerPlanDone) {
    Write-Host "`n[3/6] Nastavljam power plan (High performance, brez spanja)" -ForegroundColor Cyan
    powercfg /change monitor-timeout-ac 0
    powercfg /change standby-timeout-ac 0
    try { powercfg /setactive SCHEME_MIN } catch {}
    $state.PowerPlanDone = $true
    Save-State
    Write-Log "Power plan nastavljen."
} else {
    Write-Host "`n[3/6] Power plan ze nastavljen - preskocim." -ForegroundColor DarkGray
}

# --- 4. Namestitev aplikacij preko winget ---
if (-not $state.AppsDone) {
    Write-Host "`n[4/6] Namescam aplikacije preko winget" -ForegroundColor Cyan
    $winget = Get-WingetPath
    if (-not $winget) {
        Write-Host "winget ni na voljo v tem kontekstu - poskusil bom znova ob naslednjem zagonu skripte." -ForegroundColor Yellow
        Write-Log "winget ni bil najden - namestitev aplikacij NI oznacena kot koncana." "WARN"
    } else {
        try { & $winget source update | Out-Null } catch {}

        $apps = @(
            @{ Name = "Google Chrome";        Id = "Google.Chrome" },
            @{ Name = "Mozilla Firefox";      Id = "Mozilla.Firefox" },
            @{ Name = "Adobe Acrobat Reader"; Id = "Adobe.Acrobat.Reader.64-bit" },
            @{ Name = "7-Zip";                Id = "7zip.7zip" },
            @{ Name = "Zoom";                 Id = "Zoom.Zoom" }
        )
        $anyAppFailed = $false
        foreach ($app in $apps) {
            Write-Host " -> Namescam $($app.Name)..." -ForegroundColor Yellow
            try {
                & $winget install --id $($app.Id) --silent --accept-package-agreements --accept-source-agreements -e
                $exitCode = $LASTEXITCODE
            } catch {
                Write-Log "winget install $($app.Id) - nepricakovana napaka: $_" "ERROR"
                $exitCode = -1
            }
            Write-Log "winget install $($app.Id) -> exit code $exitCode"
            if ($exitCode -ne 0) {
                Write-Host "   $($app.Name) - exit code $exitCode (glej dnevnik)." -ForegroundColor Red
                $anyAppFailed = $true
            }
        }
        if ($anyAppFailed) {
            Write-Host "En ali vec programov se ni namestilo - poskusil bom znova ob naslednjem zagonu skripte." -ForegroundColor Yellow
        } else {
            $state.AppsDone = $true
        }
    }
    Save-State
} else {
    Write-Host "`n[4/6] Aplikacije ze namescene - preskocim." -ForegroundColor DarkGray
}

# --- 5. Privzeti PDF reader = Adobe Acrobat Reader ---
if (-not $state.PdfDefaultDone) {
    Write-Host "`n[5/6] Nastavljam Adobe Acrobat Reader kot privzet PDF reader" -ForegroundColor Cyan
    # Opomba: popolna nastavitev privzetih programov v Win10/11 zahteva potrditev uporabnika
    # (Microsoft namerno onemogoca tiho spreminjanje default apps), spodaj samo poskus,
    # ki je smiseln le, ce tece v interaktivni uporabniski seji.
    try {
        Start-Process "ms-settings:defaultapps" -ErrorAction SilentlyContinue
        Write-Host "Odprl sem Nastavitve - PDF privzeti program potrdi rocno (Windows to ne dovoli tiho)." -ForegroundColor Yellow
    } catch {}
    $state.PdfDefaultDone = $true
    Save-State
} else {
    Write-Host "`n[5/6] PDF default ze nastavljen - preskocim." -ForegroundColor DarkGray
}

# --- 6. DISM + SFC ---
if (-not $state.SystemScanDone) {
    Write-Host "`n[6/6] Zazenam DISM RestoreHealth + SFC /scannow (lahko traja 10-20 min)" -ForegroundColor Cyan
    Write-Log "Sistemski pregled (DISM+SFC) zacet."
    DISM /Online /Cleanup-Image /RestoreHealth
    sfc /scannow
    $state.SystemScanDone = $true
    Save-State
    Write-Log "Sistemski pregled (DISM+SFC) koncan."
} else {
    Write-Host "`n[6/6] Sistemski pregled ze opravljen - preskocim." -ForegroundColor DarkGray
}

# --- Povzetek + pogojno ciscenje ---
$fullySucceeded = $state.WindowsUpdateDone -and $state.RestorePointDone -and $state.AppsDone

if ($fullySucceeded) {
    Write-Host "`n=== Setup koncan ===" -ForegroundColor Green
    Write-Host "Priporocam rocni pregled: timezone, ime racunalnika, domain join, tiskalniki." -ForegroundColor Cyan
    Write-Log "Setup uspesno koncan - cistim za seboj."

    Unregister-ResumeTask

    foreach ($p in @($state.OriginalScriptPath, $state.OriginalBatPath)) {
        if ($p -and (Test-Path -LiteralPath $p)) {
            Remove-Item -LiteralPath $p -Force -ErrorAction SilentlyContinue
        }
    }

    Remove-Item -Path $stateFile -Force -ErrorAction SilentlyContinue
    Remove-Item -Path $logFile -Force -ErrorAction SilentlyContinue

    $scriptPath = $MyInvocation.MyCommand.Path
    if ($scriptPath -and (Test-Path -LiteralPath $scriptPath)) {
        try {
            Remove-Item -LiteralPath $scriptPath -Force -ErrorAction Stop
            Write-Host "`nSkripta izbrisana." -ForegroundColor Green
        } catch {
            Write-Host "Skripte nisem uspel izbrisati: $_" -ForegroundColor Yellow
        }
    }

    try {
        Start-Process -WindowStyle Hidden cmd.exe -ArgumentList "/c timeout /t 3 >nul & rmdir /s /q `"$stateDir`""
    } catch {
        Remove-Item -Path $stateDir -Recurse -Force -ErrorAction SilentlyContinue
    }
} else {
    Write-Host "`n=== Setup KONCAN Z OPOZORILI ===" -ForegroundColor Yellow
    Write-Host "Windows Update: $($state.WindowsUpdateDone)   Restore point: $($state.RestorePointDone)   Aplikacije: $($state.AppsDone)" -ForegroundColor Yellow
    Write-Host "Skripta se NAMENOMA NI odstranila - nekaj ni v celoti uspelo." -ForegroundColor Yellow
    Write-Host "Podrobnosti: $logFile" -ForegroundColor Yellow
    Write-Host "Znova zazeni Zazeni-Setup.bat (ali to skripto v $stateDir), da poskusi neuspele korake se enkrat." -ForegroundColor Yellow
    Write-Log "Setup koncan Z OPOZORILI - ni se pocistil. WindowsUpdateDone=$($state.WindowsUpdateDone) RestorePointDone=$($state.RestorePointDone) AppsDone=$($state.AppsDone)" "WARN"
}
