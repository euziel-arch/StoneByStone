B4A=true
Group=Default Group
ModulesStructureVersion=1
Type=Class
Version=9.85
@EndOfDesignText@

#CustomBuildAction: after packager, %WINDIR%\System32\robocopy.exe, Python temp\build\bin\python /E /XD __pycache__ Doc pip setuptools tests

#Macro: Title, Export B4XPages, ide://run?File=%B4X%\Zipper.jar&Args=%PROJECT_NAME%.zip
'Create a local Python runtime:   ide://run?File=%WINDIR%\System32\Robocopy.exe&args=%B4X%\libraries\Python&args=Python&args=/E
'Open local Python shell: ide://run?File=%PROJECT%\Objects\Python\WinPython+Command+Prompt.exe
'Open global Python shell - make sure to set the path under Tools - Configure Paths. Do not update the internal package.
'ide://run?File=%B4J_PYTHON%\..\WinPython+Command+Prompt.exe

Sub Class_Globals
	Private Root As B4XView
	Private xui As XUI
	Private SplitPane1 As SplitPane
	Private splitVertical As SplitPane
	Private txtImageFile As B4XFloatTextField
	
	Private Dialog As B4XDialog
	Private txtDialog As B4XFloatTextField
	Private txtLogs As B4XView
	Private AnotherProgressBar1 As AnotherProgressBar
	Private lblLogs As B4XView
	Private Settings As Map = CreateMap()
	Private txtCRS As B4XFloatTextField
	Private btnCRS As B4XView
	Public crsSearch As B4XSearchTemplate
	Private btnBrowseImage As B4XView
	Private SelectedCRS As String
	Public PythonManager As PythonManager 'ignore
	Type SBSImage (Path As String, Size As Long, ScaleCM As Double, Width As Int, Height As Int, _
		Scaled As B4XBitmap, Left As Double, Top As Double, CRS As Int, ImageTime As Long, Hash As String, _
		WorkingFolder As String)
	Public Image As SBSImage
	Private fcPython, fcImage As FileChooser
	Private BasePanel As B4XView
	Private zoom As ZoomManager
	Private DragAndDrop1 As DragAndDrop
	Public Objects As Map
End Sub

Public Sub Initialize
	
End Sub

'This event will be called once, before the page becomes visible.
Private Sub B4XPage_Created (Root1 As B4XView)
	Root = Root1
	B4XPages.GetNativeParent(Me).Icon = xui.LoadBitmap(File.DirAssets, "icon.png")
	B4XPages.GetNativeParent(Me).Stylesheets.Add(File.GetUri(File.DirAssets, "menu.css"))
	Root.LoadLayout("MainPage")
	B4XPages.SetTitle(Me, "StoneByStone")
	xui.SetDataFolder("StoneByStone")
	SplitPane1.LoadLayout("LeftPane")
	SplitPane1.LoadLayout("BasePanel")
	zoom.Initialize(BasePanel)
	splitVertical.LoadLayout("TopLeft")
	splitVertical.LoadLayout("logsLayout")
	PythonManager.Initialize
	splitVertical.DividerPositions = Array As Double(0.7)
	If File.Exists(xui.DefaultFolder, "settings.txt") Then
		Settings = File.ReadString(xui.DefaultFolder, "settings.txt").As(JSON).ToMap
		PythonManager.PythonPath = Settings.GetDefault("python_path", "")
		SelectedCRS = Settings.GetDefault("crs", "")
		txtCRS.Text = SelectedCRS
	End If
	txtImageFile.LargeLabelTextSize = 13
	txtImageFile.SmallLabelTextSize = 12
	txtImageFile.Update
	txtImageFile.TextField.As(TextField).Editable = False
	txtCRS.TextField.As(TextField).Editable = False
	Dialog.Initialize(Root)
	Dialog.Title = "StoneByStone"
	Dialog.BackgroundColor = xui.Color_White
	Dialog.ButtonsColor = xui.Color_White
	Dialog.BorderColor = xui.Color_Gray
	Dialog.ButtonsTextColor = 0xFF007DC3
	PythonManager.Start
	UpdateState
	Sleep(0)
	txtLogs.RequestFocus
	DragAndDrop1.Initialize(Me)
	DragAndDrop1.MakeDragTarget(txtImageFile.mBase, "DropTarget")
	crsSearch.Initialize
