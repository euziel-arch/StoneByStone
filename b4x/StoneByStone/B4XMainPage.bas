B4A=true
Group=Default Group
ModulesStructureVersion=1
Type=Class
Version=9.85
@EndOfDesignText@

#Macro: Title, Export B4XPages, ide://run?File=%B4X%\Zipper.jar&Args=%PROJECT_NAME%.zip
'Create a local Python runtime:   ide://run?File=%WINDIR%\System32\Robocopy.exe&args=%B4X%\libraries\Python&args=Python&args=/E
'Open local Python shell: ide://run?File=%PROJECT%\Objects\Python\WinPython+Command+Prompt.exe
'Open global Python shell - make sure to set the path under Tools - Configure Paths. Do not update the internal package.
#IgnoreWarnings: 30
Public Sub Class_Globals
	Private Root As B4XView
	Private xui As XUI
	Private SplitPane1 As SplitPane
	Private splitVertical As SplitPane
	Private txtImageFile As B4XFloatTextField
	Private txtImageFileDD As DragDropFloatField
	Public Dialog As B4XDialog
	Private txtLogs As B4XView
	Public AnotherProgressBar1 As AnotherProgressBar
	Public lblLogs As B4XView
	Public Settings As Map = CreateMap()
	Private btnBrowseImage As B4XView
	Public PythonManager As PythonManager 'ignore
	Type Model (Path As String, Name As String, Description As String, Scale As Double, _
		MinStoneSize As Int, MaxStoneSize As Int, DefaultScore As Double, JsonFile As String, TileStride As Int, _
		ExampleImagePath As String, Version As Float)
	Public Image As SBSImage
	Private fcImage As FileChooser
	Private BasePanel As B4XView
	Public zoom As ZoomManager
	Public MenuItems As Map
	Private MenuBar1 As MenuBar
	Private ProgressBarCounter As Int
	Public Models As Map = CreateMap()
	Private pnlContent As B4XView
	Private btnReload As B4XView
	Public Const CONTENT_EMPTY = 0, CONTENT_SPLIT = 1, CONTENT_INFER = 2, CONTENT_PREVIOUS_DETECTION = 3, _
		CONTENT_PYTHON = 4 As Int
	Public ContentMode As Int = CONTENT_EMPTY
	Public SplitTask As SplitTask
	Public InferTask As InferTask
	Public ViewEditManager As ViewEditManager
	Private RecentFiles As RecentFilesManager
	Public PythonSettings As PythonSettings 'ignore
	Public AppFolder As String
	Public pnlImageFile As B4XView
	Public VersionFloat As Float = 0.96
	Public VersionString As String = "0.96 BETA"
	Public DDD As DDD
	Private fx As JFX
End Sub

Public Sub Initialize
End Sub

