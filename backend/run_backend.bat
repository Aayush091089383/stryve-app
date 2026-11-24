@echo off
rem ---------------------------------------------------------------------------
rem Stryve backend launcher (Windows).
rem
rem Starts uvicorn from backend/venv, appends its output to logs\backend.log,
rem and restarts it 5 seconds after any exit (crash, OOM, manual kill), so the
rem API stays up for as long as this script runs.
rem
rem No --reload on purpose: the reloader spawns a child process and makes a
rem single-instance background service harder to stop cleanly.
rem ---------------------------------------------------------------------------
cd /d "%~dp0"
set PYTHON=%~dp0venv\Scripts\python.exe
set LOGDIR=%~dp0logs
if not exist "%LOGDIR%" mkdir "%LOGDIR%"

:loop
echo [%DATE% %TIME%] starting uvicorn on 0.0.0.0:8000 >> "%LOGDIR%\backend.log"
"%PYTHON%" -m uvicorn main:app --host 0.0.0.0 --port 8000 >> "%LOGDIR%\backend.log" 2>&1
echo [%DATE% %TIME%] uvicorn exited with code %ERRORLEVEL%; restarting in 5s >> "%LOGDIR%\backend.log"
timeout /t 5 /nobreak >nul
goto loop
