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
    - Med Windows Update krogom sproti izpisuje, kaj dejansko pocne (isce /
      prenasa X posodobitev / namesca X posodobitev / ...), tako da je na
      konzoli vidno, da ni obvisel, ne samo da "nekaj traja"; isti podatek
      (zadnja znana aktivnost) prebere tudi Preveri-Setup.ps1 oz. -ShowStatusOnly,
      ce skripta ravno takrat tece skrito (po restartu). Ce Windows Update
      vseeno stalno nagaja, ga lahko tehnik rocno preskoci s parametrom
      -SkipWindowsUpdate (korak se oznaci kot "preskocen", ostali koraki
      nadaljujejo).
    - Ce je po katerem koli krogu Windows Update potreben restart, se
      skripta registrira za samodejno nadaljevanje po restartu in racunalnik
      ponovno zazene; po restartu nadaljuje NATANCNO tam, kjer je ostala
      (vkljucno z nadaljevanjem Windows Update zank, ce jih se ni koncala).
      Ob vsakem restartu/prijavi se SAMODEJNO (brez rocnega posega) prikaze
      trenutno stanje - loceno, vidno opravilo "SetupWorkstation-Status" se
      sprozi ob prijavi v Windows in izpise, kateri koraki so koncani/se
      niso, ter zadnjo aktivnost Windows Update.
    - Skripta se ob prvem zagonu sama prekopira na fiksno lokacijo
      ($env:ProgramData\Setup-Workstation), zato lahko izvorno mapo
      (npr. Downloads ali USB) po zagonu prosto pobrisete/izklopite -
      nadaljevanje po restartu ne bo prizadeto
    - Ustvari obnovitveno tocko "naveza-YYYY-MM-dd"
    - Prenese in tiho namesti Atera RMM agent (namenoma takoj po obnovitveni
      tocki - da je racunalnik cim prej pod nadzorom/monitoringom, ne sele
      na koncu)
    - Nastavi power plan (brez spanja/ugašanja zaslona)
    - Namesti osnovne aplikacije (Chrome, Firefox, Adobe Acrobat Reader,
      7-Zip, Zoom) preko winget - z odpornim iskanjem winget.exe, ce
      nadaljevanje po restartu tece izven interaktivne uporabniske seje.
      Ce winget za kak program odpove, se (samo takrat, "leno") namesti
      Chocolatey in poskusi se enkrat preko njega - program se oznaci kot
      neuspel samo, ce odpovesta OBA nacina.
    - Nastavi/odpre privzeti PDF reader
    - Zazene DISM RestoreHealth + SFC /scannow
    - Nastavi slovensko tipkovnico/vnosni jezik in (ce mozno) sistemski jezik
    - Prenese in namesti RustDesk, nastavi streznik central.naveza.com in
      nacin stalnega gesla za VSE uporabniske profile na racunalniku
    - Omogoci namizni ikoni "Ta racunalnik" in uporabnikovo mapo ter doda
      namizne bliznjice do namescenih programov (s kopiranjem obstojece
      Start Menu bliznjice - brez tveganega rocnega pozicioniranja), v
      vrstnem redu, ki na svezem namizju priblizno posnema skupine
      (brskalniki, nato ostali programi)
    - Sele na koncu (edini interaktivni korak v celi skripti, in SAMO ce
      skripta tece VIDNO - na skritem samodejnem nadaljevanju po restartu
      se ta korak namenoma preskoci in izvede kasneje) vprasa za RustDesk
      geslo, izpise RustDesk ID in ga zapise v $env:Public\Desktop\RustDesk-ID.txt
      (brez gesla - geslo je samo izpisano na zaslon)
    - Vsak korak se oznaci kot "opravljen" SAMO ob dejanskem uspehu - ce
      kaksen korak spodleti, se ob ponovnem zagonu skripte poskusi znova
      (namesto da bi za vedno obtical kot "koncan", ceprav ni bil)
    - Skripta se POPOLNOMA POCISTI (scheduled task, state, dnevnik, izvorna
      .ps1/.bat, delovna kopija) SAMO, ce so VSI kljucni koraki (Windows
      Update, obnovitvena tocka, aplikacije, RustDesk namestitev+geslo,
      Atera) dejansko uspeli. Ce kaj ni uspelo, skripta NAMENOMA ostane na
      disku - poganjaj jo znova, dokler se ne izpise "Setup koncan" brez
      opozoril. (Slovenscina/ikone so "best effort" koraki in ne blokirajo
      tega pogoja.)
.OPOMBA
    RustDesk Address Book / prijava z racunom (podpora@naveza.com) ni del te
    skripte - za to bi bil potreben lasten RustDesk Server Pro (api-server),
    ki ga trenutno ni. Streznik za iskanje/relay (central.naveza.com) je
    nespremenjen - RustDesk se poveze preko ID-ja + stalnega gesla, ki ju ta
    skripta izpise na koncu.
.OPOMBA 2
    Pozeni preko Zazeni-Setup.bat, direktno v PowerShell kot Administrator,
    ali kot enovrsticnik (PowerShell kot Administrator):
      irm https://raw.githubusercontent.com/matic711/HelpDeskTool/main/Setup-NewWorkstation.ps1 | iex
    Dnevnik: $env:ProgramData\Setup-Workstation\setup.log

    Dodatni parametri (rocni zagon delovne kopije v $env:ProgramData\Setup-Workstation):
      -ShowStatusOnly      Samo prikaze trenutno stanje in konca (brez admin
                           pravic) - isto, kar se samodejno prikaze ob vsaki
                           prijavi; uporabno tudi za rocno preverjanje.
      -SkipWindowsUpdate   Preskoci Windows Update (oznaci kot "preskocen") -
                           uporabi, ce ta korak stalno nagaja na dolocenem
                           racunalniku in blokira ostale korake.
#>

param([switch]$ResumedByTask, [switch]$ShowStatusOnly, [switch]$SkipWindowsUpdate)

