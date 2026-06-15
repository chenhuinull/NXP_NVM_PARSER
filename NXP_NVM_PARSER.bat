@echo off
chcp 65001 >nul
setlocal

set "SCRIPT_DIR=%~dp0"
set "HEX_FILE=%~1"

if "%HEX_FILE%"=="" (
    echo ========================================
    echo   NXP NVM Flash Parser
    echo ========================================
    echo.
    echo Usage: Drag a .hex file onto this .bat file
    echo   or run: Drag_Hex_Here.bat "path\to\file.hex"
    echo.
    pause
    exit /b 1
)

if not exist "%HEX_FILE%" (
    echo [ERROR] File not found: "%HEX_FILE%"
    pause
    exit /b 1
)

for %%F in ("%HEX_FILE%") do set "FILENAME=%%~nF"
set "OUTPUT=%SCRIPT_DIR%XXDS_NVM_REPORT.md"

rem Parse NVM address range from NVM_CONFIG.json
for /f "delims=" %%a in ('powershell -ExecutionPolicy Bypass -Command "& { $cfg=Get-Content '%SCRIPT_DIR%NVM_CONFIG.json' -Raw|ConvertFrom-Json; Write-Output ('-NvmStart {0} -NvmEnd {1}' -f $cfg.NvmStart,$cfg.NvmEnd) }"') do set "ADDR_ARGS=%%a"

echo ========================================
echo   NXP NVM Flash Parser
echo ========================================
echo.
echo Input:  %HEX_FILE%
echo Output: %OUTPUT%
if defined ADDR_ARGS echo NVM:    %ADDR_ARGS%
echo.

powershell -ExecutionPolicy Bypass -File "%SCRIPT_DIR%NXP_NVM_PARSER.ps1" "%HEX_FILE%" -Output "%OUTPUT%" %ADDR_ARGS%

echo.
echo ========================================
echo Done! Press any key to exit...
pause >nul
