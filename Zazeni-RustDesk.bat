@echo off
REM Zazene Namesti-RustDesk.ps1 iz iste mape, brez rocnega urejanja Execution Policy.
REM Sama .ps1 skripta poskrbi za dvig na admin pravice, ce jih se nima.

title Priprava delovne postaje - RustDesk, Atera, slovenscina

powershell -NoProfile -ExecutionPolicy Bypass -File "%~dp0Namesti-RustDesk.ps1"

pause
