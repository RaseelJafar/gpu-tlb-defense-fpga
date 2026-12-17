@echo off
REM compile_all.bat - Phase 2: compiles the board test (T2) and the 3 cost variants (T3).
REM It only COMPILES. It does NOT program / upload anything to the FPGA.
setlocal
set Q=C:\altera_lite\25.1std\quartus\bin64\quartus_sh.exe
if not exist "%Q%" (
  echo Quartus not found at %Q%
  pause
  exit /b 1
)
cd /d "%~dp0"
if not exist logs mkdir logs
if exist logs\ALL_DONE.txt del logs\ALL_DONE.txt
echo start %date% %time% > logs\progress.txt

echo [1/4] board test p2_board_test ...
"%Q%" --flow compile p2_board_test > logs\1_board.log 2>&1
echo board  exit=%errorlevel% %time% >> logs\progress.txt

for %%V in (fixed linear affine) do (
  echo [cost] %%V ...
  pushd cost\%%V
  "%Q%" --flow compile cost_%%V > ..\..\logs\cost_%%V.log 2>&1
  popd
  echo %%V exit=done %time% >> logs\progress.txt
)

echo end %date% %time% >> logs\progress.txt
echo done > logs\ALL_DONE.txt
echo.
echo All compiles finished. Nothing was programmed onto the board.
pause
