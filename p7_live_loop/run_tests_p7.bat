@echo off
REM run_tests_p7.bat - Phase 7: runs the tests over JTAG on the design ALREADY on the board.
REM It does NOT program the board. Results: logs\board_results_p7.txt
set QB=C:\altera_lite\25.1std\quartus\bin64
cd /d "%~dp0"
if not exist logs mkdir logs
if exist logs\TESTS_DONE.txt del logs\TESTS_DONE.txt
"%QB%\quartus_stp.exe" -t board_tests_p7.tcl > logs\tests_p7.log 2>&1
echo tests_exit=%errorlevel% > logs\TESTS_DONE.txt
echo Done. Results in logs\board_results_p7.txt
