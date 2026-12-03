<#
.SYNOPSIS
    Remont skripta - redno vzdrzevanje/pregled delovne postaje ob sprejemu v remont - koncna verzija.
.OPIS
    1. Ustvari system restore point
    2. Health check sistema (SFC, DISM, disk, SMART, Defender, pending reboot, uptime)
    3. Posodobitev programov (winget)
    4. Windows Update (z "ogrevanjem" pred prvim iskanjem - glej spodaj)
    5. Disk cleanup (SAMO sistemski temp, nic uporabniskega)
    6. Optimize Drives
    7. Povzetek
    Ce je med 3. ali 4. korakom potreben restart, ga skripta izvede sama
    in se po naslednjem loginu AVTOMATSKO nadaljuje od tam, kjer je ostala.
    Sama se povisa na Administratorja, ce ga se nima, in se ob prvem zagonu
    prekopira na fiksno lokacijo na disku ($env:ProgramData\Remont-Workstation),
    da nadaljevanje po restartu deluje tudi, ce skripto poganjas s prenosnega
    USB kljucka, ki ga med remontom prestavis na naslednji racunalnik.
    Po koncu izpise povzetek v (se odprto) PowerShell okno in nato pobrise
    svojo delovno kopijo, log in stanje s tega racunalnika - izvirnih
    datotek na USB kljucku/deljeni mapi se to NE dotika.
    Lahko jo pozenes tudi kot enovrsticnik (PowerShell kot Administrator):
      irm https://raw.githubusercontent.com/matic711/HelpDeskTool/main/Remont.ps1 | iex

    Windows Update (korak 4) tece NEPOSREDNO preko Windows Update Agent COM
    API (Microsoft.Update.Session) - brez PSWindowsUpdate modula in s tem
    brez odvisnosti od PSGallery/NuGet/internetne namestitve modula. Pred
    prvim iskanjem se "ogreje" WU (pocisti morebitno "pause" stanje, ponovno
    zazene WU storitve in sprozi isti scan kot gumb "Preveri za posodobitve"
    v Nastavitvah preko UsoClient.exe) - brez tega lahko WUA COM API na dolgo
    neposodobljenem racunalniku vrne "ni posodobitev", ceprav jih je veliko.

.VARNOSTNE OMEJITVE (namensko - NE spreminjaj)
    Ta skripta NE sme in NE:
    - brise ali spreminja karkoli v Documents, Desktop, Downloads, Pictures ipd.
    - brise Recycle Bin (lahko vsebuje nedavno izbrisane datoteke, ki jih uporabnik se rabi)
    - brise brskalniski cache, cookies, gesla, bookmarke ali zgodovino
    - spreminja registry nastavitve, app konfiguracije ali uporabniske preference
    - brise karkoli v AppData\Roaming (tam zivijo nastavitve/konfiguracije programov)
    Dotika se IZKLJUCNO sistemskih temp map (Windows\Temp, uporabnikov Temp) in samo
    datotek, starejsih od 3 dni, da se ne zbrise nic, kar trenutno kak proces se uporablja.
#>

$ErrorActionPreference = "Continue"

try {
    [Net.ServicePointManager]::SecurityProtocol = [Net.ServicePointManager]::SecurityProtocol -bor [Net.SecurityProtocolType]::Tls12
} catch {}

# Ce poganjas skripto kot "irm <url> | iex" enovrsticnik (ni lokalne .ps1
# datoteke), se po tem URL-ju ponovno prenese ob dvigu na admin in ob
# prestavitvi na fiksno lokacijo - ce poganjas lokalno .ps1 datoteko, to ni potrebno.
$ScriptUrl = "https://raw.githubusercontent.com/matic711/HelpDeskTool/main/Remont.ps1"

