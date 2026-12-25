@echo off
setlocal EnableDelayedExpansion
REM compile_bd_p8.bat - Phase 8: compiles builds B (k4) and D (k2) only.
REM It does NOT program the board.
set Q=C:\altera_lite\25.1std\quartus\bin64\quartus_sh.exe
cd /d "%~dp0"
if exist logs\ALL_DONE.txt del logs\ALL_DONE.txt
for %%D in (build_b build_d) do (
  pushd %%D
  if not exist logs mkdir logs
  if exist logs\DONE.txt del logs\DONE.txt
  "%Q%" --flow compile p8_gemm_replay > logs\compile.log 2>&1
  echo exit=!errorlevel! > logs\DONE.txt
  popd
)
echo done > logs\ALL_DONE.txt
echo Builds B and D compiled. Nothing was programmed onto the board.
