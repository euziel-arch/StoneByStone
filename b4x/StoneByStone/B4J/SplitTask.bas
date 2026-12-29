B4J=true
Group=Default Group
ModulesStructureVersion=1
Type=Class
Version=10.7
@EndOfDesignText@
Sub Class_Globals
	Private mp As B4XMainPage
	Private image As SBSImage
	Private geo As GeoJSON
	Private cmbModels As ComboBox
	Private Label1 As B4XView
	Private lblModelDescription As B4XView
	Private lblSplitInstructions As B4XView
	Private txtScale1 As B4XFloatTextField
	Private txtScale2 As B4XFloatTextField
	Private btnSplit As B4XView
	Private SelectedModel As Model
	Private lblWarning As B4XView
	Private B4XImageView1 As B4XImageView
	Private lblExample As B4XView
	Private xui As XUI
	Private lblImageScale As B4XView
	Private lblSweet2 As B4XView
	Private lblSweet1 As B4XView
	Private SweetLabel As Map
End Sub

Public Sub Initialize 
	mp = B4XPages.MainPage
End Sub

Public Sub EnterSplitTask (BasePanel As B4XView)
	image = mp.Image
	BasePanel.RemoveAllViews
	BasePanel.LoadLayout("SplitTask")
	geo.Initialize
	mp.SetTextFieldFontSizes(txtScale1)
	mp.SetTextFieldFontSizes(txtScale2)
	Dim ModelFolder As String = mp.PythonSettings.ModelsFolder
	mp.Models.Clear
	cmbModels.Items.Clear
	SweetLabel = CreateMap(txtScale1: lblSweet1, txtScale2: lblSweet2)
	Dim IndexOf30M As Int
	For Each JsonFile As String In B4XFileUtils.ListFilesPlus(ModelFolder, False, Array(".json"))
		Dim data As Map = File.ReadString(JsonFile, "").As(JSON).ToMap
		Dim m As Model
		m.Initialize
		m.JsonFile = JsonFile
		m.DefaultScore = data.Get("default_score")
		m.Description = data.Get("description")
		m.MaxStoneSize = data.Get("max_stone_size_cm2")
		m.MinStoneSize = data.Get("min_stone_size_cm2")
		m.Name = data.Get("name")
		If m.Name = "top_30m" Then IndexOf30M = cmbModels.Items.Size
		m.Path = File.Combine(ModelFolder, data.Get("file"))
		m.Scale = data.Get("scale")
		m.TileStride = data.Get("tile_stride")
		m.ExampleImagePath = data.GetDefault("example_image", "")
		m.Version = data.GetDefault("version", 1)
		mp.Models.Put(m.Name, m)
		cmbModels.Items.Add(m.Name)
	Next
	lblExample.Visible = False
	txtScale2.Text = image.StoredValues.GetDefault("scale2", "")
	Dim StoredModel As String = image.StoredValues.GetDefault("model", "")
	If mp.Models.ContainsKey(StoredModel) Then
		cmbModels.SelectedIndex = cmbModels.Items.IndexOf(StoredModel)
	Else If Initialized(SelectedModel) And mp.Models.ContainsKey(SelectedModel.Name) Then
		cmbModels.SelectedIndex = cmbModels.Items.IndexOf(SelectedModel.Name)
	Else If cmbModels.Items.Size > 0 Then
		cmbModels.SelectedIndex = IndexOf30M
	Else
		mp.MyLog("Models folder not found. Configure it under Tools > Python Settings.")
	End If
	lblImageScale.Text = $"Image scale: $1.4{image.ScaleCM} cm/pixel"$
End Sub

Public Sub UpdateState
	btnSplit.Enabled = mp.PythonManager.PythonReady And _
		Initialized(SelectedModel) And IsNumber(txtScale1.Text) And txtScale1.Text > 0 _
		And (txtScale2.Text = "" Or IsNumber(txtScale2.Text)) And Not(mp.PythonManager.RunningTask)
	cmbModels.Enabled = Not(mp.PythonManager.RunningTask)
	lblSweet1.Visible = False
	lblSweet2.Visible = False
	If btnSplit.Enabled Then
		Dim Warning As List = B4XCollections.CreateList
		For Each t As B4XFloatTextField In Array(txtScale1, txtScale2)
			Dim s As String = t.Text
			If IsNumber(s) = False Then Continue
			Dim scale As Double = s
			If scale <= 0 Then Continue
			Dim ratio As Double = scale / SelectedModel.Scale
			If ratio < 0.5 Or ratio > 2 Then Warning.Add("Detection scale is significantly different than model scale.")
			ratio = scale / image.ScaleCM
			Dim sweet As B4XView = SweetLabel.Get(t)
			sweet.Visible = True
			sweet.Text = CalcSweet(scale)
			If ratio < 0.3 Or ratio > 3 Then Warning.Add("Detection scale is significantly different than image scale.")
			Dim NumberOfTiles As Int = image.ImageWidth * image.ImageHeight * image.ScaleCM * image.ScaleCM / _
				scale / scale / SelectedModel.TileStride / SelectedModel.TileStride
			For Each w As Int In Array(50000, 20000, 5000)
				If NumberOfTiles > w Then
					Warning.Add($"More than $1.0{w} tiles will be created (ignoring marked zones)."$)
					Exit
				End If
			Next
		Next
		If txtScale1.Text = txtScale2.Text Then
			Warning.Add($"Duplicate scales set. Remove Scale 2."$)
		End If
		If Warning.Size > 0 Then Warning.InsertAt(0, "Warnings:")
		lblWarning.Text = B4XStrUtils.Join(Warning, CRLF)
	End If
