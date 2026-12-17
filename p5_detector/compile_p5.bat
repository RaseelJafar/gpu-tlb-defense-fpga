@echo off
REM compile_p5.bat - Phase 5: compiles the detector design. It does NOT program the board.
set Q=C:\altera_lite\25.1std\quartus\bin64\quartus_sh.exe
cd /d "%~dp0"
if not exist logs mkdir logs
if exist logs\DONE.txt del logs\DONE.txt
"%Q%" --flow compile p5_detector > logs\compile.log 2>&1
echo exit=%errorlevel% > logs\DONE.txt
echo Compile finished. Nothing was programmed onto the board.
pause
