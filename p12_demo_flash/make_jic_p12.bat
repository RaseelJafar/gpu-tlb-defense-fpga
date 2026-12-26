@echo off
REM make_jic_p12.bat - Phase 12: converts p12_demo.sof (= p11b k16, board-verified, checksum 0x07AB534B)
REM into p12_demo.jic for the DE1-SoC flash (EPCS128, flash loader 5CSEMA5). It does NOT program the board.
set C=C:\altera_lite\25.1std\quartus\bin64\quartus_cpf.exe
cd /d "%~dp0"
if not exist logs mkdir logs
if exist logs\JIC_DONE.txt del logs\JIC_DONE.txt
"%C%" -c -d EPCS128 -s 5CSEMA5 p12_demo.sof p12_demo.jic > logs\make_jic.log 2>&1
echo exit=%errorlevel% > logs\JIC_DONE.txt
echo Conversion finished. Nothing was programmed onto the board.
pause
