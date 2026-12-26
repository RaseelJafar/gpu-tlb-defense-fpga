@echo off
REM check_board_p9.bat - compares logs\board_results_p9.txt with the model and with MGPUSim (mgpusim_ref)
cd /d "%~dp0"
python tools\check_board_p9.py logs\board_results_p9.txt mgpusim_ref > logs\check_board_p9.txt 2>&1
type logs\check_board_p9.txt
pause