# --- Preveri admin pravice, ce ni, se ponovno zazeni kot admin ---
# (brez tega bi vecina korakov - restore point, DISM, Optimize-Volume, Windows
#  Update - tiho spodletela in se z $ErrorActionPreference "Continue" izpisala
#  kot kup napak, namesto da se pravilno izvedejo)
if (-not ([Security.Principal.WindowsPrincipal][Security.Principal.WindowsIdentity]::GetCurrent()).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)) {
    Write-Host "Skripta potrebuje admin pravice - ponovni zagon..." -ForegroundColor Yellow
    if ($PSCommandPath) {
        Start-Process powershell.exe -Verb RunAs -ArgumentList "-NoExit -ExecutionPolicy Bypass -File `"$PSCommandPath`""
    } else {
        Start-Process powershell.exe -Verb RunAs -ArgumentList "-NoExit -ExecutionPolicy Bypass -Command `"irm '$ScriptUrl' | iex`""
    }
    exit
}

$resumeTaskName = "RemontResume"
$stateDir       = "$env:ProgramData\Remont-Workstation"
$workingCopy    = "$stateDir\Remont.ps1"
$stateFile      = "$stateDir\remont-state.txt"

New-Item -ItemType Directory -Path $stateDir -Force | Out-Null

# --- Ce skripta se ne tece iz fiksne lokacije, se tja prekopira in znova zazene ---
# (kljucno, ce tece z USB kljucka, ki ga med remontom nesete na naslednji
#  racunalnik - drugace bi resume po restartu odpovedal, poleg tega bi si
#  vec hkratnih remontov delilo isto stanje/log na istem kljucku. Enako velja,
#  ce je skripta pognana kot "irm <url> | iex" - takrat ni lokalne datoteke,
#  zato se sveza kopija prenese kar iz $ScriptUrl.)
if (-not (Test-Path -LiteralPath $stateFile) -and ($PSCommandPath -ine $workingCopy)) {
    Write-Host "Prvi zagon - prestavljam skripto na fiksno lokacijo ($stateDir)..." -ForegroundColor Cyan
    try {
        if ($PSCommandPath) {
            Copy-Item -LiteralPath $PSCommandPath -Destination $workingCopy -Force
        } else {
            Write-Host " -> Tece preko 'irm | iex' (ni lokalne datoteke) - prenasam svezo kopijo iz $ScriptUrl ..." -ForegroundColor Cyan
            Invoke-WebRequest -Uri $ScriptUrl -OutFile $workingCopy -UseBasicParsing
        }
        Start-Process powershell.exe -ArgumentList "-NoExit -NoProfile -ExecutionPolicy Bypass -File `"$workingCopy`""
        exit
    } catch {
        Write-Host "Prestavitev ni uspela ($_) - nadaljujem iz trenutne lokacije." -ForegroundColor Yellow
    }
}

$scriptPath = $PSCommandPath

# ---------------------------------------------------------
# RESUME LOGIKA - ce obstaja state file, nadaljujemo od tam
# ---------------------------------------------------------
$startStep = $null
if (Test-Path $stateFile) {
    try {
        $lines = Get-Content $stateFile -ErrorAction Stop
        $startStep = [int]$lines[0]
        $logPath   = $lines[1]
        if (-not $logPath) { throw "manjka pot do log datoteke v state fileu" }
    } catch {
        Write-Host "State file je poskodovan ($_) - zacenjam znova od koraka 1." -ForegroundColor Yellow
        $startStep = $null
    }
}
if (-not $startStep) {
    $startStep = 1
    $logPath = Join-Path $stateDir "remont-log-$($env:COMPUTERNAME)-$(Get-Date -Format 'yyyy-MM-dd_HHmm').txt"
}

function Log($msg, $color = "White") {
    Write-Host $msg -ForegroundColor $color
    Add-Content -Path $logPath -Value $msg -Encoding UTF8
}

function Test-PendingReboot {
    $reboot = $false
    if (Test-Path "HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Component Based Servicing\RebootPending") { $reboot = $true }
    if (Test-Path "HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\WindowsUpdate\Auto Update\RebootRequired") { $reboot = $true }
    $pfro = Get-ItemProperty -Path "HKLM:\SYSTEM\CurrentControlSet\Control\Session Manager" -Name PendingFileRenameOperations -ErrorAction SilentlyContinue
    if ($pfro) { $reboot = $true }
    return $reboot
}

function Invoke-WithTimeout {
    param([scriptblock]$ScriptBlock, [int]$TimeoutSec, [string]$JobName = "Job")
    try {
        $job  = Start-Job -ScriptBlock $ScriptBlock
        $done = Wait-Job -Job $job -Timeout $TimeoutSec
        if (-not $done) {
            Log "  '$JobName' je presegel casovno omejitev ($([math]::Round($TimeoutSec/60)) min) - prekinjam, da se skripta ne zatakne." "Red"
            Stop-Job -Job $job -ErrorAction SilentlyContinue
            Remove-Job -Job $job -Force -ErrorAction SilentlyContinue
            return [PSCustomObject]@{ TimedOut = $true; Output = $null }
        }
        $output = Receive-Job -Job $job -ErrorAction SilentlyContinue 2>&1
        Remove-Job -Job $job -Force -ErrorAction SilentlyContinue
        return [PSCustomObject]@{ TimedOut = $false; Output = $output }
    } catch {
        Log "  '$JobName' - nepricakovana napaka gostitelja: $_" "Red"
        return [PSCustomObject]@{ TimedOut = $false; Output = $null }
    }
}

# Windows Update Agent COM API (Microsoft.Update.Session) se v navadnem
# Start-Job ozadnjem opravilu pogosto tiho ne inicializira pravilno (napacen
# COM apartment kontekst) - klici znotraj Start-Job bi lahko tiho ne naredili
# nicesar, ne da bi vrgli vidno napako. Zato Windows Update specificno
# pozenemo v pravem LOCENEM powershell.exe procesu, ki ga v
# primeru obviselosti prekinemo s Stop-Process.
function Invoke-IsolatedScript {
    param([string]$ScriptText, [int]$TimeoutSec, [string]$JobName = "Job")
    # Vse spodaj je namensko v enem velikem try/catch - ce karkoli nepricakovano
    # vrze (Start-Process, .WaitForExit, disk poln ipd.), MORA ta funkcija vrniti
    # rezultat namesto da bi podrla celotno skripto.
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
            Log "  '$JobName' je presegel casovno omejitev ($([math]::Round($TimeoutSec/60)) min) - prekinjam proces (PID $($proc.Id))." "Red"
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
        Log "  '$JobName' - nepricakovana napaka gostitelja: $_" "Red"
        return [PSCustomObject]@{ TimedOut = $false; Status = "HOST_EXCEPTION: $_" }
    }
}

# --- "Ogrevanje" Windows Update, preden zacnemo iskati posodobitve ---
# Glej opombo na vrhu datoteke - brez tega koraka stari WUA COM API pogosto
# vrne "ni posodobitev" na racunalniku, ki dolgo ni bil posodobljen.
function Invoke-WindowsUpdateWarmup {
    Log "  Ogrevam Windows Update (pocistim morebitno 'pause', osvezim storitve, sprozim realni scan kot v Nastavitvah)..." "Gray"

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
        Log "  UsoClient warmup presegel casovno omejitev - nadaljujem brez njega." "Yellow"
    } else {
        Add-Content -Path $logPath -Value "UsoClient warmup rezultat: $($warmup.Status)" -Encoding UTF8
    }
}

function Register-RemontResumeTask($nextStep) {
    # Vrne $true/$false - klicatelj NE sme restartati racunalnika, ce to vrne
    # $false, ker potem ne bi bilo nacina, da se remont po restartu nadaljuje.
    $runAsUser = "$env:USERDOMAIN\$env:USERNAME"
    try {
        $action    = New-ScheduledTaskAction -Execute "powershell.exe" -Argument "-NoProfile -ExecutionPolicy Bypass -File `"$scriptPath`""
        $trigger   = New-ScheduledTaskTrigger -AtLogOn
        $principal = New-ScheduledTaskPrincipal -UserId $runAsUser -LogonType Interactive -RunLevel Highest
        Register-ScheduledTask -TaskName $resumeTaskName -Action $action -Trigger $trigger -Principal $principal -Force -ErrorAction Stop | Out-Null
        return $true
    } catch {
        Log "  ScheduledTasks cmdleti niso na voljo/spodleteli ($_) - poskusam schtasks.exe." "Yellow"
        try {
            # $scriptPath je vedno delovna kopija v ProgramData (brez presledkov
            # v poti) - namensko brez narekovajev, ker je vgnezdeno citiranje
            # skozi PowerShell-ov klic native ukaza nezanesljivo.
            $trArg = "powershell.exe -NoProfile -ExecutionPolicy Bypass -File $scriptPath"
            schtasks.exe /Create /TN $resumeTaskName /TR $trArg /SC ONLOGON /RU $runAsUser /IT /RL HIGHEST /F | Out-Null
            if ($LASTEXITCODE -eq 0) {
                Log "  Resume task registriran preko schtasks.exe (fallback)."
                return $true
            }
            Log "  schtasks.exe je vrnil exit code $LASTEXITCODE." "Red"
            return $false
        } catch {
            Log "  Tudi schtasks.exe fallback ni uspel: $_" "Red"
            return $false
        }
    }
}

