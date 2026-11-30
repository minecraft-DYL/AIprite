@echo off
setlocal
rem ============================================================
rem  AIprite installer
rem  Copies the extension into Aseprite's USER extensions folder
rem  (%APPDATA%\Aseprite\extensions). Aseprite self-updates only
rem  replace the program files, never this folder - so the plugin
rem  survives every update. Re-run this script any time to repair.
rem ============================================================
set "SRC=%~dp0"
set "DST=%APPDATA%\Aseprite\extensions\AIprite"

echo Installing AIprite -^> %DST%
if not exist "%APPDATA%\Aseprite\extensions" mkdir "%APPDATA%\Aseprite\extensions"
if not exist "%DST%" mkdir "%DST%"
rem remove files from older layouts
if exist "%DST%\src" rmdir /s /q "%DST%\src"
for %%F in ("main.lua" "ui.lua" "tools.lua" "versions.lua" "bridge.lua" "executor.lua" "package.json" "tools_schema.json" "styles.json" "LICENSE") do (
  copy /y "%SRC%%%~F" "%DST%\%%~F" >nul
)
robocopy "%SRC%lib"   "%DST%\lib"   /E /NFL /NDL /NJH /NJS >nul
robocopy "%SRC%keys"  "%DST%\keys"  /E /NFL /NDL /NJH /NJS >nul
robocopy "%SRC%agent" "%DST%\agent" /E /NFL /NDL /NJH /NJS >nul
copy /y "%SRC%AIprite Agent.cmd" "%DST%\AIprite Agent.cmd" >nul

rem ---- Rust driver (preferred): single exe, no Python needed ----
if exist "%SRC%agent-rust\target\release\aiprite-agent.exe" (
  copy /y "%SRC%agent-rust\target\release\aiprite-agent.exe" "%DST%\agent\aiprite-agent.exe" >nul
  echo Bundled Rust agent: agent\aiprite-agent.exe
) else (
  if exist "%DST%\agent\aiprite-agent.exe" (
    echo Using existing Rust agent in %DST%\agent
  ) else (
    echo [warn] Rust agent not built - falling back to the Python driver.
    echo        Build it with:  cd agent-rust ^&^& cargo build --release
  )
)

if not exist "%APPDATA%\Aseprite\AIprite\config.json" (
  powershell -NoProfile -Command "$c=@{base_url='https://integrate.api.nvidia.com/v1';model='z-ai/glm-5.3-flash';vision_model='';key_file='';key_field='NVIDIA_API_KEY';api_key='';temperature=0.8;max_tokens=8192;reasoning_effort='low';max_iterations=40;screenshot_max_side=512;vision=$true;ws_port=18777;language='zh'}; if (Test-Path 'D:\key.jsonl'){$c.key_file='D:\key.jsonl'}; New-Item -ItemType Directory -Force -Path '%APPDATA%\Aseprite\AIprite' | Out-Null; [IO.File]::WriteAllText('%APPDATA%\Aseprite\AIprite\config.json', (ConvertTo-Json $c), (New-Object Text.UTF8Encoding($false)))"
  echo Default config written.
)

echo.
echo Done. If Aseprite is running, restart it (or press F5 in Edit-Scripts).
echo Open the panel:  View menu group "AIprite: AI Painter Panel"  or  Ctrl+Shift+A
echo The extension lives in %%APPDATA%% - Aseprite self-updates never touch it.
endlocal
