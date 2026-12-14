<#
.SYNOPSIS
    Priprava delovne postaje - RustDesk, Atera agent, slovenscina, namizne ikone.
.OPIS
    1. Nastavi slovenski sistemski jezik in tipkovnico
    2. Prenese in namesti RustDesk (ce se ni namescen), nastavi streznik
       central.naveza.com in nacin stalnega gesla za VSE uporabniske profile
       na racunalniku (LocalService, SYSTEM, vsak uporabnik pod Users\)
    3. Prenese in tiho namesti Atera RMM agent
    4. Omogoci namizni ikoni "Ta racunalnik" in uporabnikovo mapo
    5. Sele na koncu (edini interaktivni korak) vprasa za RustDesk geslo in
       izpise RustDesk ID - da lahko vse prejsnje korake pusti teci brez
       nadzora in se vrne sele na konec
.OPOMBA
    RustDesk Address Book / prijava z racunom (podpora@naveza.com) ni del te
    skripte - za to bi bil potreben lasten RustDesk Server Pro (api-server),
    ki ga trenutno ni. Streznik za iskanje/relay (central.naveza.com) je
    nespremenjen in deluje enako kot prej - RustDesk se poveze preko ID-ja +
    stalnega gesla, ki ju ta skripta izpise na koncu.
    Pozeni preko Zazeni-RustDesk.bat, direktno v PowerShell kot Administrator,
    ali kot enovrsticnik (PowerShell kot Administrator):
      irm https://raw.githubusercontent.com/matic711/HelpDeskTool/main/Namesti-RustDesk.ps1 | iex
#>

$ErrorActionPreference = "Continue"

# Ce poganjas skripto kot "irm <url> | iex" enovrsticnik (ni lokalne .ps1
# datoteke), se po tem URL-ju ponovno prenese ob dvigu na admin - ce poganjas
# lokalno .ps1 datoteko, to ni potrebno.
$ScriptUrl = "https://raw.githubusercontent.com/matic711/HelpDeskTool/main/Namesti-RustDesk.ps1"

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

# --- Nastavitve streznika (nespremenjeno od prejsnje verzije) ---
$RD_HOST  = "central.naveza.com:21116"
$RD_RELAY = "central.naveza.com:21117"
$RD_KEY   = "IrCKMUYFSgExyIiUnZNUmusRtaXwwBwtZFQ0V4Pk74o="
# obrnjen base64 JSON-a z zgornjimi nastavitvami (API prazen), format "Izvozi nastavitve" - best effort, ni nujen
$RD_CFG   = "9JSPvRzNrBFNWBTUGpFd3J0d3hVY0J1c11WVOplbVlWS5hXRnNlRZVVTLNkcJJiOikXZrJCLiIiOikGchJCLicTMxEjM602bj5SY6Vmdh5mLsFmc05WZjJiOikXYsVmciwiI2ETMxIjOt92YuEmelZXYu5CbhJHduV2YiojI0N3boJye"

$RD_EXE   = "$env:ProgramFiles\RustDesk\rustdesk.exe"
$RD_SETUP = "$env:TEMP\rustdesk-setup.exe"

$AteraMsiUrl  = "https://raw.githubusercontent.com/matic711/HelpDeskTool/main/Atera-Agent.msi"
$AteraMsiPath = "$env:TEMP\Atera-Agent.msi"

Write-Host "=================================================" -ForegroundColor Cyan
Write-Host "        PRIPRAVA DELOVNE POSTAJE" -ForegroundColor Cyan
Write-Host "=================================================" -ForegroundColor Cyan

# ---------------------------------------------------------------------------
# 1. Slovenscina - sistemski jezik + tipkovnica
# ---------------------------------------------------------------------------
Write-Host "`n[1/4] Nastavljam slovensko tipkovnico in sistemski jezik..." -ForegroundColor Cyan

try {
    $langList = New-WinUserLanguageList sl-SI
    Set-WinUserLanguageList -LanguageList $langList -Force -ErrorAction Stop
    Write-Host " -> Slovenska tipkovnica/vnosni jezik nastavljen." -ForegroundColor Green
} catch {
    Write-Host " -> Napaka pri nastavitvi tipkovnice: $_" -ForegroundColor Yellow
}

try {
    Set-WinDefaultInputMethodOverride -InputTip "0424:00000424" -ErrorAction Stop
} catch {}