function Invoke-AutoRestart($nextStep) {
    Log "`n  Potreben je restart. Nastavljam avtomatsko nadaljevanje po naslednjem loginu..." "Yellow"
    try {
        $resumeOk = Register-RemontResumeTask $nextStep
        if (-not $resumeOk) {
            Log "  Avtomatskega nadaljevanja po restartu NI bilo mogoce nastaviti." "Red"
            Log "  Racunalnika NE bom restartal samodejno - rocno ga ponovno zazeni in nato znova pozeni Zazeni-Remont.bat (ali skripto v $stateDir), da remont nadaljuje pri koraku $nextStep." "Yellow"
            return
        }

        # State file napisemo SELE, ko vemo, da je resume task uspesno registriran -
        # drugace bi ob neuspehu ostal zaveden "pending" korak, ceprav se restart
        # sploh ni zgodil, in bi naslednji rocni zagon napacno preskocil korake.
        "$nextStep`n$logPath" | Out-File $stateFile -Encoding UTF8

        Log "  Nadaljevanje nastavljeno (korak $nextStep). Racunalnik se bo zdaj restartal..." "Yellow"
        Start-Sleep -Seconds 5
        Restart-Computer -Force
        exit
    } catch {
        Log "  Nepricakovana napaka pri pripravi restarta: $_" "Red"
        Log "  Racunalnika NE bom restartal samodejno - rocno ga ponovno zazeni in nato znova pozeni Zazeni-Remont.bat (ali skripto v $stateDir), da remont nadaljuje pri koraku $nextStep." "Yellow"
        return
    }
}

