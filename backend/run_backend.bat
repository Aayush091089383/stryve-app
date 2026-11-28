@echo off
rem Visible launcher for the Stryve backend.
rem Same behaviour as start_stryve.bat (log file + auto restart after a crash),
rem in a normal window so the output can be watched. Closing the window stops
rem the backend; the hidden launcher (start_hidden.vbs) does not.
call "%~dp0start_stryve.bat"
