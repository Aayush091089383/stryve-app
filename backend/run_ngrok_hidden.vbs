' Stryve ngrok tunnel launcher - starts the public tunnel with NO visible window.
' Run this file (or its Startup shortcut) instead of opening a Command Prompt.
'
' Tunnel : https://bristle-displease-vertical.ngrok-free.dev  ->  http://localhost:8000
' Log    : C:\stryve_full_backup\campus_sync\backend\logs\ngrok.log
'
' To stop it: Task Manager -> Details -> end ngrok.exe
' (or: taskkill /F /IM ngrok.exe)
Option Explicit

Dim sh, fso, q, base, exe, url, runStr
Set sh = CreateObject("WScript.Shell")
Set fso = CreateObject("Scripting.FileSystemObject")

' Working directory must be the backend folder so relative paths resolve.
base = "C:\stryve_full_backup\campus_sync\backend"
sh.CurrentDirectory = base

If Not fso.FolderExists(base & "\logs") Then fso.CreateFolder(base & "\logs")

q = Chr(34)
exe = sh.ExpandEnvironmentStrings("%LOCALAPPDATA%") & "\ngrok\ngrok.exe"
url = "https://bristle-displease-vertical.ngrok-free.dev"

If Not fso.FileExists(exe) Then
  MsgBox "Stryve ngrok launcher cannot find ngrok.exe at:" & vbCrLf & exe & vbCrLf & vbCrLf & _
         "Install it (winget install ngrok.ngrok) or fix the path in this file.", 16, "Stryve ngrok"
  WScript.Quit 1
End If

' ngrok writes its own log file (--log <path>), so no cmd /c redirect is needed.
' The old form nested quotes inside cmd /c, which cmd mis-parsed the same way it
' did for start_stryve.bat.
runStr = q & exe & q & " http 8000 --url " & q & url & q & _
         " --log " & q & base & "\logs\ngrok.log" & q & " --log-format logfmt"

'   0     = hidden window (no console flashes on login)
'   False = do not wait for ngrok to exit (the launcher returns immediately)
sh.Run runStr, 0, False