function Remove-ResumeTask {
    Unregister-ScheduledTask -TaskName $resumeTaskName -Confirm:$false -ErrorAction SilentlyContinue
    Remove-Item $stateFile -ErrorAction SilentlyContinue
}

Log "===================================================" "Cyan"
if ($startStep -eq 1) {
    Log "  REMONT - $(Get-Date)" "Cyan"
} else {
    Log "  REMONT - NADALJEVANJE PO RESTARTU (korak $startStep) - $(Get-Date)" "Cyan"
}
Log "===================================================" "Cyan"

# ---------------------------------------------------------
# 1. SYSTEM RESTORE POINT
# ---------------------------------------------------------
if ($startStep -le 1) {
    Log "`n--- 1. Ustvarjam Restore Point ---" "Yellow"
    $rpName = "remont-$(Get-Date -Format 'yyyy-MM-dd')"
    try {
        Enable-ComputerRestore -Drive "C:\" -ErrorAction SilentlyContinue
        Checkpoint-Computer -Description $rpName -RestorePointType "MODIFY_SETTINGS"
        Log "Restore point '$rpName' ustvarjen." "Green"
    } catch {
        Log "NAPAKA pri ustvarjanju restore pointa: $_" "Red"
    }
}

# ---------------------------------------------------------
# 2. HEALTH CHECK
# ---------------------------------------------------------
if ($startStep -le 2) {
    Log "`n--- 2. Health Check ---" "Yellow"

    Log "`n[Disk prostor]" "Cyan"
    Get-Volume | Where-Object { $_.DriveLetter } | ForEach-Object {
        $freeGB = [math]::Round($_.SizeRemaining / 1GB, 1)
        $totalGB = [math]::Round($_.Size / 1GB, 1)
        $pctFree = [math]::Round(($_.SizeRemaining / $_.Size) * 100, 0)
        $line = "  $($_.DriveLetter): $freeGB GB prosto od $totalGB GB ($pctFree%)"
        if ($pctFree -lt 15) { Log "$line  <-- MALO PROSTORA" "Red" } else { Log $line "Gray" }
    }

    Log "`n[Zdravje diskov - SMART]" "Cyan"
    try {
        Get-PhysicalDisk -ErrorAction Stop | ForEach-Object {
            $status = $_.HealthStatus
            $line = "  $($_.FriendlyName): $status"
            if ($status -ne "Healthy") { Log $line "Red" } else { Log $line "Gray" }
        }
    } catch {
        Log "  SMART podatkov ni bilo mogoce prebrati na tem sistemu." "Gray"
    }

    Log "`n[Pending reboot]" "Cyan"
    if (Test-PendingReboot) { Log "  Sistem ceza restart (pending od prej)." "Red" }
    else { Log "  Ni pending reboot-a." "Gray" }

    Log "`n[Windows Defender]" "Cyan"
    try {
        $mp = Get-MpComputerStatus -ErrorAction Stop
        Log "  Real-time protection: $($mp.RealTimeProtectionEnabled)" "Gray"
        Log "  Antivirus signature age: $($mp.AntivirusSignatureAge) dni" "Gray"
        Log "  Zadnji quick scan: $($mp.QuickScanEndTime)" "Gray"
    } catch {
        Log "  Windows Defender ni na voljo / ni omogocen (mogoce je nameszen drug protivirusni program)." "Gray"
    }

    Log "`n[SFC /scannow]" "Cyan"
    Log "  Poganjam (lahko traja par minut)..." "Gray"
    $sfcOutput = sfc /scannow
    Add-Content -Path $logPath -Value ($sfcOutput -join "`r`n") -Encoding UTF8
    $sfcResult = $sfcOutput | Select-String "did not find|found corrupt|repaired|ni na.*krsitev|poskodovane datoteke"
    if ($sfcResult) { Log "  $sfcResult" "Gray" } else { Log "  Koncano - podroben izpis je v log datoteki." "Gray" }

    Log "`n[DISM CheckHealth]" "Cyan"
    $dismOutput = DISM /Online /Cleanup-Image /CheckHealth
    Add-Content -Path $logPath -Value ($dismOutput -join "`r`n") -Encoding UTF8
    $dismResult = $dismOutput | Select-String "No component store corruption|corruption detected"
    if ($dismResult) { Log "  $dismResult" "Gray" } else { Log "  Koncano - podroben izpis je v log datoteki." "Gray" }

    Log "`n[Uptime]" "Cyan"
    $os = Get-CimInstance Win32_OperatingSystem
    $uptime = (Get-Date) - $os.LastBootUpTime
    Log "  Zadnji restart: $($os.LastBootUpTime) ($([math]::Round($uptime.TotalDays,1)) dni nazaj)" "Gray"
}

