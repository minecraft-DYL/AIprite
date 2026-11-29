' aiprite-agent-hidden.vbs
' Launches agent\aiprite-agent.exe without a console window.
' The plugin calls this file; the agent finds its session from
' %APPDATA%\Aseprite\AIprite\bridge\current.json.
Option Explicit
Dim fso, shell, here, exe, args, i
Set fso = CreateObject("Scripting.FileSystemObject")
Set shell = CreateObject("WScript.Shell")
here = fso.GetParentFolderName(WScript.ScriptFullName)
exe = fso.BuildPath(here, "aiprite-agent.exe")

If Not fso.FileExists(exe) Then
  MsgBox "AIprite agent not found:" & vbCrLf & exe, 16, "AIprite"
  WScript.Quit 1
End If

args = ""
For i = 0 To WScript.Arguments.Count - 1
  args = args & " """ & WScript.Arguments(i) & """"
Next

' 0 = hidden window, False = do not wait
shell.Run """" & exe & """" & args, 0, False
