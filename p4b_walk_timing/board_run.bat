@echo off
REM board_run.bat - uploads p4b_walk_timing.sof to the FPGA, then runs the Phase 4b tests over JTAG.
REM Results: logs\board_results.txt
set QB=C:\altera_lite\25.1std\quartus\bin64
cd /d "%~dp0"
if not exist logs mkdir logs
if exist logs\BOARD_DONE.txt del logs\BOARD_DONE.txt
"%QB%\quartus_pgm.exe" -l > logs\cables.txt 2>&1
"%QB%\quartus_pgm.exe" -c "DE-SoC [USB-1]" -m JTAG -o "p;output_files\p4b_walk_timing.sof@2" > logs\program.log 2>&1
echo program_exit=%errorlevel% > logs\BOARD_DONE.tmp
"%QB%\quartus_stp.exe" -t board_tests.tcl > logs\tests.log 2>&1
echo tests_exit=%errorlevel% >> logs\BOARD_DONE.tmp
move /y logs\BOARD_DONE.tmp logs\BOARD_DONE.txt > nul
echo Done. Results in logs\board_results.txt
pause
