@echo off
setlocal
set "DST=%APPDATA%\Aseprite\extensions\AIprite"
echo Removing %DST%
if exist "%DST%" rmdir /s /q "%DST%"
echo Extension removed. Bridge data kept in %APPDATA%\Aseprite\AIprite
echo (delete that folder too if you want a full wipe)
endlocal
