@echo off
cd /d "C:\stryve_full_backup\campus_sync\backend"
call venv\Scripts\activate.bat
venv\Scripts\python.exe -m uvicorn main:app --host 0.0.0.0 --port 8000
pause