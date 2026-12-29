@echo off
rem Open the shared cockpit in native tmux with Nu. The first argument names the tmux server.
setlocal
set "SERVER=%~1"
if "%SERVER%"=="" set "SERVER=main"
for %%I in ("%~dp0..\..\.config") do set "DOT=%%~fI"
set "NU_CONFIG_DIR=%DOT:\=/%/nushell"
set "PATH=%LOCALAPPDATA%\Programs\tmux\current;%LOCALAPPDATA%\Programs\nu\bin;C:\Program Files\Git\usr\bin;%PATH%"
if "%HOME%"=="" set "HOME=%USERPROFILE:\=/%"
set "ComSpec=C:\Program Files\Git\usr\bin\sh.exe"
tmux -L %SERVER% -f "%DOT:\=/%/tmux/tmux.conf" new-session -A -s main
