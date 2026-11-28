@echo off
REM Zazene Remont.ps1 iz iste mape, brez rocnega urejanja Execution Policy.
REM Sama .ps1 skripta poskrbi za dvig na admin pravice, ce jih se nima.
REM
REM Opomba: skripta se ob prvem zagonu sama prekopira na fiksno lokacijo
REM (%ProgramData%\Remont-Workstation), zato lahko med remontom USB kljucek
REM s temi datotekami prestavite na naslednji racunalnik - ce je med potekom
REM potreben restart, se remont na tem racunalniku nadaljuje sam po prijavi.

title Remont delovne postaje
echo Zaganjam remont, to lahko traja precej casa (SFC, DISM, Windows Update, posodobitve)...
echo Ne zapiraj tega okna.
echo.

powershell -NoProfile -ExecutionPolicy Bypass -File "%~dp0Remont.ps1"

pause
