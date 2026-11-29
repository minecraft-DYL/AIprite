@echo off
rem AIprite agent driver launcher - runs the Python bridge that talks to NVIDIA NIM
setlocal
set "DIR=%~dp0"
where python >nul 2>nul
if %errorlevel%==0 (
  python "%DIR%agent\aiprite_agent.py" %*
  goto :end
)
where py >nul 2>nul
if %errorlevel%==0 (
  py -3 "%DIR%agent\aiprite_agent.py" %*
  goto :end
)
echo [AIprite] Python 3 was not found on PATH.
echo Install Python 3.8+ from https://www.python.org/downloads/
echo (no pip packages needed - the driver uses only the standard library)
pause
:end
endlocal
