B4J=true
Group=Default Group
ModulesStructureVersion=1
Type=StaticCode
Version=10.7
@EndOfDesignText@
Sub Process_Globals
End Sub

'Replaces the file extension or adds one if the filename has none.
'NewExtension is the extension without the leading dot.
Public Sub ReplaceExtension(Path As String, NewExtension As String) As String
	Dim LastSeparator As Int = Max(Path.LastIndexOf("/"), Path.LastIndexOf("\"))
	Dim LastDot As Int = Path.LastIndexOf(".")
	If LastDot > LastSeparator + 1 Then
		Return Path.SubString2(0, LastDot + 1) & NewExtension
	End If
	Return Path & "." & NewExtension
End Sub

