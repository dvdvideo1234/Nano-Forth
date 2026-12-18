@echo off
if "%~1"=="" (
    echo Грешка: Подайте име на файл без разширение. Пример: %~nx0 65TOKEN
    exit /b 1
)

set "NAME=%~1"
set "OUTFILE=OUT65.TXT"

if exist "%OUTFILE%" del "%OUTFILE%"
as65.exe -i -h0 -t -g -l%NAME%.lst -o%NAME%.bin %NAME%.ASM > %NAME%.OUT
