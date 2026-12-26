@echo off
REM run_tests_p11.bat - Phase 11: runs the tests over JTAG on the design ALREADY on the board.
REM It does NOT program the board. Results: logs\board_results_p11.txt
set QB=C:\altera_lite\25.1std\quartus\bin64
cd /d "%~dp0"
if not exist logs mkdir logs
if exist logs\TESTS_DONE.txt del logs\TESTS_DONE.txt
"%QB%\quartus_stp.exe" -t board_tests_p11.tcl > logs\tests_p11.log 2>&1
echo tests_exit=%errorlevel% > logs\TESTS_DONE.txt
echo Done. Results in logs\board_results_p11.txt
