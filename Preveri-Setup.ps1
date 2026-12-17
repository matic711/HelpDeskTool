<#
.SYNOPSIS
    Pokaze trenutno stanje Setup-NewWorkstation.ps1 - samo bere, nic ne spreminja.
.OPIS
    Ker resume po restartu tece skrito (brez okna), s to skripto kadarkoli
    preveris:
    - kateri od 10 korakov so ze koncani
    - pri katerem krogu Windows Update je skripta (ce je ravno tam)
    - ali caka registrirana naloga za nadaljevanje po naslednjem restartu
    - ali skripta RAVNO ZDAJ tece (kot proces)
    - zadnjih 20 vrstic dnevnika
.OPOMBA
    Pozeni kadarkoli, tudi med delovanjem glavne skripte - ne potrebuje admin
    pravic (nekaterih podatkov o SYSTEM nalogah brez njih morda ne bo videti).
    Enovrsticnik: irm https://raw.githubusercontent.com/matic711/HelpDeskTool/main/Preveri-Setup.ps1 | iex
#>

$stateDir  = "$env:ProgramData\Setup-Workstation"
$stateFile = "$stateDir\state.json"
$logFile   = "$stateDir\setup.log"
$taskName  = "SetupWorkstation-Resume"

Write-Host "=================================================" -ForegroundColor Cyan
Write-Host "  STANJE: Setup nove delovne postaje" -ForegroundColor Cyan
Write-Host "=================================================`n" -ForegroundColor Cyan

if (-not (Test-Path $stateDir)) {
    Write-Host "Na tem racunalniku ni sledi skripte - verjetno se je ze uspesno koncala in sama pobrisala." -ForegroundColor Green
    exit
}

if (Test-Path $stateFile) {
    try {
        $state = Get-Content $stateFile -Raw | ConvertFrom-Json
        $steps = [ordered]@{
            "1  Windows Update"     = $state.WindowsUpdateDone
            "2  Obnovitvena tocka"  = $state.RestorePointDone
            "3  Atera"              = $state.AteraDone
            "4  Power plan"         = $state.PowerPlanDone
            "5  Aplikacije"         = $state.AppsDone
            "6  PDF default"        = $state.PdfDefaultDone
            "7  SFC/DISM"           = $state.SystemScanDone
            "8  Slovenscina"        = $state.SlovenscinaDone
            "9  RustDesk"           = $state.RustDeskDone
            "10 Namizne ikone"      = $state.IconsDone
            "11 RustDesk geslo"     = $state.RustDeskPwDone
        }
        foreach ($k in $steps.Keys) {
            $done = [bool]$steps[$k]
            if ($k -eq "1  Windows Update" -and $state.WindowsUpdateSkipped) {
                Write-Host "[PRESKOCENO] $k (rocno, -SkipWindowsUpdate)" -ForegroundColor DarkYellow
            } elseif ($done) {
                Write-Host "[KONCANO]    $k" -ForegroundColor Green
            } else {
                Write-Host "[SE NI]      $k" -ForegroundColor Yellow
            }
            if ($k -eq "5  Aplikacije" -and -not $done -and $state.AppsFailedList) {
                Write-Host "             -> Neuspesno: $($state.AppsFailedList)" -ForegroundColor Red
            }
            if ($k -eq "7  SFC/DISM" -and $state.SystemScanIssues) {
                Write-Host "             -> Opozorilo: $($state.SystemScanIssues) (podrobnosti v CBS.log)" -ForegroundColor Red
            }
        }
        if ($null -ne $state.WindowsUpdateCycle) {
            Write-Host "`nWindows Update krog: $($state.WindowsUpdateCycle) / 6" -ForegroundColor Gray
        }
    } catch {
        Write-Host "State datoteke ni bilo mogoce prebrati (poskodovana?): $_" -ForegroundColor Red
    }
} else {
    Write-Host "Ni state.json datoteke - skripta se ni zacela ali je ze koncala (in se pobrisala)." -ForegroundColor Yellow
}

$wuProgressFile = "$stateDir\wu-progress.txt"
if (Test-Path $wuProgressFile) {
    $wuAge = (Get-Date) - (Get-Item $wuProgressFile).LastWriteTime
    Write-Host "`nTrenutna aktivnost Windows Update: $(Get-Content $wuProgressFile -Raw)" -ForegroundColor Magenta
    if ($wuAge.TotalMinutes -gt 10) {
        Write-Host "(Star podatek - zadnja sprememba pred $([int]$wuAge.TotalMinutes) min, mogoce ni vec tocno.)" -ForegroundColor DarkGray
    }
}

Write-Host ""
try {
    $task = Get-ScheduledTask -TaskName $taskName -ErrorAction Stop
    Write-Host "CAKA NA RESTART: naloga za samodejno nadaljevanje po naslednjem zagonu racunalnika JE registrirana." -ForegroundColor Yellow
} catch {
    Write-Host "Ni cakajoce naloge za restart (trenutno ne caka na ponovni zagon)." -ForegroundColor Gray
}

Write-Host ""
try {
    $running = Get-CimInstance Win32_Process -Filter "Name='powershell.exe'" -ErrorAction Stop |
        Where-Object { $_.CommandLine -match "Setup-NewWorkstation" }
    if ($running) {
        Write-Host "SKRIPTA RAVNO ZDAJ TECE (PID: $($running.ProcessId -join ', '))." -ForegroundColor Green
    } else {
        Write-Host "Skripta trenutno NE tece (mogoce caka na restart, je med restartom, ali je koncala)." -ForegroundColor Gray
    }
} catch {
    Write-Host "Ni bilo mogoce preveriti tekocih procesov: $_" -ForegroundColor Yellow
}

if (Test-Path $logFile) {
    Write-Host "`n--- Zadnjih 20 vrstic dnevnika ($logFile) ---" -ForegroundColor Cyan
    Get-Content -Path $logFile -Tail 20 -ErrorAction SilentlyContinue
}

Write-Host "`n=================================================" -ForegroundColor Cyan
