@echo off

REM compile_p11.bat - Phase 11: compiles the Phase 11 design (re-key every k rounds + decoy on alarm). It does NOT program the board.

set Q=C:\altera_lite\25.1std\quartus\bin64\quartus_sh.exe

cd /d "%~dp0"

if not exist logs mkdir logs

if exist logs\DONE.txt del logs\DONE.txt

"%Q%" --flow compile p11_response > logs\compile.log 2>&1

echo exit=%errorlevel% > logs\DONE.txt

echo Compile finished. Nothing was programmed onto the board.

pause

