@echo off
setlocal
"%SystemRoot%\System32\WindowsPowerShell\v1.0\powershell.exe" -NoLogo -NoProfile -STA -ExecutionPolicy RemoteSigned -File "%~dp0files\Deploy.ps1" -Mode Restore
set "rc=%errorlevel%"
if not "%rc%"=="0" pause
exit /b %rc%
