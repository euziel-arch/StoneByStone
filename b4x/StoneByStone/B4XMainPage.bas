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

Public Sub Class_Globals
	Private Root As B4XView
	Private xui As XUI
	Private SplitPane1 As SplitPane
	Private splitVertical As SplitPane
	Private txtImageFile As B4XFloatTextField
	Private txtImageFileDD As DragDropFloatField
	Public Dialog As B4XDialog
	Private txtDialog As B4XFloatTextField
	Private txtLogs As B4XView
	Public AnotherProgressBar1 As AnotherProgressBar
	Public lblLogs As B4XView
	Private Settings As Map = CreateMap()
	
	Private btnBrowseImage As B4XView
	Public PythonManager As PythonManager 'ignore
	
	Type Model (Path As String, Name As String, Description As String, Scale As Double, _
		MinStoneSize As Int, MaxStoneSize As Int, DefaultScore As Double, JsonFile As String, TileStride As Int)
	Public Image As SBSImage
	Private fcPython, fcImage As FileChooser
	Private BasePanel As B4XView
	Public zoom As ZoomManager
	
	Public Objects As Map
	Public MenuItems As Map
	Private MenuBar1 As MenuBar
	Private ProgressBarCounter As Int
	
	Public StoneByStoneFolder As String
	Public Models As Map = CreateMap()
	
	
	Private pnlContent As B4XView
	Private btnReload As B4XView
	Public Const CONTENT_EMPTY = 0, CONTENT_SPLIT = 1, CONTENT_INFER = 2 As Int
	Public ContentMode As Int = CONTENT_EMPTY
	Public SplitTask As SplitTask 'ignore
End Sub

Public Sub Initialize
End Sub

'This event will be called once, before the page becomes visible.
Public Sub B4XPage_Created (Root1 As B4XView)
	StoneByStoneFolder = FindRootFolder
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
	End If
	SetTextFieldFontSizes(txtImageFile)
	Dialog.Initialize(Root)
	Dialog.Title = "StoneByStone"
	Dialog.BackgroundColor = xui.Color_White
	Dialog.ButtonsColor = xui.Color_White
	Dialog.BorderColor = xui.Color_Gray
	Dialog.ButtonsTextColor = 0xFF007DC3
	PythonManager.Start
	MenuItems.Initialize
	CollectMenuItems(MenuBar1.Menus)
	txtImageFileDD.Initialize(txtImageFile, Array("jpg", "png", "tif", "tiff"), "txtImageFileDD")
	SplitTask.Initialize
	UpdateState
	Sleep(0)
	txtLogs.RequestFocus
End Sub

Public Sub SetTextFieldFontSizes(txt As B4XFloatTextField)
	txt.LargeLabelTextSize = 13
	txt.SmallLabelTextSize = 12
	txt.Update
End Sub

Private Sub FindRootFolder As String
	Dim CurrentFolder As String = File.DirApp
	For i = 1 To 10
		If File.Exists(CurrentFolder, "models") And File.Exists(CurrentFolder, "python") Then
			Return CurrentFolder
		End If
		CurrentFolder = File.GetFileParent(CurrentFolder)
	Next
	ThrowException("Cannot find root folder.")
	Return ""
End Sub

Public Sub UpdateState
	If btnBrowseImage.Enabled = False And PythonManager.PythonReady And txtImageFile.Text = "" Then
		MyLog("Select image file.")
	End If
	btnBrowseImage.Enabled = PythonManager.PythonReady
	btnReload.Enabled = PythonManager.PythonReady and Initialized(Image)
	txtImageFileDD.Enabled = btnBrowseImage.Enabled
	MenuItems.Get("geotiff").As(MenuItem).Enabled = Image.ManualSetCRS And PythonManager.PythonReady
	MenuItems.Get("working_folder").As(MenuItem).Enabled = Image.WorkingFolder <> ""
	If ContentMode = CONTENT_EMPTY And Initialized(Image.Zones) Then
		ShowSplitTask
	Else if ContentMode = CONTENT_SPLIT Then
		If NotInitialized(Image.Zones) Then
			pnlContent.RemoveAllViews
			ContentMode = CONTENT_EMPTY
		Else
			SplitTask.UpdateState
		End If
	End If
