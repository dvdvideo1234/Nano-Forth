
@echo off
setlocal

if "%~1"=="" (
    echo Usage: CHECK filename
    exit /b 1
)

set "BASE=%~1"
set "DIR=%~dp0"
set "FILTERS=%DIR%FILTERS"

if not exist "%DIR%as65.exe" (
    echo ERROR: as65.exe not found
    exit /b 1
)

del "%BASE%.OUT" 2>nul

"%DIR%as65.exe" -i -h0 -t -g -l"%BASE%.lst" -o"%BASE%.bin" "%BASE%.ASM" > "%BASE%.OUT"

if errorlevel 1 (
    echo ERROR: AS65 failed. See "%BASE%.OUT"
    exit /b 1
)

py "%FILTERS%\NP_filt.py" < "%BASE%.ASM"
py "%FILTERS%\NP_odd.py" < "%BASE%.lst"
py "%FILTERS%\NP_DW.py" < "%BASE%.ASM"

endlocal