$ErrorActionPreference = "Continue"

# --- Nastavljive omejitve (varovalke proti "obviseli" namestitvi) ---
$taskName               = "SetupWorkstation-Resume"
$statusTaskName         = "SetupWorkstation-Status"
$stateDir               = "$env:ProgramData\Setup-Workstation"
$stateFile              = "$stateDir\state.json"
$logFile                = "$stateDir\setup.log"
$workingCopy            = "$stateDir\Setup-NewWorkstation.ps1"
$maxWindowsUpdateCycles = 6
$updateCycleTimeoutMin  = 120   # najvec toliko minut na en krog iskanja/namescanja posodobitev

# --- RustDesk streznik (nespremenjeno od prejsnje verzije) ---
$RD_HOST  = "central.naveza.com:21116"
$RD_RELAY = "central.naveza.com:21117"
$RD_KEY   = "IrCKMUYFSgExyIiUnZNUmusRtaXwwBwtZFQ0V4Pk74o="
# obrnjen base64 JSON-a z zgornjimi nastavitvami (API prazen), format "Izvozi nastavitve" - best effort, ni nujen
$RD_CFG   = "9JSPvRzNrBFNWBTUGpFd3J0d3hVY0J1c11WVOplbVlWS5hXRnNlRZVVTLNkcJJiOikXZrJCLiIiOikGchJCLicTMxEjM602bj5SY6Vmdh5mLsFmc05WZjJiOikXYsVmciwiI2ETMxIjOt92YuEmelZXYu5CbhJHduV2YiojI0N3boJye"
$RD_EXE   = "$env:ProgramFiles\RustDesk\rustdesk.exe"
$RD_SETUP = "$env:TEMP\rustdesk-setup.exe"

$AteraMsiUrl  = "https://raw.githubusercontent.com/matic711/HelpDeskTool/main/Atera-Agent.msi"
$AteraMsiPath = "$env:TEMP\Atera-Agent.msi"

# Ce poganjas skripto kot "irm <url> | iex" enovrsticnik (ni lokalne .ps1
# datoteke), se po tem URL-ju ponovno prenese ob dvigu na admin in ob
# prestavitvi na fiksno lokacijo - ce poganjas lokalno .ps1 datoteko, to ni potrebno.
$ScriptUrl = "https://raw.githubusercontent.com/matic711/HelpDeskTool/main/Setup-NewWorkstation.ps1"

# --- Samo prikaz stanja - brez admin pravic, brez spreminjanja cesarkoli ---
# To poklice "SetupWorkstation-Status" naloga (glej Register-StatusTask), ki
# se sprozi AtLogOn - zato se stanje po vsakem restartu/prijavi prikaze
# SAMODEJNO, brez da bi tehnik moral karkoli rocno pognati ali sploh vedeti
# za Preveri-Setup.ps1. Namensko "return" in ne "exit" - "exit" bi zaprl
# celotno powershell.exe okno kljub "-NoExit" v nalogi, "return" pa konca
# samo skripto in pusti okno odprto, da tehnik utegne prebrati izpis.
if ($ShowStatusOnly) {
    Write-Host "=================================================" -ForegroundColor Cyan
    Write-Host "  STANJE: Setup nove delovne postaje" -ForegroundColor Cyan
    Write-Host "=================================================`n" -ForegroundColor Cyan

    if (Test-Path $stateFile) {
        try {
            $s = Get-Content $stateFile -Raw | ConvertFrom-Json
            $steps = [ordered]@{
                "1  Windows Update"     = $s.WindowsUpdateDone
                "2  Obnovitvena tocka"  = $s.RestorePointDone
                "3  Atera"              = $s.AteraDone
                "4  Power plan"         = $s.PowerPlanDone
                "5  Aplikacije"         = $s.AppsDone
                "6  PDF default"        = $s.PdfDefaultDone
                "7  SFC/DISM"           = $s.SystemScanDone
                "8  Slovenscina"        = $s.SlovenscinaDone
                "9  RustDesk"           = $s.RustDeskDone
                "10 Namizne ikone"      = $s.IconsDone
                "11 RustDesk geslo"     = $s.RustDeskPwDone
            }
            foreach ($k in $steps.Keys) {
                if ($k -eq "1  Windows Update" -and $s.WindowsUpdateSkipped) {
                    Write-Host "[PRESKOCENO] $k (rocno, -SkipWindowsUpdate)" -ForegroundColor DarkYellow
                } elseif ([bool]$steps[$k]) {
                    Write-Host "[KONCANO]    $k" -ForegroundColor Green
                } else {
                    Write-Host "[SE NI]      $k" -ForegroundColor Yellow
                }
                if ($k -eq "5  Aplikacije" -and -not [bool]$steps[$k] -and $s.AppsFailedList) {
                    Write-Host "             -> Neuspesno: $($s.AppsFailedList)" -ForegroundColor Red
                }
                if ($k -eq "7  SFC/DISM" -and $s.SystemScanIssues) {
                    Write-Host "             -> Opozorilo: $($s.SystemScanIssues) (podrobnosti v CBS.log)" -ForegroundColor Red
                }
            }
            if ($null -ne $s.WindowsUpdateCycle) {
                Write-Host "`nWindows Update krog: $($s.WindowsUpdateCycle) / $maxWindowsUpdateCycles" -ForegroundColor Gray
            }
        } catch {
            Write-Host "State datoteke ni bilo mogoce prebrati (poskodovana?): $_" -ForegroundColor Red
        }
    } else {
        Write-Host "Ni state.json - setup se ni zacel na tem racunalniku, ali pa je ze uspesno koncal in se pobrisal." -ForegroundColor Green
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
        Get-ScheduledTask -TaskName $taskName -ErrorAction Stop | Out-Null
        Write-Host "CAKA NA RESTART: naloga za samodejno nadaljevanje po naslednjem zagonu JE registrirana." -ForegroundColor Yellow
    } catch {
        Write-Host "Ni cakajoce naloge za restart (trenutno ne caka na ponovni zagon)." -ForegroundColor Gray
    }

    Write-Host ""
    try {
        $running = Get-CimInstance Win32_Process -Filter "Name='powershell.exe'" -ErrorAction Stop |
            Where-Object { $_.CommandLine -match "Setup-NewWorkstation" -and $_.CommandLine -notmatch "ShowStatusOnly" }
        if ($running) {
            Write-Host "SKRIPTA RAVNO ZDAJ TECE (PID: $($running.ProcessId -join ', '))." -ForegroundColor Green
        } else {
            Write-Host "Skripta trenutno NE tece (mogoce caka na restart, je med restartom, ali je koncala)." -ForegroundColor Gray
        }
    } catch {}

    if (Test-Path $logFile) {
        Write-Host "`n--- Zadnjih 20 vrstic dnevnika ---" -ForegroundColor Cyan
        Get-Content -Path $logFile -Tail 20 -ErrorAction SilentlyContinue
    }

    Write-Host "`n=================================================" -ForegroundColor Cyan
    return
}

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
            WindowsUpdateDone    = $false
            WindowsUpdateCycle   = 0
            WindowsUpdateSkipped = $false
            RestorePointDone   = $false
            PowerPlanDone      = $false
            AppsDone           = $false
            AppsFailedList     = ""
            PdfDefaultDone     = $false
            SystemScanDone     = $false
            SystemScanIssues   = ""
            SlovenscinaDone    = $false
            RustDeskDone       = $false
            AteraDone          = $false
            IconsDone          = $false
            RustDeskPwDone     = $false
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
        WindowsUpdateDone    = $false
        WindowsUpdateCycle   = 0
        WindowsUpdateSkipped = $false
        RestorePointDone   = $false
        PowerPlanDone      = $false
        AppsDone           = $false
        AppsFailedList     = ""
        PdfDefaultDone     = $false
        SystemScanDone     = $false
        SystemScanIssues   = ""
        SlovenscinaDone    = $false
        RustDeskDone       = $false
        AteraDone          = $false
        IconsDone          = $false
        RustDeskPwDone     = $false
        OriginalScriptPath = $null
        OriginalBatPath    = $null
        RunAsUser          = "$env:USERDOMAIN\$env:USERNAME"
    }
}

