B4J=true
Group=Default Group
ModulesStructureVersion=1
Type=Class
Version=10.7
@EndOfDesignText@
#Event: DragDropped
Sub Class_Globals
	Private DragAndDrop1 As DragAndDrop
	Public txtField As B4XFloatTextField
	Private xui As XUI
	Private mCallback As Object
	Private mEventName As String
	Public Enabled As Boolean = True
	Private mExtensions As List
End Sub

Public Sub Initialize (Callback As Object, EventName As String, Extensions As List, TextField As B4XFloatTextField)
	mCallback = Callback
	mEventName = EventName
	If Initialized(Extensions) Then
		mExtensions.Initialize
		For Each ext As String In Extensions
			If ext.StartsWith(".") = False Then ext = "." & ext
			mExtensions.Add(ext.ToLowerCase)
		Next
	End If
	DragAndDrop1.Initialize(Me)
	DragAndDrop1.MakeDragTarget(TextField.mBase, "DropTarget")
	txtField = TextField
End Sub


Sub DropTarget_DragEntered(e As DragEvent)
	Dim clr As Int
	If IsValidDropEvent(e) Then
		clr = xui.Color_Green
	Else
		clr = xui.Color_Red
	End If
	txtField.TextField.SetColorAndBorder(xui.Color_White, 4dip, clr, 0)
End Sub

Sub DropTarget_DragExited(e As DragEvent)
	txtField.TextField.SetColorAndBorder(xui.Color_White, 1dip, xui.Color_LightGray, 2dip)
End Sub

Sub DropTarget_DragOver(e As DragEvent)
	If IsValidDropEvent(e) Then e.AcceptTransferModes(TransferMode.COPY)
End Sub

Sub IsValidDropEvent(e As DragEvent) As Boolean
	If Enabled = False Then Return False
	If e.GetDragboard.HasFiles Then
		Dim files As List = e.GetDragboard.GetFiles
		Try
			If files.Size = 1 And File.Exists(files.get(0), "") Then
				For Each ext As String In mExtensions
					If files.Get(0).As(String).EndsWith(ext) Then Return True
				Next
			End If
			Return False
		Catch
			Log(LastException)
		End Try
	End If
	Return False
End Sub

Sub DropTarget_DragDropped(e As DragEvent)
	Dim filename As String = e.GetDragboard.GetFiles.Get(0)
	Try
		txtField.Text = filename
	Catch
		Log(LastException)
	End Try
	e.SetDropCompleted(True)
	CallSubDelayed(mCallback, mEventName & "_DragDropped")
End Sub