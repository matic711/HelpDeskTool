@echo off
REM Zazene Setup-NewWorkstation.ps1 iz iste mape, brez rocnega urejanja Execution Policy.
REM Sama .ps1 skripta poskrbi za dvig na admin pravice, ce jih se nima.
REM
REM Opomba: skripta se ob prvem zagonu sama prekopira na fiksno lokacijo
REM (%ProgramData%\Setup-Workstation), zato lahko to mapo (npr. Downloads
REM ali USB kljucek) po zagonu prosto izbrisete/odklopite - ce Windows
REM Update med potekom sprozi restart, se setup po restartu nadaljuje sam.

title Setup nove delovne postaje

powershell -NoProfile -ExecutionPolicy Bypass -File "%~dp0Setup-NewWorkstation.ps1"

pause
