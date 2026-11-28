@echo off
rem ---------------------------------------------------------------------------
rem Stryve backend service launcher (Windows).
rem
rem Starts uvicorn from backend\venv, appends its own output AND uvicorn's
rem output to logs\backend.log, and restarts uvicorn 5 seconds after any exit
rem (crash, manual kill, OOM) so the API stays reachable for the Flutter app,
rem the web portal (/portal) and the ngrok tunnel.
rem
rem Called by start_hidden.vbs (hidden, at logon) and run_backend.bat (visible).
rem No --reload on purpose: the reloader spawns a child process and makes a
rem single-instance background service harder to stop cleanly.
rem ---------------------------------------------------------------------------
setlocal EnableExtensions
cd /d "%~dp0"

set "PYTHON=%~dp0venv\Scripts\python.exe"
set "LOGDIR=%~dp0logs"
set "LOG=%LOGDIR%\backend.log"
rem Launcher decisions go to their own file: cmd keeps backend.log open for the
rem lifetime of the server, so a second launcher cannot append to it and would
rem exit silently with no trace of why.
set "LLOG=%LOGDIR%\launcher.log"

if not exist "%LOGDIR%" mkdir "%LOGDIR%" >nul 2>&1

if not exist "%PYTHON%" (
    echo [%DATE% %TIME%] ERROR venv python missing: "%PYTHON%" >> "%LLOG%"
    exit /b 1
)

rem One instance only: if port 8000 is already listening, a second copy would
rem die with "address already in use" and sit in the restart loop forever.
netstat -ano | findstr ":8000" | findstr "LISTENING" >nul 2>&1
if not errorlevel 1 (
    echo [%DATE% %TIME%] port 8000 already listening - backend already running, launcher exits >> "%LLOG%"
    exit /b 0
)

:restart
echo [%DATE% %TIME%] starting uvicorn on 0.0.0.0:8000 >> "%LOG%"
"%PYTHON%" -m uvicorn main:app --host 0.0.0.0 --port 8000 >> "%LOG%" 2>&1
echo [%DATE% %TIME%] uvicorn exited with code %ERRORLEVEL%, restarting in 5s >> "%LLOG%"

rem ping instead of timeout: timeout fails when stdin is not an interactive console.
ping -n 6 127.0.0.1 >nul 2>&1
goto restart
