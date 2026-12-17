@echo off
REM tests_all.bat - runs every SW7/SW8/SW9 combination for every k over JTAG (no reprogramming).
set QB=C:\altera_lite\25.1std\quartus\bin64
cd /d "%~dp0"
if exist logs\ALL_DONE2.txt del logs\ALL_DONE2.txt
"%QB%\quartus_stp.exe" -t board_tests_all.tcl > logs\tests_all.log 2>&1
echo exit=%errorlevel% > logs\ALL_DONE2.txt
echo Done. Results in logs\board_results_all.txt
pause