# Ce je state.json ostal od starejse razlicice skripte brez novejsih polj
# (Slovenscina/RustDesk/Atera/ikone/geslo), jih dodaj - sicer bi $state.X = $true
# kasneje vrglo napako "property cannot be found", ker PSCustomObject (za
# razliko od Hashtable) ne dovoli dodajanja neobstojece lastnosti z navadnim =.
foreach ($prop in @('SlovenscinaDone', 'RustDeskDone', 'AteraDone', 'IconsDone', 'RustDeskPwDone', 'WindowsUpdateSkipped', 'AppsFailedList', 'SystemScanIssues')) {
    if (-not ($state.PSObject.Properties.Name -contains $prop)) {
        $state | Add-Member -NotePropertyName $prop -NotePropertyValue $false -Force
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

function Register-StatusTask {
    param([string]$RunAsUser)
    # "Best effort" - ce to spodleti, glavni resume task (ki dejansko
    # nadaljuje setup) ni prizadet, zato vedno klicemo iz try/catch tocke
    # Register-ResumeTask, nikoli pred njo. Locena naloga, ki SAMO prikaze
    # stanje (-ShowStatusOnly) - zato se po vsakem restartu/prijavi stanje
    # pokaze SAMODEJNO. AtLogOn + Interactive, ker AtStartup naloge (tudi
    # S4U) tecejo v neinteraktivni seji brez prikljucenega zaslona - tam
    # vidno okno ni mozno, ne glede na -WindowStyle.
    if (-not $RunAsUser) { return }
    try {
        $statusAction    = New-ScheduledTaskAction -Execute "powershell.exe" -Argument "-NoProfile -ExecutionPolicy Bypass -NoExit -File `"$workingCopy`" -ShowStatusOnly"
        $statusTrigger   = New-ScheduledTaskTrigger -AtLogOn -User $RunAsUser
        $statusPrincipal = New-ScheduledTaskPrincipal -UserId $RunAsUser -LogonType Interactive -RunLevel Limited
        $statusSettings  = New-ScheduledTaskSettingsSet -AllowStartIfOnBatteries -StartWhenAvailable
        Register-ScheduledTask -TaskName $statusTaskName -Action $statusAction -Trigger $statusTrigger -Principal $statusPrincipal -Settings $statusSettings -Force -ErrorAction Stop | Out-Null
        Write-Log "Status task (AtLogOn, samodejni prikaz stanja) registriran za '$RunAsUser'."
    } catch {
        Write-Log "Registracija status task-a ni uspela (ni kriticno): $_" "WARN"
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
        Register-StatusTask -RunAsUser $RunAsUser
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
                Register-StatusTask -RunAsUser $RunAsUser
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
    Unregister-ScheduledTask -TaskName $statusTaskName -Confirm:$false -ErrorAction SilentlyContinue
}

# --- Poganjanje kode v LOCENEM procesu (ne Start-Job!) s casovno omejitvijo ---
# Windows Update Agent COM API (Microsoft.Update.Session) se v navadnem
# Start-Job ozadnjem opravilu pogosto tiho ne inicializira pravilno (napacen
# COM apartment kontekst) - zato bi klici znotraj Start-Job lahko vrnili
# "nic" v vsakem krogu, ne da bi kdaj vrgli vidno napako. Resitev: pravi
# loceni powershell.exe proces (kot pri navadnem rocnem zagonu), ki ga
# nadzorujemo s Stop-Process, ce presega casovno omejitev.
function Invoke-IsolatedScript {
    param([string]$ScriptText, [int]$TimeoutSec, [string]$JobName = "Job", [string]$ProgressFile = $null)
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
        if ($ProgressFile) { Remove-Item -LiteralPath $ProgressFile -Force -ErrorAction SilentlyContinue }

        $proc = Start-Process powershell.exe -ArgumentList "-NoProfile -ExecutionPolicy Bypass -File `"$tempScript`"" -WindowStyle Hidden -PassThru

        # Namesto enega samega blokirajocega WaitForExit() za celotno casovno
        # omejitev, cakamo v kratkih 3s korakih in med njimi (ce je podan
        # -ProgressFile) sproti izpisemo novo vsebino - da je na konzoli vidno,
        # da proces dejansko nekaj pocne (isce/prenasa/namesca), ne da je obvisel.
        $elapsedSec = 0
        $lastSeen   = $null
        $exited     = $false
        while (-not $exited) {
            $exited = $proc.WaitForExit(3000)
            if ($exited) { break }
            $elapsedSec += 3
            if ($ProgressFile -and (Test-Path -LiteralPath $ProgressFile)) {
                try {
                    $cur = Get-Content -LiteralPath $ProgressFile -Raw -ErrorAction SilentlyContinue
                    if ($cur -and $cur -ne $lastSeen) {
                        $lastSeen = $cur
                        Write-Host "    -> $($cur.Trim())" -ForegroundColor DarkCyan
                        Write-Log "$JobName - napredek: $($cur.Trim())"
                    }
                } catch {}
            }
            if ($elapsedSec -ge $TimeoutSec) {
                Write-Log "'$JobName' presegel casovno omejitev ($TimeoutSec s) - prekinjam proces (PID $($proc.Id))." "WARN"
                try { Stop-Process -Id $proc.Id -Force -ErrorAction SilentlyContinue } catch {}
                Remove-Item -Path $tempScript, $resultFile -Force -ErrorAction SilentlyContinue
                if ($ProgressFile) { Remove-Item -LiteralPath $ProgressFile -Force -ErrorAction SilentlyContinue }
                return [PSCustomObject]@{ TimedOut = $true; Status = "TIMEOUT" }
            }
        }

        $status = "NO_RESULT"
        if (Test-Path $resultFile) {
            try { $status = (Get-Content $resultFile -Raw | ConvertFrom-Json).Status } catch {}
        }
        Remove-Item -Path $tempScript, $resultFile -Force -ErrorAction SilentlyContinue
        if ($ProgressFile) { Remove-Item -LiteralPath $ProgressFile -Force -ErrorAction SilentlyContinue }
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
$__progressFile = "$env:ProgramData\Setup-Workstation\wu-progress.txt"
function Write-WuProgress($msg) {
    try { Set-Content -LiteralPath $__progressFile -Value $msg -Encoding UTF8 -Force } catch {}
}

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
    Write-WuProgress "Prenasam $($toDownload.Count) posodobitev..."
    $downloader = $updateSession.CreateUpdateDownloader()
    $downloader.Updates = $toDownload
    $downloadResult = $downloader.Download()

    $toInstall = New-Object -ComObject Microsoft.Update.UpdateColl
    foreach ($u in $toDownload) { if ($u.IsDownloaded) { $toInstall.Add($u) | Out-Null } }

    if ($toInstall.Count -eq 0) {
        return "DOWNLOAD_FAILED (najdenih=$($searchResult.Updates.Count) downloadResultCode=$($downloadResult.ResultCode))"
    }
    Write-WuProgress "Namescam $($toInstall.Count) posodobitev (lahko traja dolgo, po koncu morda zahteva restart)..."
    $installer = $updateSession.CreateUpdateInstaller()
    $installer.Updates = $toInstall
    $installResult = $installer.Install()
    # ResultCode: 2=Succeeded, 3=SucceededWithErrors - oboje stejemo kot uspeh
    if ($installResult.ResultCode -eq 2 -or $installResult.ResultCode -eq 3) {
        return "INSTALLED (najdenih=$($searchResult.Updates.Count) namescenih=$($toInstall.Count) rebootRequired=$($installResult.RebootRequired))"
    }
    return "INSTALL_FAILED (resultCode=$($installResult.ResultCode) hresult=$($installResult.HResult))"
}

Write-WuProgress "Iscem posodobitve (lahko traja vec minut)..."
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
    Write-WuProgress "Iskanje preko Microsoft Update ni uspelo - poskusam osnovni Windows Update..."
    $updateSearcher = $updateSession.CreateUpdateSearcher()
    $searchResult = $updateSearcher.Search("IsInstalled=0 and IsHidden=0 and Type='Software'")
}

if (-not $searchResult -or $searchResult.Updates.Count -eq 0) {
    Write-WuProgress "Ni najdenih posodobitev."
    $__isoStatus = "NO_UPDATES"
} else {
    Write-WuProgress "Najdenih $($searchResult.Updates.Count) posodobitev."
    $__isoStatus = Install-PendingUpdates $searchResult
}

# Opcijske/gonilniske posodobitve: locen "best effort" prehod (drugacen Type
# v iskalnem kriteriju), ki ne sme vplivati na status zgoraj, ce spodleti.
try {
    Write-WuProgress "Iscem opcijske/gonilniske posodobitve..."
    $driverSearcher = $updateSession.CreateUpdateSearcher()
    try {
        $driverSearcher.ServerSelection = 3
        $driverSearcher.ServiceID = $svcId
    } catch {}
    $driverSearch = $driverSearcher.Search("IsInstalled=0 and IsHidden=0 and Type='Driver'")
    if ($driverSearch -and $driverSearch.Updates.Count -gt 0) {
        Write-WuProgress "Najdenih $($driverSearch.Updates.Count) opcijskih/gonilniskih posodobitev."
        Install-PendingUpdates $driverSearch | Out-Null
    }
} catch {}
Write-WuProgress "Krog koncan."
'@

function Invoke-WindowsUpdatePass {
    param([int]$TimeoutSec)
    $iso = Invoke-IsolatedScript -ScriptText $wuPassScript -TimeoutSec $TimeoutSec -JobName "WindowsUpdate-Pass" -ProgressFile "$stateDir\wu-progress.txt"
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

# --- Chocolatey - rezervni nacin namestitve, ce winget za kak program odpove ---
# Namensko "leno" - Chocolatey se namesti SAMO, ce in ko winget dejansko
# spodleti za vsaj en program (ne vnaprej), da se ne izgublja casa/prometa,
# ce winget itak vse namesti brez tezav.
function Install-Chocolatey {
    if (Get-Command choco.exe -ErrorAction SilentlyContinue) { return $true }
    try {
        Write-Host "   Nameščam Chocolatey (rezervni nacin namestitve)..." -ForegroundColor Yellow
        Set-ExecutionPolicy Bypass -Scope Process -Force
        [System.Net.ServicePointManager]::SecurityProtocol = [System.Net.ServicePointManager]::SecurityProtocol -bor 3072
        Invoke-Expression ((New-Object System.Net.WebClient).DownloadString('https://community.chocolatey.org/install.ps1'))
        # Osvezi PATH za to sejo iz Machine+User scope, da se choco.exe najde brez ponovnega odpiranja lupine.
        $env:Path = [System.Environment]::GetEnvironmentVariable("Path", "Machine") + ";" + [System.Environment]::GetEnvironmentVariable("Path", "User")
        $ok = [bool](Get-Command choco.exe -ErrorAction SilentlyContinue)
        if ($ok) { Write-Log "Chocolatey uspesno namescen." } else { Write-Log "Namestitev Chocolatey ni vrgla napake, a choco.exe se vseeno ni najde." "WARN" }
        return $ok
    } catch {
        Write-Log "Namestitev Chocolatey ni uspela: $_" "WARN"
        return $false
    }
}

# --- 1. Windows Update (v zankah, dokler ni "koncne verzije" ali dosezena omejitev) ---
if ($SkipWindowsUpdate -and -not $state.WindowsUpdateDone) {
    Write-Host "`n[1/10] Windows Update - PRESKOCENO (rocno, -SkipWindowsUpdate)." -ForegroundColor Yellow
    Write-Log "Windows Update rocno preskocen (-SkipWindowsUpdate)." "WARN"
    $state.WindowsUpdateDone    = $true
    $state.WindowsUpdateSkipped = $true
    Save-State
} elseif (-not $state.WindowsUpdateDone) {
    Write-Host "`n[1/10] Windows Update" -ForegroundColor Cyan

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
        } elseif ($wuHadError) {
            Write-Host "Ce Windows Update stalno nagaja, lahko ta korak preskocis z: `"$workingCopy`" -SkipWindowsUpdate" -ForegroundColor Yellow
        }
        Save-State
} else {
    Write-Host "`n[1/10] Windows Update ze opravljen - preskocim." -ForegroundColor DarkGray
}

# --- 2. Obnovitvena tocka ---
if (-not $state.RestorePointDone) {
    $restoreName = "naveza-" + (Get-Date -Format "yyyy-MM-dd")
    Write-Host "`n[2/10] Ustvarjam obnovitveno tocko: $restoreName" -ForegroundColor Cyan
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
    Write-Host "`n[2/10] Obnovitvena tocka ze ustvarjena - preskocim." -ForegroundColor DarkGray
}

# --- 3. Atera RMM agent - tiha namestitev (brez ikone, ozadnji agent) ---
# POMEMBNO (najden pravi bug): AteraDone se je prej postavil na $true
# BREZPOGOJNO, tudi ce je msiexec vrnil napako ali je prenos vrgel izjemo -
# zato bi skripta lahko "uspesno koncala in se pocistila", ceprav Atera
# dejansko sploh ni bil namescen. Zdaj se AteraDone postavi SAMO ob
# dejanskem uspehu (exit code 0/3010/1641 - vsi pomenijo uspeh, zadnja dva
# samo zahtevata kasnejsi restart).
if (-not $state.AteraDone) {
    Write-Host "`n[3/10] Namescam Atera agent..." -ForegroundColor Cyan
    try {
        Invoke-WebRequest -Uri $AteraMsiUrl -OutFile $AteraMsiPath -UseBasicParsing
        $proc = Start-Process msiexec.exe -ArgumentList "/i `"$AteraMsiPath`" /qn /norestart" -Wait -PassThru
        if ($proc.ExitCode -in @(0, 3010, 1641)) {
            Write-Host " -> Atera agent namescen." -ForegroundColor Green
            Write-Log "Atera agent namescen (exit code $($proc.ExitCode))."
            $state.AteraDone = $true
        } else {
            Write-Host " -> NAPAKA: namestitev Atera agenta je vrnila exit code $($proc.ExitCode) - poskusil bom znova ob naslednjem zagonu." -ForegroundColor Red
            Write-Log "Atera namestitev NEUSPESNA - exit code $($proc.ExitCode)." "ERROR"
        }
        Remove-Item -Path $AteraMsiPath -Force -ErrorAction SilentlyContinue
    } catch {
        Write-Host " -> NAPAKA pri namestitvi Atera agenta: $_" -ForegroundColor Red
        Write-Log "Napaka pri namestitvi Atera agenta: $_" "ERROR"
    }
    Save-State
} else {
    Write-Host "`n[3/10] Atera agent ze namescen - preskocim." -ForegroundColor DarkGray
}

# --- 4. Power plan ---
if (-not $state.PowerPlanDone) {
    Write-Host "`n[4/10] Nastavljam power plan (High performance, brez spanja)" -ForegroundColor Cyan
    powercfg /change monitor-timeout-ac 0
    powercfg /change standby-timeout-ac 0
    try { powercfg /setactive SCHEME_MIN } catch {}
    $state.PowerPlanDone = $true
    Save-State
    Write-Log "Power plan nastavljen."
} else {
    Write-Host "`n[4/10] Power plan ze nastavljen - preskocim." -ForegroundColor DarkGray
}

# --- 5. Namestitev aplikacij preko winget ---
if (-not $state.AppsDone) {
    Write-Host "`n[5/10] Namescam aplikacije preko winget" -ForegroundColor Cyan
    $winget = Get-WingetPath
    if (-not $winget) {
        Write-Host "winget ni na voljo v tem kontekstu - poskusil bom znova ob naslednjem zagonu skripte." -ForegroundColor Yellow
        Write-Log "winget ni bil najden - namestitev aplikacij NI oznacena kot koncana." "WARN"
    } else {
        try { & $winget source update | Out-Null } catch {}

        $apps = @(
            @{ Name = "Google Chrome";        WingetId = "Google.Chrome";              ChocoId = "googlechrome" },
            @{ Name = "Mozilla Firefox";      WingetId = "Mozilla.Firefox";            ChocoId = "firefox" },
            @{ Name = "Adobe Acrobat Reader"; WingetId = "Adobe.Acrobat.Reader.64-bit"; ChocoId = "adobereader" },
            @{ Name = "7-Zip";                WingetId = "7zip.7zip";                  ChocoId = "7zip" },
            @{ Name = "Zoom";                 WingetId = "Zoom.Zoom";                  ChocoId = "zoom" }
        )
        $anyAppFailed  = $false
        $failedAppNames = @()
        $chocoReady   = $null   # $null = se ni poskusal namestiti, (ne)namesci se samo ob prvi dejanski potrebi
        foreach ($app in $apps) {
            Write-Host " -> Namescam $($app.Name) (winget)..." -ForegroundColor Yellow
            try {
                & $winget install --id $($app.WingetId) --silent --accept-package-agreements --accept-source-agreements -e
                $exitCode = $LASTEXITCODE
            } catch {
                Write-Log "winget install $($app.WingetId) - nepricakovana napaka: $_" "ERROR"
                $exitCode = -1
            }
            Write-Log "winget install $($app.WingetId) -> exit code $exitCode"

            if ($exitCode -ne 0) {
                Write-Host "   winget ni uspel (exit $exitCode) - poskusam se preko Chocolatey..." -ForegroundColor Yellow
                if ($null -eq $chocoReady) { $chocoReady = Install-Chocolatey }
                $chocoExit = -1
                if ($chocoReady) {
                    try {
                        & choco.exe install $($app.ChocoId) -y --no-progress
                        $chocoExit = $LASTEXITCODE
                    } catch {
                        Write-Log "choco install $($app.ChocoId) - nepricakovana napaka: $_" "ERROR"
                    }
                    Write-Log "choco install $($app.ChocoId) -> exit code $chocoExit"
                } else {
                    Write-Log "Chocolatey ni na voljo - fallback za $($app.Name) preskocen." "WARN"
                }

                if ($chocoExit -eq 0) {
                    Write-Host "   $($app.Name) namescen preko Chocolatey." -ForegroundColor Green
                } else {
                    Write-Host "   $($app.Name) - winget IN Chocolatey nista uspela (glej dnevnik)." -ForegroundColor Red
                    $anyAppFailed = $true
                    $failedAppNames += $app.Name
                }
            }
        }
        # Zapisemo seznam neuspelih programov NEGLEDE na koncni izid - da je
        # v statusu (Preveri-Setup.ps1 / -ShowStatusOnly) vidno KATERI
        # konkretni programi manjkajo, ne samo da "Aplikacije" se niso koncane.
        $state.AppsFailedList = ($failedAppNames -join ", ")
        if ($anyAppFailed) {
            Write-Host "En ali vec programov se ni namestilo: $($state.AppsFailedList) - poskusil bom znova ob naslednjem zagonu skripte." -ForegroundColor Yellow
        } else {
            $state.AppsDone = $true
        }
    }
    Save-State
} else {
    Write-Host "`n[5/10] Aplikacije ze namescene - preskocim." -ForegroundColor DarkGray
}

# --- 6. Privzeti PDF reader = Adobe Acrobat Reader ---
if (-not $state.PdfDefaultDone) {
    Write-Host "`n[6/10] Nastavljam Adobe Acrobat Reader kot privzet PDF reader" -ForegroundColor Cyan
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
    Write-Host "`n[6/10] PDF default ze nastavljen - preskocim." -ForegroundColor DarkGray
}

# --- 7. DISM + SFC ---
# Korak sam po sebi ne blokira koncnega pogoja (ni nujno, da je popolnoma
# "cist" sistem pogoj za dostavo stranki), a NAMENOMA belezimo dejanske
# exit code-e namesto da bi tiho predpostavili uspeh - da je v statusu
# vedno jasno, ce je DISM/SFC javil tezavo (podrobnosti vedno v CBS.log).
if (-not $state.SystemScanDone) {
    Write-Host "`n[7/10] Zazenam DISM RestoreHealth + SFC /scannow (lahko traja 10-20 min)" -ForegroundColor Cyan
    Write-Log "Sistemski pregled (DISM+SFC) zacet."

    DISM /Online /Cleanup-Image /RestoreHealth
    $dismExit = $LASTEXITCODE
    sfc /scannow
    $sfcExit = $LASTEXITCODE

    if ($dismExit -ne 0 -or $sfcExit -ne 0) {
        $state.SystemScanIssues = "DISM exit=$dismExit, SFC exit=$sfcExit"
        Write-Host " -> Sistemski pregled koncan Z OPOZORILOM (DISM exit=$dismExit, SFC exit=$sfcExit) - podrobnosti v CBS.log." -ForegroundColor Yellow
        Write-Log "Sistemski pregled koncan Z OPOZORILOM - DISM exit=$dismExit SFC exit=$sfcExit (preveri CBS.log)." "WARN"
    } else {
        $state.SystemScanIssues = ""
        Write-Log "Sistemski pregled (DISM+SFC) koncan brez javljenih napak."
    }
    $state.SystemScanDone = $true
    Save-State
} else {
    Write-Host "`n[7/10] Sistemski pregled ze opravljen - preskocim." -ForegroundColor DarkGray
}

# --- 8. Slovenscina - sistemski jezik + tipkovnica ---
if (-not $state.SlovenscinaDone) {
    Write-Host "`n[8/10] Nastavljam slovensko tipkovnico in sistemski jezik..." -ForegroundColor Cyan
    try {
        $langList = New-WinUserLanguageList sl-SI
        Set-WinUserLanguageList -LanguageList $langList -Force -ErrorAction Stop
        Write-Host " -> Slovenska tipkovnica/vnosni jezik nastavljen." -ForegroundColor Green
        Write-Log "Slovenska tipkovnica nastavljena."
    } catch {
        Write-Host " -> Napaka pri nastavitvi tipkovnice: $_" -ForegroundColor Yellow
        Write-Log "Napaka pri tipkovnici: $_" "WARN"
    }
    try {
        Set-WinDefaultInputMethodOverride -InputTip "0424:00000424" -ErrorAction Stop
    } catch {}
    try {
        if (Get-Command Install-Language -ErrorAction SilentlyContinue) {
            Install-Language -Language sl-SI -ErrorAction Stop | Out-Null
            Set-SystemPreferredUILanguage sl-SI -ErrorAction Stop
            Write-Host " -> Slovenski sistemski jezik namescen (za popoln ucinek je potrebna odjava/restart)." -ForegroundColor Green
            Write-Log "Slovenski sistemski jezik namescen."
        } else {
            Write-Host " -> Install-Language ni na voljo na tej Windows razlicici - preskocim sistemski jezik." -ForegroundColor Yellow
            Write-Log "Install-Language ni na voljo." "WARN"
        }
    } catch {
        Write-Host " -> Namestitev slovenskega jezikovnega paketa ni uspela (morda ni interneta): $_" -ForegroundColor Yellow
        Write-Log "Namestitev jezikovnega paketa ni uspela: $_" "WARN"
    }
    $state.SlovenscinaDone = $true
    Save-State
} else {
    Write-Host "`n[8/10] Slovenscina ze nastavljena - preskocim." -ForegroundColor DarkGray
}

# --- 9. RustDesk - prenos, namestitev, konfiguracija za VSE uporabniske profile ---
if (-not $state.RustDeskDone) {
    Write-Host "`n[9/10] RustDesk" -ForegroundColor Cyan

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
            Write-Log "Prenos RustDesk ni uspel: $_" "ERROR"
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
        Write-Log "RustDesk namescen in konfiguriran."
        $state.RustDeskDone = $true
    } else {
        Write-Host " -> RustDesk ni namescen - poskusil bom znova ob naslednjem zagonu." -ForegroundColor Red
        Write-Log "RustDesk ni namescen." "WARN"
    }
    Save-State
} else {
    Write-Host "`n[9/10] RustDesk ze nastavljen - preskocim." -ForegroundColor DarkGray
}

# --- 10. Namizne ikone - "Ta racunalnik" + uporabnikova mapa + bliznjice namescenih programov ---
if (-not $state.IconsDone) {
    Write-Host "`n[10/10] Omogocam namizne ikone (Ta racunalnik, uporabnikova mapa, programi)..." -ForegroundColor Cyan
    try {
        $iconsPath = "HKCU:\Software\Microsoft\Windows\CurrentVersion\Explorer\HideDesktopIcons\NewStartPanel"
        New-Item -Path $iconsPath -Force -ErrorAction SilentlyContinue | Out-Null
        Set-ItemProperty -Path $iconsPath -Name "{20D04FE0-3AEA-1069-A2D8-08002B30309D}" -Value 0 -Type DWord -Force  # Ta racunalnik
        Set-ItemProperty -Path $iconsPath -Name "{59031a47-3f72-44a7-89c5-5595fe6b30ee}" -Value 0 -Type DWord -Force  # Uporabnikova mapa
        Write-Log "Namizne ikone (Ta racunalnik, uporabnikova mapa) omogocene."

        # Bliznjice do namescenih programov na namizje - SAMO s kopiranjem
        # ze obstojece Start Menu bliznjice (namestilni program jo skoraj
        # vedno naredi, tudi ko tiha/silent namestitev na namizje ne doda
        # nicesar) - NAMENOMA brez tocnih koordinat/pozicij (odvisno od
        # locljivosti/DPI, ni 100% zanesljivo). Namesto tega jih ustvarimo
        # v DOLOCENEM VRSTNEM REDU: na svezem/praznem namizju (nov
        # racunalnik - natanko nas primer) jih Windows samodejno zlozi v
        # mrezo po vrstnem redu nastajanja, zato "najprej brskalniki, nato
        # ostali programi" priblizno posnema zeleno razporeditev v
        # skupinah, brez ikakrsnega tveganja za sam izgled namizja.
        function Copy-StartMenuShortcutToDesktop {
            param([string]$NamePattern, [string]$DesktopName)
            try {
                $searchRoots = @(
                    "$env:ProgramData\Microsoft\Windows\Start Menu\Programs",
                    "$env:AppData\Microsoft\Windows\Start Menu\Programs"
                )
                $src = $null
                foreach ($root in $searchRoots) {
                    if (-not (Test-Path $root)) { continue }
                    $src = Get-ChildItem -Path $root -Filter "*.lnk" -Recurse -ErrorAction SilentlyContinue |
                        Where-Object { $_.BaseName -match $NamePattern } | Select-Object -First 1
                    if ($src) { break }
                }
                if (-not $src) { return $false }
                Copy-Item -LiteralPath $src.FullName -Destination (Join-Path "$env:Public\Desktop" "$DesktopName.lnk") -Force
                return $true
            } catch { return $false }
        }

        $shortcutGroups = @(
            @{ Pattern = "Chrome";          Label = "Google Chrome" },
            @{ Pattern = "Firefox";         Label = "Mozilla Firefox" },
            @{ Pattern = "Zoom";            Label = "Zoom" },
            @{ Pattern = "Acrobat";         Label = "Adobe Acrobat Reader" },
            @{ Pattern = "7-?Zip";          Label = "7-Zip File Manager" }
        )
        foreach ($g in $shortcutGroups) {
            if (Copy-StartMenuShortcutToDesktop -NamePattern $g.Pattern -DesktopName $g.Label) {
                Write-Log "Namizna bliznjica ustvarjena: $($g.Label)."
            } else {
                Write-Log "Namizne bliznjice za '$($g.Label)' ni bilo mogoce najti/ustvariti (morda ni namescen)." "WARN"
            }
        }

        Write-Host " -> Ikoni in bliznjice pripravljeni (natancno pozicijo po potrebi uredite rocno z vlecenjem)." -ForegroundColor Green

        Stop-Process -Name explorer -Force -ErrorAction SilentlyContinue
        Start-Sleep -Seconds 2
        Start-Process explorer.exe
    } catch {
        Write-Host " -> Opozorilo pri namiznih ikonah: $_" -ForegroundColor Yellow
        Write-Log "Napaka pri namiznih ikonah: $_" "WARN"
    }
    $state.IconsDone = $true
    Save-State
} else {
    Write-Host "`n[10/10] Namizne ikone ze omogocene - preskocim." -ForegroundColor DarkGray
}

# --- RustDesk geslo + ID - EDINI INTERAKTIVNI KORAK V CELI SKRIPTI, NAMENOMA NA KONCU ---
# POMEMBNO (najdeno na terenu): ce skripta ravno zdaj tece SKRITO (samodejno
# nadaljevanje po restartu, -ResumedByTask, -WindowStyle Hidden), Read-Host
# NIKOGAR ne more vprasati - v praksi se proces tiho obesi do
# ExecutionTimeLimit (6h), uporabniku pa je videti, kot da je ta korak
# "izpustila". Zato ta korak v skritem teku namerno PRESKOCIMO (ne
# poskusimo in ne oznacimo kot koncan) - izvede se ob naslednjem VIDNEM
# (rocnem) zagonu, ker spodnji $fullySucceeded namenoma caka nanj.
$needRustDeskPw = (Test-Path $RD_EXE) -and -not $state.RustDeskPwDone

if ($needRustDeskPw -and $ResumedByTask) {
    Write-Host "`nRustDesk geslo: skripta tece skrito (po restartu) - ta korak zahteva rocno prisotnost, zato ga preskakujem. Izvede se ob naslednjem rocnem zagonu." -ForegroundColor Yellow
    Write-Log "RustDesk geslo PRESKOCENO - skripta tece skrito (-ResumedByTask)." "WARN"
} elseif ($needRustDeskPw) {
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
    Write-Log "RustDesk ID=$RD_ID geslo nastavljeno."

    # Zapis ID-ja na javno namizje, da ne izgine, ko se okno/konzola zapre
    # ali ko se skripta ob koncu pocisti - NAMENOMA brez gesla (varnost).
    try {
        $rdNotePath = "$env:Public\Desktop\RustDesk-ID.txt"
        "RustDesk ID: $RD_ID`r`nNastavljeno: $(Get-Date -Format 'yyyy-MM-dd HH:mm:ss')`r`n(Geslo ni zapisano tukaj - je bilo samo izpisano na zaslon ob nastavitvi.)" |
            Set-Content -LiteralPath $rdNotePath -Encoding UTF8 -Force
        Write-Log "RustDesk ID zapisan v '$rdNotePath'."
    } catch {
        Write-Log "Zapis RustDesk ID na namizje ni uspel: $_" "WARN"
    }

    $state.RustDeskPwDone = $true
    Save-State
} elseif (-not (Test-Path $RD_EXE)) {
    Write-Host "`nRustDesk ni namescen - geslo/ID koraka ne morem izvesti." -ForegroundColor Red
}

# --- Povzetek + pogojno ciscenje ---
# RustDesk/Atera/RustDesk geslo so tu namensko kljucni (celoten smisel te
# skripte za IT ekipo), Slovenscina/ikone pa ostajata "best effort"
# (kozmeticno, odvisno od interneta/reboot-a za popoln ucinek) in ne
# blokirata ciscenja.
$fullySucceeded = $state.WindowsUpdateDone -and $state.RestorePointDone -and $state.AppsDone -and $state.RustDeskDone -and $state.AteraDone -and $state.RustDeskPwDone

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
    $wuStatusText = if ($state.WindowsUpdateSkipped) { "PRESKOCEN (rocno)" } else { $state.WindowsUpdateDone }
    Write-Host "Windows Update: $wuStatusText   Restore point: $($state.RestorePointDone)   Aplikacije: $($state.AppsDone)" -ForegroundColor Yellow
    Write-Host "Slovenscina: $($state.SlovenscinaDone)   RustDesk: $($state.RustDeskDone)   Atera: $($state.AteraDone)   Ikone: $($state.IconsDone)   RustDesk geslo: $($state.RustDeskPwDone)" -ForegroundColor Yellow
    if ($state.AppsFailedList) {
        Write-Host "Neuspesni programi: $($state.AppsFailedList)" -ForegroundColor Yellow
    }
    Write-Host "Skripta se NAMENOMA NI odstranila - nekaj ni v celoti uspelo." -ForegroundColor Yellow
    Write-Host "Podrobnosti: $logFile" -ForegroundColor Yellow
    Write-Host "Znova zazeni Zazeni-Setup.bat (ali to skripto v $stateDir), da poskusi neuspele korake se enkrat." -ForegroundColor Yellow
    Write-Log "Setup koncan Z OPOZORILI - ni se pocistil. WindowsUpdateDone=$($state.WindowsUpdateDone) RestorePointDone=$($state.RestorePointDone) AppsDone=$($state.AppsDone) RustDeskDone=$($state.RustDeskDone) AteraDone=$($state.AteraDone) RustDeskPwDone=$($state.RustDeskPwDone)" "WARN"
}
