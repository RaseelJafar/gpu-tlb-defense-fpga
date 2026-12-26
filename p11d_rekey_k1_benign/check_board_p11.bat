@echo off
REM check_board_p11.bat - compares logs\board_results_p11.txt with the model (rom\expected11.json, golden\)
cd /d "%~dp0"
python tools\check_board_p11.py logs\board_results_p11.txt > logs\check_board_p11.txt 2>&1
type logs\check_board_p11.txt
pause