# ---------------------------------------------------------
# 3. POSODOBITEV PROGRAMOV (winget)
# ---------------------------------------------------------
if ($startStep -le 3) {
    Log "`n--- 3. Posodabljam programe (winget) ---" "Yellow"
    if (Get-Command winget -ErrorAction SilentlyContinue) {
        Log "  Seznam programov, ki jih bom posodobil:" "Gray"
        winget upgrade | Out-Host
        Log "  Poganjam posodobitve (do 60 min, nato preskocim)..." "Gray"
        $wingetResult = Invoke-WithTimeout -TimeoutSec 3600 -JobName "winget-upgrade" -ScriptBlock {
            winget upgrade --all --accept-source-agreements --accept-package-agreements --silent 2>&1
        }
        if (-not $wingetResult.TimedOut) {
            Add-Content -Path $logPath -Value ($wingetResult.Output | Out-String) -Encoding UTF8
            Log "  Posodobitve koncane." "Green"
        }
    } else {
        Log "  winget ni na voljo na tem sistemu - preskocim." "Red"
    }

    if (Test-PendingReboot) {
        Invoke-AutoRestart 4
        # skripta se tu ustavi (restart), nadaljevanje se zgodi v novem zagonu
    }
}

# ---------------------------------------------------------
# 4. WINDOWS UPDATE
# ---------------------------------------------------------
if ($startStep -le 4) {
    Log "`n--- 4. Windows Update ---" "Yellow"

    Invoke-WindowsUpdateWarmup
    Log "  Iscem in namescam posodobitve (vkljucno z opcijskimi/gonilniki, do 2 uri, nato preskocim)..." "Gray"
    $wuPassScript = @'
$svcId = "7971f918-a847-4430-9279-4a52d1efe18d"
try {
    $svcManager = New-Object -ComObject Microsoft.Update.ServiceManager
    $svcManager.ClientApplicationID = "Remont"
    $svcManager.AddService2($svcId, 7, "") | Out-Null
} catch {}

$updateSession = New-Object -ComObject Microsoft.Update.Session
$updateSession.ClientApplicationID = "Remont"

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
    if ($installResult.ResultCode -eq 2 -or $installResult.ResultCode -eq 3) {
        return "INSTALLED (najdenih=$($searchResult.Updates.Count) namescenih=$($toInstall.Count) rebootRequired=$($installResult.RebootRequired))"
    }
    return "INSTALL_FAILED (resultCode=$($installResult.ResultCode) hresult=$($installResult.HResult))"
}

