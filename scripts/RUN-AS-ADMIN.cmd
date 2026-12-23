@echo off
rem Double-click this file: it self-elevates (UAC) and runs fix-weasel-update.ps1.
rem Pass -Install to also download and silently install the latest Weasel:
rem   RUN-AS-ADMIN.cmd -Install
setlocal
net session >nul 2>&1
if %errorlevel% neq 0 (
  echo Requesting administrator privileges, please click YES in the UAC prompt...
  powershell -NoProfile -ExecutionPolicy Bypass -Command "Start-Process -FilePath '%~f0' -ArgumentList '%*' -Verb RunAs"
  exit /b
)
powershell -NoProfile -ExecutionPolicy Bypass -File "%~dp0fix-weasel-update.ps1" %*
echo.
echo Finished. Exit code: %errorlevel%
echo Log: %~dp0fix-weasel-update.log
pause