End Sub

Public Sub UpdateState
	btnCRS.Enabled = PythonManager.PythonReady
	btnBrowseImage.Enabled = PythonManager.PythonReady
End Sub



Private Sub B4XPage_Background
	If Initialized(PythonManager.Py) Then PythonManager.Py.KillProcess
End Sub

Private Sub MenuBar1_Action
	Dim MenuText As String = Sender.As(MenuItem).Text
	Select MenuText
		Case "_Python Path"
			SelectPythonPath
	End Select
End Sub

Private Sub SelectPythonPath
	Dim p As B4XView = xui.CreatePanel("")
	p.SetLayoutAnimated(0, 0, 0, 400, 100)
	p.LoadLayout("DialogChoosePath")
	Dim rs As Object = Dialog.ShowCustom(p, "Ok", "", "Cancel")
	txtDialog.Text = PythonManager.PythonPath
	txtDialog.HintText = "Python executable path"
	txtDialog.Update
	Wait For (rs) Complete (Result As Int)
	If Result = xui.DialogResponse_Positive Then
		If File.Exists(txtDialog.Text, "") Then
			PythonManager.PythonPath = txtDialog.Text
			Settings.Put("python_path", PythonManager.PythonPath)
			SaveSettings
			If Initialized(PythonManager.Py) Then PythonManager.Py.KillProcess
		End If
	End If
End Sub



Private Sub btnDialogBrowse_Click
	If NotInitialized(fcPython) Then
		fcPython.Initialize
	End If
	If PythonManager.PythonPath <> "" Then fcPython.InitialDirectory = File.GetFileParent(PythonManager.PythonPath)
	Dim p As String = fcPython.ShowOpen(B4XPages.GetNativeParent(Me))
	If p <> "" Then
		txtDialog.Text = p
	End If
End Sub

Public Sub MyLog(s As String)
	txtLogs.Text = txtLogs.Text & s & CRLF
	If txtLogs.Text.Length > 5000 Then
		txtLogs.Text = txtLogs.Text.SubString(txtLogs.Text.Length - 4000)
	End If
	txtLogs.SelectionStart = txtLogs.Text.Length
End Sub

Private Sub SaveSettings
	File.WriteString(xui.DefaultFolder, "settings.txt", Settings.As(JSON).ToString)
End Sub

Private Sub btnBrowseImage_Click
	If NotInitialized(fcImage) Then
		fcImage.Initialize
		fcImage.SetExtensionFilter("Image files", Array("*.*"))
	End If
	If txtImageFile.Text <> "" Then
		fcImage.InitialDirectory = File.GetFileParent(txtImageFile.Text)
		fcImage.InitialFileName = File.GetName(txtImageFile.Text)
	End If
	Dim img As String = fcImage.ShowOpen(B4XPages.GetNativeParent(Me))
	If img = "" Then Return
	txtImageFile.Text = img
	LoadImage(img)
End Sub

Private Sub LoadImage(Path As String)
	Dim simg As SBSImage
	simg.Initialize
	simg.Path = Path
	simg.Size = File.Size(Path, "")
	simg.ImageTime = File.LastModified(Path, "")
	simg.Hash = CalcHash(simg)
	Image = simg
	MyLog($"Loading: ${simg.Path}"$)
	simg.WorkingFolder = File.Combine(File.GetFileParent(Image.Path), "SBS")
	File.MakeDir(simg.WorkingFolder, "")
	ShowIndeterminateProgress
	Wait For (PythonManager.LoadAndScaleImage(Image)) Complete (Success As Boolean)
	If Success And Initialized(Image.Scaled) Then
		If Image.CRS <> 0 Then 
			txtCRS.Text = "EPSG:" & Image.CRS
			MyLog("Image CRS: " & txtCRS.Text)
		End If
		If Image.ScaleCM = 0 Then
			MyLog("Image scale unknown. Manually set scale.")
		Else
			MyLog($"Image scale: $1.3{Image.ScaleCM} cm / pixel"$)
		End If
		zoom.SetBitmap
	End If
	HideProgress