'This event will be called once, before the page becomes visible.
Public Sub B4XPage_Created (Root1 As B4XView)
	Root = Root1
	xui.SetDataFolder("StoneByStone")
	DDD.Initialize
	xui.RegisterDesignerClass(DDD)
	AppFolder = B4XFileUtils.Parent(B4XFileUtils.RealPath(File.DirApp))
	Log("AppFolder: " & AppFolder)
	If File.Exists(xui.DefaultFolder, "settings.txt") Then
		Settings = File.ReadString(xui.DefaultFolder, "settings.txt").As(JSON).ToMap
	End If
	Settings.Put("version", VersionFloat)
	B4XPages.GetNativeParent(Me).Icon = xui.LoadBitmap(File.DirAssets, "icon.png")
	B4XPages.GetNativeParent(Me).Stylesheets.Add(File.GetUri(File.DirAssets, "menu.css"))
	Root.LoadLayout("MainPage")
	B4XPages.SetTitle(Me, "StoneByStone")
	SplitPane1.LoadLayout("LeftPane")
	SplitPane1.LoadLayout("BasePanel")
	zoom.Initialize(BasePanel)
	splitVertical.LoadLayout("TopLeft")
	splitVertical.LoadLayout("logsLayout")
	RecentFiles.Initialize(Me, "RecentFiles", MenuBar1.Menus.Get(0))
	PythonSettings.Initialize
	ResetImage
	PythonManager.Initialize
	splitVertical.DividerPositions = Array As Double(0.7)
	
	SetTextFieldFontSizes(txtImageFile)
	Dialog.Initialize(Root)
	Dialog.Title = "StoneByStone"
	Dialog.BackgroundColor = xui.Color_White
	Dialog.ButtonsColor = xui.Color_White
	Dialog.BorderColor = xui.Color_Gray
	Dialog.ButtonsTextColor = 0xFF007DC3
	Dialog.BodyTextColor = 0xFF606060
	SetKeyboardHandling
	PythonManager.Start
	MenuItems.Initialize
	CollectMenuItems(MenuBar1.Menus)
	txtImageFileDD.Initialize(txtImageFile, Array("jpg", "png", "tif", "tiff", "jpeg"), "txtImageFileDD")
	SplitTask.Initialize
	InferTask.Initialize
	ViewEditManager.Initialize
	MenuItems.Get("python_shell").As(MenuItem).Visible = B4XFileUtils.IsWindows
	UpdateState
	ClearLogs
	Sleep(0)
	txtLogs.RequestFocus
	If PythonSettings.IsValidFast = False Then
		ConfigurePython
	End If
	zoom.ZoomPolygonOverlay1.MouseManager.pnl.RequestFocus
End Sub

Private Sub ResetImage
	Dim img As SBSImage
	img.Initialize("")
	Image = img
End Sub

Public Sub SetTextFieldFontSizes(txt As B4XFloatTextField)
	txt.LargeLabelTextSize = 13
	txt.SmallLabelTextSize = 12
	txt.Update
End Sub

Public Sub UpdateState
	If btnBrowseImage.Enabled = False And PythonManager.PythonReady And txtImageFile.Text = "" Then
		MyLog("Select image file.")
	End If
	btnBrowseImage.Enabled = PythonManager.PythonReady And Not(PythonManager.RunningTask)
	btnReload.Enabled = PythonManager.PythonReady And Image.Valid And Not(PythonManager.RunningTask)
	txtImageFileDD.Enabled = btnBrowseImage.Enabled
	MenuItems.Get("geotiff").As(MenuItem).Enabled = Image.ManualSetCRS And PythonManager.PythonReady And Not(PythonManager.RunningTask)
	MenuItems.Get("working_folder").As(MenuItem).Enabled = Image.Valid
	MenuItems.Get("previous_detection").As(MenuItem).Enabled = Image.PreviousDetectionValid And Not(PythonManager.RunningTask)
	MenuItems.Get("python_shell").As(MenuItem).Enabled = PythonSettings.IsValidFast Or PythonSettings.PythonExecutable <> ""
	If ContentMode = CONTENT_EMPTY And Initialized(Image.Zones) Then
		ShowSplitTask
	Else if ContentMode = CONTENT_SPLIT Then
		If NotInitialized(Image.Zones) Then
			SetContentEmpty
		Else
			SplitTask.UpdateState
		End If
	Else If ContentMode = CONTENT_INFER Then
		If Image.DetectionScale1 <= 0 Then
			SetContentEmpty
		Else
			InferTask.UpdateState
			ViewEditManager.UpdateState
		End If
	Else If ContentMode = CONTENT_PREVIOUS_DETECTION Then
		ViewEditManager.UpdateState
	Else If ContentMode = CONTENT_PYTHON And PythonSettings.IsValidFast Then
		SetContentEmpty
	End If
	RecentFiles.SetEnabled(btnBrowseImage.Enabled)
End Sub

Private Sub SetContentEmpty
	pnlContent.RemoveAllViews
	ContentMode = CONTENT_EMPTY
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
		Case "configure_python"
			ConfigurePython
		Case "geotiff"
			PythonManager.GenerateTiff(Image)
		Case "restart_python"
			PythonManager.Restart
		Case "python_shell"
			PythonSettings.PythonShell
		Case "working_folder"
			OpenFolder(Image.WorkingFolder)
		Case "previous_detection"
			SetContentEmpty
			ContentMode = CONTENT_PREVIOUS_DETECTION
			ShowDetection
		Case "about"
			ShowAbout		
	End Select
