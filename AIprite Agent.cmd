@echo off
rem AIprite agent driver launcher (manual / CLI use).
rem Prefers the bundled Rust exe; falls back to the Python driver.
setlocal
set "DIR=%~dp0"
if exist "%DIR%agent\aiprite-agent.exe" (
  "%DIR%agent\aiprite-agent.exe" %*
  goto :end
)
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
echo [AIprite] The agent exe was not found and Python 3 is not installed.
echo Re-run install.bat, or build the driver:
echo   cd agent-rust ^&^& cargo build --release
pause
:end
endlocal
