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

'Returns the substring from StartIndex up to, but excluding, EndIndex.
'Negative indices count back from the end. Omit EndIndex or pass 0 to include the rest of the string.
'Indices are clamped to the string bounds.
Public Sub SubString(s As String, StartIndex As Int, EndIndex As Int = 0) As String
	If StartIndex < 0 Then 
		StartIndex = Max(0, s.Length + StartIndex)
	Else
		StartIndex = Min(s.Length, StartIndex)
	End If
	If EndIndex <= 0 Then
		EndIndex = Max(0, s.Length + EndIndex)
	Else
		EndIndex = Min(s.Length, EndIndex)
	End If
	If EndIndex <= StartIndex Then Return ""
	Return s.SubString2(StartIndex, EndIndex)
End Sub

'Returns the names of files in Folder whose extensions match any entry in Extensions.
'Extensions are case-insensitive and may include a leading dot.
Public Sub ListFiles (Folder As String, Extensions As List) As List
	Dim ExtensionsSet As B4XSet = B4XCollections.CreateSet
	For Each ext As String In Extensions
		If ext.StartsWith(".") Then ext = ext.SubString(1)
		ExtensionsSet.Add(ext.ToLowerCase)
	Next
	Dim res As List = B4XCollections.CreateList
	For Each f As String In File.ListFiles(Folder)
		If File.IsDirectory(Folder, f) Then Continue
		Dim i As Int = f.LastIndexOf(".")
		If i > 0 And ExtensionsSet.Contains(f.SubString(i + 1).ToLowerCase) Then
			res.Add(f)
		End If
	Next
	Return res
End Sub
