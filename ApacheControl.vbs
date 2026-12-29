Set WshShell = CreateObject("WScript.Shell")
Set fso = CreateObject("Scripting.FileSystemObject")

scriptDir = fso.GetParentFolderName(WScript.ScriptFullName)
psScript  = scriptDir & "\ApacheMonitor.ps1"

If fso.FileExists(psScript) Then
    WshShell.Run "powershell.exe -NoProfile -ExecutionPolicy Bypass -STA -WindowStyle Hidden -File """ & psScript & """", 0, False
Else
    MsgBox "Could not find ApacheMonitor.ps1 in:" & vbCrLf & scriptDir, vbCritical, "Apache Monitor"
End If

Set fso = Nothing
Set WshShell = Nothing