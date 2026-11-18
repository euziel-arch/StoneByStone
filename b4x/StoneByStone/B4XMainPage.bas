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
	Public Py As PyBridge
	Private sbs As PyWrapper
	Private config As PyWrapper
End Sub

Public Sub Initialize
	
End Sub

'This event will be called once, before the page becomes visible.
Private Sub B4XPage_Created (Root1 As B4XView)
	Root = Root1
	Root.LoadLayout("MainPage")
	Py.Initialize(Me, "Py")
	Dim opt As PyOptions = Py.CreateOptions("Python/python/python.exe")
	opt.PythonPath = "D:\StoneByStone\python"
	Py.Start(opt)
	Wait For Py_Connected (Success As Boolean)
	If Success = False Then
		LogError("Failed to start Python process.")
		Return
	End If
	sbs = Py.ImportModule("sbs_main")
	config = Py.ImportModule("HU.config")
	config.GetField("config").SetField("models_folder", "D:\StoneByStone\models")
	Infer
	For i = 1 To 100
		Py.WrapObject("test").Print("testing:", i)
		Sleep(1000)
	Next
	
End Sub

Private Sub Infer
'	Dim args As List = B4XCollections.CreateList
'	args.Add("create_tiles")
'	args.Add("-input")
'	args.Add("D:\temp\rugum_ell_hiri_transparent_mosaic_group1.tfw")
'	args.Add("-stone_detection_scales")
'	args.Add("0.04")
'	Wait For (sbs.RunAwait("process_args_from_b4j", Array(args))) Complete (Result As PyWrapper)
'	Log(Result.IsSuccess)
'	Log("complete")
	
	Dim args As List = B4XCollections.CreateList
	args.Add("infer")
	args.Add("-input")
	args.Add("D:\temp\rugum_ell_hiri_transparent_mosaic_group1.tfw")
	args.Add("-stone_detection_scales")
	args.Add("0.04")
	args.Add("-force_cpu")
	Wait For (sbs.RunAwait("process_args_from_b4j", Array(args))) Complete (Result As PyWrapper)
	Log(Result.IsSuccess)
	Log("complete")
End Sub



Private Sub B4XPage_Background
	Py.KillProcess
End Sub

Private Sub Py_Disconnected
	Log("PyBridge disconnected")
	Sleep(1000)
	
End Sub

Private Sub PrintPythonVersion
	Dim version As PyWrapper = Py.ImportModuleFrom("sys", "version")
	version.Print2("Python version:", "", False)
End Sub

'Tip: start typing Py and use the Py macros to create such methods:
Private Sub ExampleOfPythonMethod (X As Object, Y As Object) As PyWrapper
	Dim Code As String = $"
def ExampleOfPythonMethod (X, Y):
    #python code here
	return X + Y
"$
	Return Py.RunCode("ExampleOfPythonMethod", Array(X, Y), Code)
End Sub