End Sub
Private Sub ShowAbout
	Dim p As B4XView = xui.CreatePanel("")
	p.SetLayoutAnimated(0, 0, 0, 400, 500)
	p.LoadLayout("About")
	DDD.GetViewByName(p, "Label2").Text = "Version: " & VersionString
	DDD.GetViewByName(p, "lblMoreInformation").As(Node).MouseCursor = fx.Cursors.HAND
	Dialog.ShowCustom(p, "OK")
End Sub
Public Sub ClearLogs
	txtLogs.Text = $"StoneByStone v${VersionString}
"$
End Sub

Public Sub OpenFolder (Folder As String)
	Dim sh As Shell
	Select B4XFileUtils.DetectOS
		Case B4XFileUtils.OS_WINDOWS
			sh.Initialize("", GetEnvironmentVariable("ComSpec", "cmd.exe"), _
                Array("/d", "/c", "start", QUOTE & QUOTE, "."))
			sh.WorkingDirectory = Folder
		Case B4XFileUtils.OS_MAC
			sh.Initialize("", "/usr/bin/open", Array(Folder))
		Case Else 'Linux
			sh.Initialize("", "xdg-open", Array(Folder))
	End Select
	sh.Run(-1)
End Sub

Private Sub ConfigurePython
	ContentMode = CONTENT_PYTHON
	PythonSettings.Enter(pnlContent)
End Sub

Public Sub ShowDetection
	Dim m As Map = Image.PreviousDetectionMeta
	zoom.EnterDetectionViewMode
	ViewEditManager.ViewDetection(m.Get("tiles_folder"), m.Get("shape_file"))
End Sub

Private Sub ShowSplitTask
	ContentMode = CONTENT_SPLIT	
	SplitTask.EnterSplitTask(pnlContent)
End Sub

Public Sub SplitTaskCompletedSucessfully
	ContentMode = CONTENT_INFER
	InferTask.Enter(pnlContent)
End Sub


Public Sub MyLog(s As String)
	txtLogs.Text = txtLogs.Text & s & CRLF
	If txtLogs.Text.Length > 5000 Then
		txtLogs.Text = txtLogs.Text.SubString(txtLogs.Text.Length - 4000)
	End If
	Log(s)
	Sleep(10)
	txtLogs.SelectionStart = txtLogs.Text.Length
End Sub

Public Sub SaveSettings
	File.WriteString(xui.DefaultFolder, "settings.txt", Settings.As(JSON).ToString)
End Sub

Private Sub btnBrowseImage_Click
	If NotInitialized(fcImage) Then
		fcImage.Initialize
		fcImage.SetExtensionFilter("Image files", Array("*.*"))
		If File.Exists(AppFolder, "example_tif") Then
			fcImage.InitialDirectory = File.Combine(AppFolder, "example_tif")
		End If
	End If
	If txtImageFile.Text <> "" Then
		fcImage.InitialDirectory = File.GetFileParent(txtImageFile.Text)
	End If
	Dim img As String = fcImage.ShowOpen(B4XPages.GetNativeParent(Me))
	If img = "" Then Return
	
	LoadImage(img)
End Sub

Private Sub txtImageFileDD_DragDropped
	LoadImage(Sender.As(DragDropFloatField).txtField.Text)
End Sub


Private Sub btnReload_Click
	LoadImage(Image.FilePath)
End Sub

Private Sub LoadImage(Path As String)
	SetContentEmpty
	txtImageFile.Text = Path
	If PythonManager.RunningTask = True Then
		PythonManager.Restart
		Sleep(1000)
		Do While PythonManager.PythonReady = False
			Sleep(500)
		Loop
	End If
	RecentFiles.AddFile(Path)
	RecentFiles.SaveList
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
		zoom.SetBitmapForScale
		If Image.PreviousDetectionValid Then
			MyLog("Previous detection available. Choose Tools - Show Previous Detection to load.")
		End If
	End If
	UpdateState
	HideProgress