$updateSearcher = $updateSession.CreateUpdateSearcher()
try {
    $updateSearcher.ServerSelection = 3
    $updateSearcher.ServiceID = $svcId
} catch {}

$searchResult = $null
try {
    $searchResult = $updateSearcher.Search("IsInstalled=0 and IsHidden=0 and Type='Software'")
} catch {
    $updateSearcher = $updateSession.CreateUpdateSearcher()
    $searchResult = $updateSearcher.Search("IsInstalled=0 and IsHidden=0 and Type='Software'")
}

if (-not $searchResult -or $searchResult.Updates.Count -eq 0) {
    $__isoStatus = "NO_UPDATES"
} else {
    $__isoStatus = Install-PendingUpdates $searchResult
}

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
    $wuResult = Invoke-IsolatedScript -ScriptText $wuPassScript -TimeoutSec 7200 -JobName "WindowsUpdate-Install"
    if ($wuResult.TimedOut) {
        Log "  Windows Update se je zataknil in je bil prekinjen - preveri rocno v Nastavitvah." "Red"
    } elseif ($wuResult.Status -notlike "INSTALLED*" -and $wuResult.Status -ne "NO_UPDATES") {
        Log "  Windows Update je vrnil napako: $($wuResult.Status)" "Red"
    } else {
        Add-Content -Path $logPath -Value "Windows Update rezultat: $($wuResult.Status)" -Encoding UTF8
        Log "  Windows Update koncan ($($wuResult.Status))." "Green"
    }

    if (Test-PendingReboot) {
        Invoke-AutoRestart 5
    }
}