End Sub

Public Sub CalcSweet(scale As Double) As String
	Return $"${mp.Round3Digits(30 * 30 * scale * scale)} - ${mp.Round3Digits(100 * 100 * scale * scale)} cm²"$
End Sub

Private Sub Split
	For Each DetectionScale As Double In Array(image.DetectionScale1, image.DetectionScale2)
		If DetectionScale <= 0 Then Continue
		Dim folder As String = image.TilesFolder(DetectionScale)
		Dim ZonesJson As String = CreateZones
		
		File.MakeDir(folder, "")
		If File.Exists(folder, "zones.geojson") Then
			If ZonesJson = File.ReadString(folder, "zones.geojson") Then
				If File.Exists(folder, "tiles_complete") Then
					mp.MyLog(B4XFileUtils.Name(folder) & ": Tiles already split. Skipping.")
					Continue
				End If
			End If
		End If
		B4XFileUtils.DeleteFolder(folder, False)
		File.WriteString(folder, "zones.geojson", ZonesJson)
		Dim ScaledWidth As Int = Max(image.ImageWidth, image.ImageWidth * image.ScaleCM / image.DetectionScale1)
		Dim ScaledHeight As Int = Max(image.ImageHeight, image.ImageHeight * image.ScaleCM / image.DetectionScale1)
		Dim scales As List = CalcPyramidScales(DetectionScale, ScaledWidth, ScaledHeight)
		Wait For (mp.PythonManager.SplitTile(image, scales)) Complete (Result As PyWrapper)
		If Result.IsSuccess Then
			File.WriteString(folder, "tiles_complete", "")
		Else
			mp.MyLog("Failed to split images.")
			Return
		End If
	Next
	mp.SplitTaskCompletedSucessfully
End Sub

Private Sub CalcPyramidScales (TargetScale As Double, FullWidth As Long, FullHeight As Long) As List
	Dim scales As List = B4XCollections.CreateList
	scales.Add(TargetScale)
	Dim ScaledSize As Long = (2500).as(Long) * 2500
	Do While ScaledSize < FullHeight * FullWidth
		ScaledSize = ScaledSize * 16
		TargetScale = TargetScale * 4
		scales.Add(TargetScale)
	Loop
	Log("Pyramid scales: " & scales)
	Return scales
End Sub

Private Sub CreateZones As String
	Dim Zones As Map = geo.Generate(image.Zones, image.TopCoordinate, image.LeftCoordinate, image.PreviewScaleMeters, image.EPSG_Code)
	Dim ZonesJson As String = Zones.As(JSON).ToCompactString
	Return ZonesJson
End Sub

Private Sub cmbModels_ValueChanged (Value As Object)
	If Value = Null Then Return
	Dim m As Model = mp.Models.Get(Value)
	lblModelDescription.Text = m.Description
	If m.ExampleImagePath <> "" Then
		B4XImageView1.Bitmap = xui.LoadBitmap(mp.PythonSettings.ModelsFolder, m.ExampleImagePath)
		lblExample.Visible = True
	Else
		B4XImageView1.Clear
		lblExample.Visible = False
	End If
	SelectedModel = m
	Dim r As Double = SelectedModel.Scale / image.ScaleCM
	txtScale1.Text =  $"$1.3{IIf(r < 1.2 And r > 0.8, image.ScaleCM, SelectedModel.Scale}"$)
	mp.MyLog($"Model: ${SelectedModel.Name}, version: ${NumberFormat2(SelectedModel.Version, 1, 2, 2, False)}"$)
	UpdateState
End Sub

Private Sub btnSplit_Click
	image.StoredValues.Put("model", SelectedModel.Name)
	image.StoredValues.Put("scale2", txtScale2.Text)
	image.PersistStoredValues
	image.DetectionScale1 = CheckIfDetectionScaleCloseToImageScale(txtScale1.Text)
	image.DetectionScale2 = CheckIfDetectionScaleCloseToImageScale(IIf(IsNumber(txtScale2.Text), txtScale2.Text, -1))
	image.Model = SelectedModel
	Split
End Sub

Private Sub CheckIfDetectionScaleCloseToImageScale(DetectionScale As Double) As Double
	Dim r As Double = DetectionScale / image.ScaleCM
	If r < 1.10 And r > 0.90 Then Return image.ScaleCM
	Return DetectionScale
End Sub

Private Sub txtScale_TextChanged (Old As String, New As String)
	UpdateState
End Sub
