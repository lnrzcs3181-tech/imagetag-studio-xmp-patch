@echo off
setlocal
chcp 65001 >nul
powershell.exe -NoProfile -ExecutionPolicy Bypass -File "%~dp0install_patch.ps1" %*
set "RC=%ERRORLEVEL%"
echo.
if not "%RC%"=="0" (
    echo Patch installation failed. Review the message above.
) else (
    echo Patch installation completed. Restart ImageTag Studio if it was running.
)
pause
exit /b %RC%
