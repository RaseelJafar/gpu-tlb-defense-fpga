@echo off
setlocal EnableDelayedExpansion
REM compile_all_p8.bat - Phase 8: compiles builds A (this folder), B (build_b, k4), C (build_c, k1) and D (build_d, k2).
REM It does NOT program the board.
set Q=C:\altera_lite\25.1std\quartus\bin64\quartus_sh.exe
cd /d "%~dp0"
if exist logs\ALL_DONE.txt del logs\ALL_DONE.txt
for %%D in (. build_b build_c build_d) do (
  pushd %%D
  if not exist logs mkdir logs
  if exist logs\DONE.txt del logs\DONE.txt
  "%Q%" --flow compile p8_gemm_replay > logs\compile.log 2>&1
  echo exit=!errorlevel! > logs\DONE.txt
  popd
)
echo done > logs\ALL_DONE.txt
echo All four builds compiled. Nothing was programmed onto the board.
