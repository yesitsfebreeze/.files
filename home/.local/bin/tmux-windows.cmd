@echo off
rem Open the shared cockpit in native tmux with Nu. The first argument names the tmux server.
setlocal
set "SERVER=%~1"
if "%SERVER%"=="" set "SERVER=main"
for %%I in ("%~dp0..\..\.config") do set "DOT=%%~fI"
set "NU_CONFIG_DIR=%DOT:\=/%/nushell"
set "PATH=%LOCALAPPDATA%\Programs\tmux\current;%LOCALAPPDATA%\Programs\nu\bin;%LOCALAPPDATA%\Programs\ImageMagick;C:\Program Files\Git\usr\bin;%PATH%"
rem Always with slashes: tmux expands ~ to it and sh would eat backslashes.
if "%HOME%"=="" set "HOME=%USERPROFILE%"
set "HOME=%HOME:\=/%"
rem HOME as a tmux pattern: a colon would end it.
set "HOME_RE=%HOME::=.%"
rem Clients are called /dev/conN: Git's sh must not turn that into a file path.
set "MSYS2_ARG_CONV_EXCL=/dev/con"
set "ComSpec=C:\Program Files\Git\usr\bin\sh.exe"
rem ln -s makes links, never copies.
set "MSYS=winsymlinks:nativestrict"
for %%I in ("%~dp0..\..\..") do set "DOTFILES=%%~fI"
rem television runs its commands with SHELL. By name bash would be the WSL one in System32.
set "SHELL=%LOCALAPPDATA%\Programs\nu\bin\nu.exe"
set "TELEVISION_CONFIG=%DOT%\television"
set "NVIM_APPNAME=nvim-cockpit"
set "YAZI_CONFIG_HOME=%DOT%\yazi"
set "YAZI_FILE_ONE=C:\Program Files\Git\usr\bin\file.exe"
rem A new session starts where the last shell was, else in ~/dev, as tmux-main does.
set "START=%USERPROFILE%\dev"
if not exist "%START%\" set "START=%USERPROFILE%"
set "LAST="
if exist "%USERPROFILE%\.local\state\nushell\startdir.txt" set /p LAST=<"%USERPROFILE%\.local\state\nushell\startdir.txt"
if defined LAST if exist "%LAST%\" set "START=%LAST%"
tmux -L %SERVER% -f "%DOT:\=/%/tmux/tmux.conf" new-session -A -s main -c "%START:\=/%"