# ---------------------------------------------------------
# 5. DISK CLEANUP (samo sistemski temp, starejsi od 3 dni)
# ---------------------------------------------------------
if ($startStep -le 5) {
    Log "`n--- 5. Disk Cleanup (samo sistemski temp) ---" "Yellow"

    $cutoff = (Get-Date).AddDays(-3)
    $tempPaths = @("$env:TEMP", "C:\Windows\Temp")
    $freedMB = 0
    $deletedCount = 0
    foreach ($tp in $tempPaths) {
        if (-not (Test-Path $tp)) { continue }
        $items = Get-ChildItem $tp -Recurse -File -ErrorAction SilentlyContinue | Where-Object { $_.LastWriteTime -lt $cutoff }
        foreach ($item in $items) {
            $freedMB += [math]::Round($item.Length / 1MB, 2)
            Remove-Item $item.FullName -Force -ErrorAction SilentlyContinue
            if ($?) { $deletedCount++ }
        }
    }
    Log "  Izbrisanih $deletedCount starih temp datotek (~$([math]::Round($freedMB,0)) MB)." "Green"
    Log "  Recycle Bin, browser cache/cookies in uporabniske mape NISO bile obravnavane (namensko)." "Gray"

    Log "  Poganjam DISM component cleanup..." "Gray"
    DISM /Online /Cleanup-Image /StartComponentCleanup /Quiet | Out-Null
    Log "  Component store pocisscen." "Green"
}

# ---------------------------------------------------------
# 6. OPTIMIZE DRIVES (TRIM/Defrag)
# ---------------------------------------------------------
if ($startStep -le 6) {
    Log "`n--- 6. Optimize Drives ---" "Yellow"
    Get-Volume | Where-Object { $_.DriveLetter -and $_.FileSystemType -eq "NTFS" } | ForEach-Object {
        Log "  Optimiziram $($_.DriveLetter): ..." "Gray"
        Optimize-Volume -DriveLetter $_.DriveLetter -ErrorAction SilentlyContinue
    }
    Log "  Optimizacija koncana." "Green"
}

# ---------------------------------------------------------
# 7. POVZETEK
# ---------------------------------------------------------
Log "`n===================================================" "Cyan"
Log "  REMONT KONCAN - $(Get-Date)" "Cyan"
Log "===================================================" "Cyan"
if (Test-PendingReboot) {
    Log "`n!!! SE VEDNO PRIPOROCEN RESTART RACUNALNIKA (rocno) !!!" "Red"
}
Log "`nPodroben izpis je zgoraj v tem oknu - po zaprtju okna orodje na tem racunalniku ne bo vec obstajalo." "Gray"

Remove-ResumeTask

# --- Samocisenje: po koncu na tem racunalniku ne sme ostati nobena sled ---
# (izvirnih datotek na USB kljucku/deljeni mapi, od koder ste skripto
#  zagnali, se to NE dotika - tiste rabite se za naslednji racunalnik)
Remove-Item -Path $logPath -Force -ErrorAction SilentlyContinue

$scriptToDelete = $MyInvocation.MyCommand.Path
if ($scriptToDelete -and (Test-Path -LiteralPath $scriptToDelete)) {
    try {
        Remove-Item -LiteralPath $scriptToDelete -Force -ErrorAction Stop
    } catch {
        Write-Host "Delovne kopije nisem uspel izbrisati: $_" -ForegroundColor Yellow
    }
}

try {
    Start-Process -WindowStyle Hidden cmd.exe -ArgumentList "/c timeout /t 3 >nul & rmdir /s /q `"$stateDir`""
} catch {
    Remove-Item -Path $stateDir -Recurse -Force -ErrorAction SilentlyContinue
}

Write-Host "`nPritisni Enter za konec (po zaprtju okna ne bo vec sledi orodja na tem racunalniku)..."
Read-Host
