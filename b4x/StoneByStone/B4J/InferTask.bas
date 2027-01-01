B4J=true
Group=Default Group
ModulesStructureVersion=1
Type=Class
Version=10.7
@EndOfDesignText@
Sub Class_Globals
	Private mp As B4XMainPage
	Private image As SBSImage
	Private barScore As B4XSeekBar
	Private btnDetect As B4XView
	Private lblWarning As B4XView
	Private lblScale2 As B4XView
	Private lblScale1 As B4XView
	Private lblScore As B4XView
	Private txtMinSize1 As B4XFloatTextField
	Private txtMaxSize1 As B4XFloatTextField
	Private txtMinSize2 As B4XFloatTextField
	Private txtMaxSize2 As B4XFloatTextField
	Private RelevantTextFields As List
	Private xui As XUI
	Private barMrr As B4XSeekBar
	Private lblMrr As B4XView
	Private barConvex As B4XSeekBar
	Private lblConvex As B4XView
	Private lblSweet2 As B4XView
	Private lblSweet1 As B4XView
	Public fcOutputFile As FileChooser
End Sub

Public Sub Initialize
	mp = B4XPages.MainPage
	fcOutputFile.Initialize
	AddExtensionFilter(fcOutputFile, "GeoPackage", Array("*.gpkg"))
	AddExtensionFilter(fcOutputFile, "Shape File", Array("*.shp"))
End Sub

Private Sub AddExtensionFilter(FileChooser As FileChooser, Description As String, Extensions As List)
	Dim Filter As JavaObject
	Filter.InitializeNewInstance("javafx.stage.FileChooser$ExtensionFilter", Array(Description, Extensions))
	FileChooser.As(JavaObject).RunMethodJO("getExtensionFilters").RunMethod("add", Array(Filter))
End Sub

Public Sub Enter (BasePanel As B4XView)
	image = mp.Image
	BasePanel.RemoveAllViews
	BasePanel.LoadLayout("InferTask")
	lblScale1.Text = $"Scale: $1.2{image.DetectionScale1}"$
	
	For Each txt As B4XFloatTextField In Array(txtMinSize1, txtMaxSize1, txtMaxSize2, txtMinSize2)
		mp.SetTextFieldFontSizes(txt)
	Next
	RelevantTextFields = B4XCollections.CreateList(Array(txtMinSize1, txtMaxSize1))
	lblSweet1.Text =  "Optimal range: " & mp.SplitTask.CalcSweet(image.DetectionScale1)
	If image.DetectionScale2 > 0 Then
		lblScale2.Text = $"Scale: $1.2{image.DetectionScale2}"$
		RelevantTextFields.AddAll(Array(txtMinSize2, txtMaxSize2))
		lblSweet2.Text = "Optimal range: " & mp.SplitTask.CalcSweet(image.DetectionScale2)
	Else
		For Each v As B4XView In Array(txtMinSize2.mBase, txtMaxSize2.mBase, lblScale2, lblSweet2)
			v.Visible = False
		Next
	End If
	Dim StoredSizes As List = image.StoredValues.GetDefault("detect_sizes", B4XCollections.CreateList)
	For i = 0 To Min(StoredSizes.Size, RelevantTextFields.Size) - 1
		RelevantTextFields.Get(i).As(B4XFloatTextField).Text = StoredSizes.Get(i)
	Next
	If txtMinSize1.Text = "" Then txtMinSize1.Text = image.Model.MinStoneSize
	If txtMaxSize1.Text = "" Then txtMaxSize1.Text = image.Model.MaxStoneSize
	barScore.Value = image.StoredValues.GetDefault("detect_score", image.Model.DefaultScore * 100)
	barConvex.Value = image.StoredValues.GetDefault("detect_convex", 0.5 * 100)
	barMrr.Value = image.StoredValues.GetDefault("detect_mrr", 0.5 * 100)
	
	UpdateState
End Sub

Private Sub MultipleScales As Boolean
	Return image.DetectionScale2 > 0
End Sub

Public Sub UpdateState
	lblScore.Text = $"${NumberFormat2(barScore.Value / 100, 1, 2, 2, False)}"$
	lblMrr.Text = $"${NumberFormat2(barMrr.Value / 100, 1, 2, 2, False)}"$
	lblConvex.Text = $"${NumberFormat2(barConvex.Value / 100, 1, 2, 2, False)}"$
	Dim good As Boolean = True
	For Each txt As B4XFloatTextField In RelevantTextFields
		If txt.Text <> "" And IsNumber(txt.Text) = False Then good = False
	Next
	btnDetect.Enabled = mp.PythonManager.PythonReady And good And Not(mp.PythonManager.RunningTask)
	Dim Warnings As List = B4XCollections.CreateList
	If MultipleScales Then
		Dim loa As ListOfArrays = CreateLoA
		If loa.GetValue(0, "min_size") > loa.GetValue(1, "min_size") Then
			Warnings.Add("Sizes are not set correctly. Smaller scales should be matched with smaller sizes")
		End If
	End If
	If Warnings.Size > 0 Then
		Warnings.InsertAt(0, "Warnings:")
		lblWarning.Text = B4XStrUtils.Join(Warnings, CRLF)
	Else
		lblWarning.Text = ""
	End If