End Sub

Private Sub CalcHash (img As SBSImage) As String
	Dim s As String = img.Path & img.ImageTime
	Dim hash As Int = s.As(JavaObject).RunMethod("hashCode")
	Dim bc As ByteConverter
	s = bc.HexFromBytes(bc.IntsToBytes(Array As Int(hash)))
	Return s
End Sub


Public Sub ShowIndeterminateProgress
	AnotherProgressBar1.SetValueNoAnimation(100)
	AnotherProgressBar1.Visible = True
End Sub

Public Sub HideProgress
	AnotherProgressBar1.Visible = False
End Sub

Private Sub btnCRS_Click
	If NotInitialized(crsSearch.AllItems) Or crsSearch.AllItems.Size = 0 Then
		ShowIndeterminateProgress
		Wait For (PythonManager.FillCRS) Complete (Success As Boolean)
		HideProgress
	End If
	Dim TextColor As Int = 0xFF5B5B5B
	crsSearch.Resize(600, 400)
	crsSearch.SearchField.TextField.TextColor = TextColor
	crsSearch.SearchField.NonFocusedHintColor = TextColor
	crsSearch.CustomListView1.sv.ScrollViewInnerPanel.Color = 0xFFDFDFDF
	crsSearch.CustomListView1.sv.Color = Dialog.BackgroundColor
	crsSearch.CustomListView1.DefaultTextBackgroundColor = xui.Color_White
	crsSearch.CustomListView1.DefaultTextColor = TextColor
	If crsSearch.SearchField.lblV.IsInitialized Then crsSearch.SearchField.lblV.TextColor = TextColor
	If crsSearch.SearchField.lblClear.IsInitialized Then crsSearch.SearchField.lblClear.TextColor = TextColor
	Dim rs As Object = Dialog.ShowTemplate(crsSearch, "", "", "Cancel")
	Wait For (rs) Complete (Result As Int)
	If Result = xui.DialogResponse_Positive Then
		txtCRS.Text = crsSearch.SelectedItem
		SelectedCRS = txtCRS.Text
		MyLog("Selected CRS: " & SelectedCRS)
		Settings.Put("crs", SelectedCRS)
		SaveSettings
		UpdateState
	End If
End Sub



Private Sub btnScale_Click
	
End Sub

Sub DropTarget_DragEntered(e As DragEvent)
	Dim clr As Int
	If IsValidDropEvent(e) Then
		clr = xui.Color_Green
	Else
		clr = xui.Color_Red
	End If
	txtImageFile.TextField.SetColorAndBorder(xui.Color_White, 4dip, clr, 0)
End Sub

Sub DropTarget_DragExited(e As DragEvent)
	txtImageFile.TextField.SetColorAndBorder(xui.Color_White, 1dip, xui.Color_LightGray, 2dip)
End Sub

Sub DropTarget_DragOver(e As DragEvent)
	If IsValidDropEvent(e) Then e.AcceptTransferModes(TransferMode.COPY)
End Sub

Sub IsValidDropEvent(e As DragEvent) As Boolean
	If e.GetDragboard.HasFiles Then
		Dim files As List = e.GetDragboard.GetFiles
		Try
			If files.Size = 1 And File.Exists(files.get(0), "") Then
				Return btnBrowseImage.Enabled
			End If
		Catch
			Log(LastException)
		End Try
	End If
	Return False
End Sub

Sub DropTarget_DragDropped(e As DragEvent)
	Dim filename As String = e.GetDragboard.GetFiles.Get(0)
	Try
		txtImageFile.Text = filename
	Catch
		Log(LastException)
	End Try
	e.SetDropCompleted(True)
	LoadImage(filename)
End Sub