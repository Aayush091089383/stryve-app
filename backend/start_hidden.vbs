' Stryve backend launcher - starts the FastAPI backend with NO visible window.
' Run this file (or the Startup shortcut) instead of opening a Command Prompt.
' Log: C:\stryve_full_backup\campus_sync\backend\logs\backend.log
Option Explicit

Dim sh, fso, q, base, bat, runStr
Set sh = CreateObject("WScript.Shell")
Set fso = CreateObject("Scripting.FileSystemObject")

base = "C:\stryve_full_backup\campus_sync\backend"
bat  = base & "\start_stryve.bat"
sh.CurrentDirectory = base

If Not fso.FolderExists(base & "\logs") Then fso.CreateFolder(base & "\logs")

If Not fso.FileExists(bat) Then
  MsgBox "Stryve backend launcher cannot find:" & vbCrLf & bat, 16, "Stryve backend"
  WScript.Quit 1
End If

' start_stryve.bat logs to logs\backend.log itself and restarts uvicorn if it
' exits, so this launcher only has to start it hidden.
'
' Do NOT wrap this in cmd /c with nested quotes: cmd keeps the inner quotes as
' part of the command name and fails with
'   '"start_stryve.bat"' is not recognized as an internal or external command
' which is what silently kept python.exe from starting.
q = Chr(34)
runStr = q & bat & q

' 0 = hidden window, False = do not wait for it to exit.
sh.Run runStr, 0, False