End Sub

Private Sub RecentFiles_Click (Path As String)
	LoadImage(Path)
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

'Parameters: SelectedIndex as Int, 2 or more RadioButtons or ToggleButtons
'DesignerScript: {Class}.SetToggleGroup(0,RadioButton1,Radiobutton2)
Public Sub SetToggleGroup(DesignerArgs As DesignerArgs)
	If DesignerArgs.FirstRun = False Then Return
	Dim SelectedIndex As Int = DesignerArgs.Arguments.Get(0)
	Dim RBG As JavaObject
	RBG.InitializeNewInstance("javafx.scene.control.ToggleGroup",Null)
	For i = 1 To DesignerArgs.Arguments.Size - 1
		Dim RB As JavaObject = DesignerArgs.GetViewFromArgs(i)
		RB.RunMethod("setToggleGroup",Array(RBG))
		CSSUtils.SetStyleProperty(RB, "-fx-border-color", "#d9dee5")
		If i = 1 Then
			CSSUtils.SetStyleProperty(RB, "-fx-background-radius", "5 0 0 5")
			CSSUtils.SetStyleProperty(RB, "-fx-border-radius", "5 0 0 5")
			CSSUtils.SetStyleProperty(RB, "-fx-border-width", "1 0 1 1")
		Else If i = DesignerArgs.Arguments.Size - 1 Then
			CSSUtils.SetStyleProperty(RB, "-fx-background-radius", "0 5 5 0")
			CSSUtils.SetStyleProperty(RB, "-fx-border-radius", "0 5 5 0")
			CSSUtils.SetStyleProperty(RB, "-fx-border-width", "1")
		Else
			CSSUtils.SetStyleProperty(RB, "-fx-border-width", "1 0 1 1")
			CSSUtils.SetStyleProperty(RB, "-fx-border-radius", "0")
		End If
	Next
	If SelectedIndex < 0 Or SelectedIndex > DesignerArgs.Arguments.Size - 2 Then
		SelectedIndex = 0
	End If
End Sub

Public Sub Round3Digits(d As Double) As String
	If d > 100 Then
		Return NumberFormat2(d, 1, 0, 0, True)
	End If
	If d > 10 Then
		Return NumberFormat2(d, 1, 1, 0, False)
	End If
	Return NumberFormat2(d, 1, 2, 0, False)
End Sub

Private Sub lblMoreInformation_MouseClicked (EventData As MouseEvent)
	EventData.Consume
	Dim fx As JFX
	fx.ShowExternalDocument("https://stonebystone.net")
End Sub

Private Sub SetKeyboardHandling
	Dim Scene As JavaObject = Root.As(JavaObject).RunMethod("getScene")
	Dim Window As JavaObject = Scene.RunMethod("getWindow")
	Dim KeyEvent As JavaObject
	KeyEvent.InitializeStatic("javafx.scene.input.KeyEvent")
	Dim Handler As Object = Window.CreateEvent("javafx.event.EventHandler", "WindowKey", Null)
	Window.RunMethod("addEventFilter", Array(KeyEvent.GetField("KEY_PRESSED"), Handler))
	Window.RunMethod("addEventFilter", Array(KeyEvent.GetField("KEY_RELEASED"), Handler))
End Sub

Private Sub WindowKey_Event (MethodName As String, Args() As Object) As Object
	If Dialog.Visible Then
		Dim e As Event = Args(0)
		Dim KeyCode As JavaObject = e.As(JavaObject).RunMethod("getCode")
		Dim EventType As String = e.As(JavaObject).RunMethod("getEventType")
		Dim KeyName As String = KeyCode.RunMethod("name")
		If KeyName = "ESCAPE" Then
			If EventType = "KEY_PRESSED" Then
				Dialog.Close(xui.DialogResponse_Cancel)
			End If
			e.Consume
		Else If KeyName = "ALT" Or e.As(JavaObject).RunMethod("isAltDown") Or KeyCode.RunMethod("isFunctionKey") Then
			e.Consume
		End If
	End If
	Return Null
End Sub
