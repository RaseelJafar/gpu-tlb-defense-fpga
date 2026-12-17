@echo off
set QB=C:\altera_lite\25.1std\quartus\bin64
cd /d "%~dp0"
if exist logs\REPEAT_DONE.txt del logs\REPEAT_DONE.txt
"%QB%\quartus_stp.exe" -t repeat_p19.tcl > logs\repeat.log 2>&1
echo exit=%errorlevel% > logs\REPEAT_DONE.txt