try {
    if (Get-Command Install-Language -ErrorAction SilentlyContinue) {
        Install-Language -Language sl-SI -ErrorAction Stop | Out-Null
        Set-SystemPreferredUILanguage sl-SI -ErrorAction Stop
        Write-Host " -> Slovenski sistemski jezik namescen (za popoln ucinek je potrebna odjava/restart)." -ForegroundColor Green
    } else {
        Write-Host " -> Install-Language ni na voljo na tej Windows razlicici - preskocim sistemski jezik (tipkovnica je ze nastavljena)." -ForegroundColor Yellow
    }
} catch {
    Write-Host " -> Namestitev slovenskega jezikovnega paketa ni uspela (morda ni interneta): $_" -ForegroundColor Yellow
}

# ---------------------------------------------------------------------------
# 2. RustDesk - prenos, namestitev, konfiguracija za VSE uporabniske profile
# ---------------------------------------------------------------------------
Write-Host "`n[2/4] RustDesk" -ForegroundColor Cyan

if (Test-Path $RD_EXE) {
    Write-Host " -> RustDesk je ze namescen, samo konfiguriram." -ForegroundColor Gray
} else {
    Write-Host " -> Prenasam zadnjo verzijo RustDesk..." -ForegroundColor Yellow
    try {
        $release = Invoke-RestMethod "https://api.github.com/repos/rustdesk/rustdesk/releases/latest" -UseBasicParsing
        $asset = $release.assets | Where-Object { $_.name -match '^rustdesk-.*-x86_64\.exe$' } | Select-Object -First 1
        if (-not $asset) { throw "ni najdenega x86_64 .exe v zadnji izdaji" }
        Invoke-WebRequest -Uri $asset.browser_download_url -OutFile $RD_SETUP -UseBasicParsing
    } catch {
        Write-Host " -> NAPAKA: prenos RustDesk ni uspel - preveri internetno povezavo. $_" -ForegroundColor Red
    }

    if (Test-Path $RD_SETUP) {
        Write-Host " -> Namescam RustDesk..." -ForegroundColor Yellow
        try {
            Start-Process -FilePath $RD_SETUP -ArgumentList "--silent-install" -Wait
        } catch {
            Write-Host " -> NAPAKA pri zagonu namestitve: $_" -ForegroundColor Red
        }

        $waited = 0
        while (-not (Test-Path $RD_EXE) -and $waited -lt 90) {
            Start-Sleep -Seconds 2
            $waited += 2
        }
        Remove-Item -Path $RD_SETUP -Force -ErrorAction SilentlyContinue

        if (Test-Path $RD_EXE) {
            Write-Host " -> RustDesk namescen." -ForegroundColor Green
        } else {
            Write-Host " -> NAPAKA: namestitev RustDesk ni uspela (po 90s se ni zagnala)." -ForegroundColor Red
        }
    }
}

if (Test-Path $RD_EXE) {
    Write-Host " -> Nastavljam streznik, kljuc in nacin gesla za vse uporabniske profile..." -ForegroundColor Yellow

    try { Stop-Service -Name RustDesk -Force -ErrorAction SilentlyContinue } catch {}
    try { Stop-Process -Name rustdesk -Force -ErrorAction SilentlyContinue } catch {}
    Start-Sleep -Seconds 2

    function Write-RustDeskConfig {
        param([string]$Folder)
        try {
            New-Item -ItemType Directory -Path $Folder -Force -ErrorAction SilentlyContinue | Out-Null
            $cfgContent = @"
rendezvous_server = '$RD_HOST'
nat_type = 1
serial = 0

[options]
custom-rendezvous-server = '$RD_HOST'
relay-server = '$RD_RELAY'
api-server = ''
key = '$RD_KEY'
verification-method = 'use-permanent-password'
approve-mode = 'password'
"@
            Set-Content -LiteralPath (Join-Path $Folder "RustDesk2.toml") -Value $cfgContent -Encoding ASCII -Force
        } catch {
            Write-Host "   Opozorilo: config za '$Folder' ni uspel: $_" -ForegroundColor Yellow
        }
    }

    Write-RustDeskConfig "$env:WINDIR\ServiceProfiles\LocalService\AppData\Roaming\RustDesk\config"
    Write-RustDeskConfig "$env:WINDIR\System32\config\systemprofile\AppData\Roaming\RustDesk\config"
    Get-ChildItem -Path "$env:SystemDrive\Users" -Directory -ErrorAction SilentlyContinue | ForEach-Object {
        $appData = Join-Path $_.FullName "AppData\Roaming"
        if (Test-Path $appData) {
            Write-RustDeskConfig -Folder (Join-Path $appData "RustDesk\config")
        }
    }

    try { Start-Service -Name RustDesk -ErrorAction SilentlyContinue } catch {}
    Start-Sleep -Seconds 5

    # se preko CLI (ce verzija to podpira) - ni pa nujno, TOML datoteke so ze pravilne
    try {
        & $RD_EXE --config $RD_CFG 2>$null | Out-Null
        & $RD_EXE --option verification-method use-permanent-password 2>$null | Out-Null
        & $RD_EXE --option approve-mode password 2>$null | Out-Null
    } catch {}

    Write-Host " -> RustDesk konfiguriran." -ForegroundColor Green
} else {
    Write-Host " -> RustDesk ni namescen - preskocim konfiguracijo in geslo na koncu." -ForegroundColor Red
}

