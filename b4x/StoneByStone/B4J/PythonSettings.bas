B4J=true
Group=Default Group
ModulesStructureVersion=1
Type=Class
Version=10.7
@EndOfDesignText@
Sub Class_Globals
	Private xui As XUI
	Private mp As B4XMainPage
	Private btnBrowse As B4XView
	Private txtPath As B4XFloatTextField
	Public PythonExecutable As String
	Private valid As Boolean
	Private fc As FileChooser
	Private PIPPath As String
	Private btnRefresh As B4XView
	Public PythonCodeFolder As String
	Private mModelsFolder As String
	Private FolderChooser As DirectoryChooser
	Private txtModels As B4XFloatTextField
	Private txtBatchSize As B4XFloatTextField
	Private chkForceCPU As B4XView
	Public BatchSize As Int
	Public ForceCPU As Boolean
	Private bbInstructions As BBCodeView
	Public TextEngine As BCTextEngine
	Private urls As List
End Sub

Public Sub Initialize
	mp = B4XPages.MainPage
	TextEngine.Initialize(xui.CreatePanel(""))
	PythonCodeFolder = File.Combine(mp.AppFolder, "py_code")
	PythonExecutable = mp.Settings.GetDefault("python_exe", "")
	PIPPath = mp.Settings.GetDefault("pip_path", "")
	mModelsFolder = mp.Settings.GetDefault("models_folder", "")
	ForceCPU = mp.Settings.GetDefault("force_cpu", False)
	BatchSize = mp.Settings.GetDefault("batch_size", 2)
	valid = mp.Settings.GetDefault("python_valid", False)
	If File.Exists(PythonExecutable, "") = False Then
		valid = False
	End If
End Sub

Public Sub SaveSettings
	mp.Settings.Put("python_exe", PythonExecutable)
	mp.Settings.Put("python_valid", valid)
	mp.Settings.Put("models_folder", mModelsFolder)
	mp.Settings.Put("batch_size", BatchSize)
	mp.Settings.Put("force_cpu", ForceCPU)
	mp.Settings.Put("pip_path", PIPPath)
	mp.SaveSettings
End Sub

Public Sub Enter (BasePanel As B4XView)
	mp.pnlImageFile.Visible = False
	BasePanel.RemoveAllViews
	BasePanel.LoadLayout("PythonSettings")
	bbInstructions.TextEngine = TextEngine
	bbInstructions.sv.As(ScrollPane).SetVScrollVisibility("NEVER")
	mp.SetTextFieldFontSizes(txtModels)
	mp.SetTextFieldFontSizes(txtBatchSize)
	mp.SetTextFieldFontSizes(txtPath)
	Dim dd As DragDropFloatField
	dd.Initialize(txtPath)
	txtPath.Text = PythonExecutable
	txtModels.Text = mModelsFolder
	chkForceCPU.Checked = ForceCPU
	txtBatchSize.Text = BatchSize
	valid = False
	UpdateState
	If txtPath.Text = "" Then mp.MyLog("Set the path to python executable")
	mp.MyLog("Click on the Refresh button to complete configuration.")
End Sub



Private Sub UpdateState
	btnRefresh.Enabled = txtPath.Text <> ""
End Sub

Private Sub btnRefresh_Click
	CheckValid(PythonExecutable)
End Sub

Public Sub getModelsFolder As String
	If mModelsFolder = "" Then Return File.Combine(mp.AppFolder, "models")
	Return mModelsFolder
End Sub

Private Sub txtPath_TextChanged (Old As String, New As String)
	If New <> "" And New <> PythonExecutable Then
		CheckValid(New)
	End If
End Sub

Private Sub btnBrowse_Click
	If NotInitialized(fc) Then fc.Initialize
	If B4XFileUtils.DetectOS = B4XFileUtils.OS_WINDOWS Then
		fc.SetExtensionFilter("Python Executable", Array("python.exe"))
	End If
	txtPath.Text = ""
	Dim s As String = fc.ShowOpen(B4XPages.GetNativeParent(mp))
	If s <> "" Then txtPath.Text = s
End Sub


Private Sub btnModelsBrowse_Click
	If NotInitialized(FolderChooser) Then FolderChooser.Initialize
	If File.Exists(txtModels.Text, "") Then
		FolderChooser.InitialDirectory = txtModels.Text
	End If
	Dim s As String = FolderChooser.Show(B4XPages.GetNativeParent(mp))
	If s <> "" Then
		txtModels.Text = s
	End If
End Sub

Public Sub IsValidFast As Boolean
	Return valid
End Sub