End Sub

Private Sub bar_ValueChanged (Value As Int)
	UpdateState
End Sub

Private Sub btnDetect_Click
	Dim OutputFile As String = image.StoredValues.GetDefault("output_file", "")
	If File.Exists(OutputFile, "") Then
		fcOutputFile.InitialDirectory = B4XFileUtils.Parent(OutputFile)
		fcOutputFile.InitialFileName = B4XFileUtils.Name(OutputFile)
	Else
		fcOutputFile.InitialDirectory = image.WorkingFolder
		fcOutputFile.InitialFileName = Regex.Replace("[\s\.]", B4XFileUtils.NameWithoutExtension(image.FilePath), "_") & ".gpkg"
	End If
	Dim s As String = fcOutputFile.ShowSave(B4XPages.GetNativeParent(mp))
	If s = "" Then Return
	StoreValues(s)
	Detect(s)
End Sub

Private Sub CreateLoA As ListOfArrays
	Dim loa As ListOfArrays = LOAUtils.CreateEmpty(Array("scale", "tiles", "min_size", "max_size"))
	loa.AddRow(CreateDetectionRow(image.DetectionScale1, txtMinSize1.Text, txtMaxSize1.Text))
	If MultipleScales Then
		loa.AddRow(CreateDetectionRow(image.DetectionScale2, txtMinSize2.Text, txtMaxSize2.Text))
	End If
	loa.Sort("scale")
	Return loa
End Sub

Private Sub switchGPKG_ValueChanged (Value As Boolean)
	UpdateState
End Sub

Private Sub Detect (OutputFile As String)
	Dim loa As ListOfArrays = CreateLoA
	Dim score As Double = barScore.Value / 100
	Dim Params As InferParams
	Params.img = image
	Params.Score = IIf(score = 0, 0.01, score)
	Params.MinSize = loa.GetColumn("min_size")
	Params.MaxSize = loa.GetColumn("max_size")
	Params.TileFolder = loa.GetColumn("tiles")
	Params.OutputFile = OutputFile
	Params.min_convex = barConvex.Value / 100
	Params.min_mrr = barMrr.Value / 100
	If File.Exists(Params.OutputFile, "") Then
		If File.Delete(Params.OutputFile, "") = False Then
			mp.MyLog("Failed to delete output file!")
			mp.MyLog(Params.OutputFile)
			Return
		End If
	End If
	Dim rs As Object = mp.PythonManager.Infer(Params)
	Dim n As Long = DateTime.Now
	Wait For (rs) Complete (Result As PyWrapper)
	If Result.IsSuccess Then
		image.StoredValues.Put("previous_detection", _
			CreateMap("shape_file": Params.OutputFile, "tiles_folder": loa.GetValue(0, "tiles"), "model": mp.Image.Model.Name))
		image.PersistStoredValues
		mp.UpdateState
		mp.ShowDetection
		Dim scales As List = Result.Value.As(Map).Get("infer")
		For Each ScaleMap As Map In scales
			Dim scale As String = NumberFormat(ScaleMap.Get("scale") * 100, 1, 4)
			Dim mrr As String = IIf(ScaleMap.Get("low_mrr") > 5, " Removed because of low mrr: " & ScaleMap.Get("low_mrr") & ".", "")
			Dim cvx As String = IIf(ScaleMap.Get("low_convex") > 5, " Removed because of low convex: " & ScaleMap.Get("low_convex") & ".", "")
			mp.MyLog($"Scale: ${scale} - Detected: ${ScaleMap.Get("detected")}.${mrr}${cvx}"$)
		Next
		mp.MyLog($"Detection completed. Took: $1.0{(DateTime.Now - n) / 1000} seconds"$)
		mp.MyLog("File saved: " & Params.OutputFile)
	End If
End Sub

Private Sub CreateDetectionRow(Scale As Double, MinSize As String, MaxSize As String) As Object()
	Dim row(4) As Object
	row(0) = Scale
	row(1) = image.TilesFolder(Scale)
	row(2) = IIf(IsNumber(MinSize), MinSize.As(Double), 0)
	row(3) = IIf(IsNumber(MaxSize), MaxSize.As(Double), 9999999)
	Return row
End Sub

Private Sub StoreValues (OutputFile As String)
	Dim values As List = B4XCollections.CreateList
	For Each t As B4XFloatTextField In RelevantTextFields
		values.Add(t.Text)
	Next
	image.StoredValues.Put("detect_sizes", values)
	image.StoredValues.Put("detect_score", barScore.Value)
	image.StoredValues.Put("detect_mrr", barMrr.Value)
	image.StoredValues.Put("detect_convex", barConvex.Value)
	image.StoredValues.Put("output_file", OutputFile)
	image.PersistStoredValues
End Sub

Private Sub txtScales_TextChanged (Old As String, New As String)
	UpdateState
End Sub