# ---------------------------------------------------------------------------
# 3. Atera RMM agent - tiha namestitev (brez ikone, ozadnji agent)
# ---------------------------------------------------------------------------
Write-Host "`n[3/4] Namescam Atera agent..." -ForegroundColor Cyan
try {
    Invoke-WebRequest -Uri $AteraMsiUrl -OutFile $AteraMsiPath -UseBasicParsing
    $proc = Start-Process msiexec.exe -ArgumentList "/i `"$AteraMsiPath`" /qn /norestart" -Wait -PassThru
    if ($proc.ExitCode -eq 0) {
        Write-Host " -> Atera agent namescen." -ForegroundColor Green
    } else {
        Write-Host " -> Opozorilo: namestitev Atera agenta je vrnila exit code $($proc.ExitCode)." -ForegroundColor Yellow
    }
    Remove-Item -Path $AteraMsiPath -Force -ErrorAction SilentlyContinue
} catch {
    Write-Host " -> NAPAKA pri namestitvi Atera agenta: $_" -ForegroundColor Red
}

# ---------------------------------------------------------------------------
# 4. Namizne ikone - "Ta racunalnik" in uporabnikova mapa
# ---------------------------------------------------------------------------
Write-Host "`n[4/4] Omogocam namizne ikone (Ta racunalnik, uporabnikova mapa)..." -ForegroundColor Cyan
try {
    $iconsPath = "HKCU:\Software\Microsoft\Windows\CurrentVersion\Explorer\HideDesktopIcons\NewStartPanel"
    New-Item -Path $iconsPath -Force -ErrorAction SilentlyContinue | Out-Null
    Set-ItemProperty -Path $iconsPath -Name "{20D04FE0-3AEA-1069-A2D8-08002B30309D}" -Value 0 -Type DWord -Force  # Ta racunalnik
    Set-ItemProperty -Path $iconsPath -Name "{59031a47-3f72-44a7-89c5-5595fe6b30ee}" -Value 0 -Type DWord -Force  # Uporabnikova mapa
    Write-Host " -> Ikoni omogoceni (natancno pozicijo uredite rocno z vlecenjem)." -ForegroundColor Green

    Stop-Process -Name explorer -Force -ErrorAction SilentlyContinue
    Start-Sleep -Seconds 2
    Start-Process explorer.exe
} catch {
    Write-Host " -> Opozorilo pri namiznih ikonah: $_" -ForegroundColor Yellow
}

# ---------------------------------------------------------------------------
# 5. RustDesk geslo + ID - EDINI INTERAKTIVNI KORAK, NAMENOMA NA KONCU
# ---------------------------------------------------------------------------
if (Test-Path $RD_EXE) {
    Write-Host "`n=================================================" -ForegroundColor Cyan
    Write-Host "  NASTAVITEV GESLA ZA RUSTDESK" -ForegroundColor Cyan
    Write-Host "=================================================`n" -ForegroundColor Cyan

    $RD_PW = $null
    while (-not $RD_PW -or $RD_PW.Length -lt 6 -or $RD_PW -match '\s') {
        $RD_PW = Read-Host "Vpisi geslo za RustDesk (min. 6 znakov, brez presledkov)"
        if ($RD_PW -and ($RD_PW.Length -lt 6 -or $RD_PW -match '\s')) {
            Write-Host "Geslo je prekratko ali vsebuje presledke." -ForegroundColor Yellow
        }
    }

    try { & $RD_EXE --password $RD_PW 2>$null | Out-Null } catch {}

    $RD_ID = $null
    for ($try = 0; $try -lt 15; $try++) {
        try { $RD_ID = (& $RD_EXE --get-id 2>$null) } catch {}
        if ($RD_ID) { break }
        Start-Sleep -Seconds 2
    }

    Write-Host "`n=================================================" -ForegroundColor Green
    Write-Host "  RustDesk ID:     $RD_ID" -ForegroundColor Green
    Write-Host "  RustDesk geslo:  $RD_PW" -ForegroundColor Green
    Write-Host "=================================================`n" -ForegroundColor Green
} else {
    Write-Host "`nRustDesk ni namescen - geslo/ID koraka ne morem izvesti." -ForegroundColor Red
}

Write-Host "Priprava koncana." -ForegroundColor Cyan
Read-Host "Pritisni Enter za konec"