Private Sub CheckValid (Path As String)
	valid = False
	bbInstructions.Text = ""
	mModelsFolder = txtModels.Text
	If IsNumber(txtBatchSize.Text) = False Then
		mp.MyLog("Invalid batch size. Setting batch size to 2")
		BatchSize = 2
	Else
		BatchSize = txtBatchSize.Text
	End If
	ForceCPU = chkForceCPU.Checked
	mp.ClearLogs
	If File.Exists(Path, "") = False Then
		mp.MyLog("Python executable not found.")
		Return
	End If
	If File.IsDirectory(getModelsFolder, "") = False Then
		mp.MyLog("Models folder not found.")
		Return
	End If
	mp.ShowIndeterminateProgress
	Wait For (RunSinglePython(Path, "import platform; print(platform.python_version())")) Complete (Output As String)
	If Regex.IsMatch("3\.1[234].*", Output) = False Then
		bbInstructions.Text = "Expected Python 3.12, 3.13, or 3.14. Version check returned: " & Output
		mp.MyLog(bbInstructions.Text)
		mp.HideProgress
		Return
	End If
	mp.MyLog("Python version: " & Output)
	Wait For (RunSinglePython(Path, "import sysconfig; print(sysconfig.get_path('scripts'))")) Complete (Output As String)
	If File.Exists(Output, "") Then
		PIPPath = Output
	End If
	If PythonExecutable <> Path Then
		PythonExecutable = Path
		SaveSettings
		UpdateState
		mp.UpdateState
	End If
	Wait For (RunSinglePython(Path, "import torch, torchvision; print(torch.__version__); print(torchvision.__version__)")) Complete (Output As String)
	If Output.StartsWith("Error") Then
		mp.MyLog("Failed to import torch or torchvision: " & Output)
		urls = B4XCollections.CreateList
		If B4XFileUtils.IsWindows Then
			urls.Add("pip install torch torchvision")
			urls.Add("pip install torch torchvision --index-url https://download.pytorch.org/whl/cu132")
			urls.Add("https://pytorch.org/get-started/additional-platforms/")
			bbInstructions.Text = $"PyTorch or torchvision is missing. Open Tools > Python Shell and follow the installation instructions below.

If you don't have a CUDA-compatible GPU, run:
${urls.Get(0)} [url="0"](copy to clipboard)[/url]

If your GPU supports CUDA 13.2, run:
${urls.Get(1)} [url="1"](copy to clipboard)[/url]

For older CUDA versions, see [url="2"]${urls.Get(2)}[/url]

Once the installation Is complete, click the Refresh button."$
		Else
			urls = Array("https://stonebystone.net")
			bbInstructions.Text = $"PyTorch or torchvision is missing. Follow installation instructions [url="0"]${urls.Get(0)}[/url] "$
		End If
		mp.HideProgress
		Return
	End If
	mp.MyLog("Torch and TorchVision found.")
	Wait For (RunSinglePython(Path, "from importlib.metadata import version; print(version('pyvips'))")) Complete (Output As String)
	If Output.StartsWith("Error") Then
		mp.MyLog("Could not verify pyvips: " & Output)
		If B4XFileUtils.IsWindows Then
			
		urls = Array($"pip install -r "${File.Combine(PythonCodeFolder, "requirements.txt")}""$)
		bbInstructions.Text =$"Open Tools > Python Shell and run :
${urls.Get(0)} [url="0"](copy to clipboard)[/url]
Click on the refresh button once complete."$
		Else
			urls = Array("https://stonebystone.net")
			bbInstructions.Text = $"Could not verify pyvips. Follow installation instructions [url="0"]${urls.Get(0)}[/url] "$
		End If
		mp.HideProgress
		Return
	End If
	valid = True
	mp.MyLog("Python configured properly.")
	UpdateState
	SaveSettings
	mp.PythonManager.RestartPython
	mp.pnlImageFile.Visible = True
	mp.HideProgress
	mp.UpdateState 'exit
End Sub


Private Sub bbInstructions_LinkClicked (URL As String)
	Dim fx As JFX
	Dim s As String = urls.Get(URL)
	If s.StartsWith("http") Then
		fx.ShowExternalDocument(s)
	Else
		fx.Clipboard.SetString(s)
		mp.MyLog("copied to clipboard: " & s)
	End If
End Sub

Public Sub PythonShell
	If B4XFileUtils.DetectOS = B4XFileUtils.OS_WINDOWS Then
		Dim sh As Shell
		sh.Initialize("", GetEnvironmentVariable("ComSpec", "cmd.exe"), _
    		Array("/d", "/c", "start", "cmd.exe", "/d"))
		sh.WorkingDirectory = File.GetFileParent(PythonExecutable)
		sh.SetEnvironmentVariables(CreateMap("PATH": sh.WorkingDirectory & ";" & PIPPath & ";" & GetEnvironmentVariable("PATH", "")))
		sh.Run(-1)
	End If
End Sub


Private Sub RunSinglePython(Path As String, Command As String) As ResumableSub
	Dim shl As Shell
	shl.InitializeDoNotHandleQuotes("shl", Path, Array("-c", Command))
	shl.Run(300000)
	Wait For (shl) shl_ProcessCompleted (Success As Boolean, ExitCode As Int, StdOut As String, StdErr As String)
	If Success And ExitCode = 0 Then
		Return StdOut.Trim
	Else
		Return "Error: " & StdErr
	End If
End Sub