End Sub


Private Sub B4XPage_Background
	If Initialized(PythonManager.Py) Then 
		PythonManager.ClosingProgram = True
		PythonManager.Py.KillProcess
	End If
End Sub

Private Sub MenuBar1_Action
	Dim Tag As String = Sender.As(MenuItem).Tag
	Select Tag
		Case "python_path"
			SelectPythonPath
		Case "geotiff"
			PythonManager.GenerateTiff(Image)
		Case "restart_python"
			PythonManager.Restart
		Case "working_folder"
			Dim fx As JFX
			fx.ShowExternalDocument(File.GetUri(Image.WorkingFolder, ""))
	End Select
End Sub

Private Sub ShowSplitTask
	ContentMode = CONTENT_SPLIT	
	SplitTask.EnterSplitTask(pnlContent)
End Sub

Private Sub SelectPythonPath
	Dim p As B4XView = xui.CreatePanel("")
	p.SetLayoutAnimated(0, 0, 0, 400, 100)
	p.LoadLayout("DialogChoosePath")
	Dim rs As Object = Dialog.ShowCustom(p, "Ok", "", "Cancel")
	txtDialog.Text = PythonManager.PythonPath
	txtDialog.HintText = "Python executable path (browse or drop file)"
	SetTextFieldFontSizes(txtDialog)
	txtDialog.Update
	Dim dd As DragDropFloatField
	dd.Initialize(txtDialog)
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
	Log(s)
	Sleep(0)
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
	End If
	Dim img As String = fcImage.ShowOpen(B4XPages.GetNativeParent(Me))
	If img = "" Then Return
	txtImageFile.Text = img
	LoadImage(img)
End Sub

Private Sub txtImageFileDD_DragDropped
	LoadImage(Sender.As(DragDropFloatField).txtField.Text)
End Sub


Private Sub btnReload_Click
	LoadImage(Image.FilePath)
End Sub

Private Sub LoadImage(Path As String)
	zoom.ClearBitmap
	Dim simg As SBSImage
	simg.Initialize(Path)
	Image = simg
	
	ShowIndeterminateProgress
	Wait For (PythonManager.LoadAndScaleImage(Image)) Complete (Success As Boolean)
	If Success And Initialized(Image.ScaledImage) Then
		MyLog("Image CRS: " & PythonManager.CrsCodeToDescription(Image.EPSG_Code))
		If Image.ScaleCM = 0 Then
			MyLog("Image scale unknown. Manually set scale.")
		Else
			MyLog($"Image scale: $1.3{Image.ScaleCM} cm / pixel"$)
		End If
		zoom.SetBitmap
	End If
	UpdateState
	HideProgress
End Sub



Public Sub ShowIndeterminateProgress
	ProgressBarCounter = ProgressBarCounter + 1
	If ProgressBarCounter = 1 Then
		AnotherProgressBar1.SetValueNoAnimation(100)
	End If
	AnotherProgressBar1.Visible = True
End Sub

Public Sub ShowProgressDeterminate
	ProgressBarCounter = ProgressBarCounter + 1
	If ProgressBarCounter = 1 Then
		AnotherProgressBar1.SetValueNoAnimation(5)
	End If
	AnotherProgressBar1.Visible = True
End Sub

Public Sub HideProgress (Reset As Boolean = False)
	ProgressBarCounter = Max(0, ProgressBarCounter - 1)
	If Reset Then ProgressBarCounter = 0
	If ProgressBarCounter = 0 Then
		AnotherProgressBar1.SetValueNoAnimation(0)
		AnotherProgressBar1.Visible = False
	End If
	lblLogs.Text = ""
End Sub

Private Sub CollectMenuItems(Items As List)
	For Each mi As MenuItem In Items
		If mi.Tag <> Null And mi.Tag <> "" Then MenuItems.Put(mi.Tag, mi)
		If mi Is Menu Then
			Dim mn As Menu = mi
			CollectMenuItems(mn.MenuItems)
		End If
	Next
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
