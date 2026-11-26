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
	Public SelectedModel As Model
	Private lblWarning As B4XView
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
	Dim ModelFolder As String = File.Combine(mp.StoneByStoneFolder, "models")
	mp.Models.Clear
	cmbModels.Items.Clear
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
		m.Path = File.Combine(ModelFolder, data.Get("file"))
		m.Scale = data.Get("scale")
		m.TileStride = data.Get("tile_stride")
		mp.Models.Put(m.Name, m)
		cmbModels.Items.Add(m.Name)
	Next
	txtScale2.Text = image.StoredValues.GetDefault("scale2", "")
	Dim StoredModel As String = image.StoredValues.GetDefault("model", "")
	If mp.Models.ContainsKey(StoredModel) Then
		cmbModels.SelectedIndex = cmbModels.Items.IndexOf(StoredModel)
	Else If Initialized(SelectedModel) And mp.Models.ContainsKey(SelectedModel.Name) Then
		cmbModels.SelectedIndex = cmbModels.Items.IndexOf(SelectedModel.Name)
	Else
		Dim SelectedModel As Model
	End If
End Sub

Public Sub UpdateState
	btnSplit.Enabled = mp.PythonManager.PythonReady And _
		Initialized(SelectedModel) And IsNumber(txtScale1.Text) And txtScale1.Text > 0 _
		And (txtScale2.Text = "" Or IsNumber(txtScale2.Text))
	If btnSplit.Enabled Then
		Dim Warning As String = ""
		For Each s As String In Array(txtScale1.Text, txtScale2.Text)
			If IsNumber(s) = False Then Continue
			Dim scale As Double = s
			If scale <= 0 Then Continue
			Dim ratio As Double = scale / SelectedModel.Scale
			If ratio < 0.5 Or ratio > 2 Then  Warning = Warning & "Detection scale is significantly different than model scale." & CRLF
			ratio = scale / image.ScaleCM
			If ratio < 0.3 Or ratio > 3 Then Warning = Warning & "Detection scale is significantly different than image scale." & CRLF
			Dim NumberOfTiles As Int = image.ImageWidth * image.ImageHeight * image.ScaleCM * image.ScaleCM / _
				scale / scale / SelectedModel.TileStride / SelectedModel.TileStride
			For Each w As Int In Array(50000, 20000, 5000)
				If NumberOfTiles > w Then
					Warning = Warning & $"More than $1.0{w} tiles will be created (ignoring marked zones)."$ & CRLF
					Exit
				End If
			Next
		Next
		lblWarning.Text = Warning
	End If
End Sub



Private Sub Split
	For Each DetectionScale As Double In Array(image.DetectionScale1, image.DetectionScale2)
		If DetectionScale <= 0 Then Continue
		Dim folder As String = image.TilesFolder(DetectionScale)
		Dim ZonesJson As String = CreateZones
		
		File.MakeDir(folder, "")
'		If File.Exists(folder, "zones.geojson") Then
'			If ZonesJson = File.ReadString(folder, "zones.geojson") Then
'				If File.ListFiles(folder).Size > 1 Then
'					mp.MyLog(folder & ": Tiles already split. Skipping.")
'					Continue
'				End If
'			End If
'		End If
		B4XFileUtils.DeleteFolder(folder, False)
		File.WriteString(folder, "zones.geojson", ZonesJson)
		Wait For (mp.PythonManager.SplitTile(image, DetectionScale)) Complete (Result As PyWrapper)
	Next
	
End Sub

Private Sub CreateZones As String
	Dim scale As Double = (image.ImageWidth / image.ScaledImage.Width) * (image.ScaleCM / 100)
	Dim Zones As Map = geo.Generate(image.Zones, image.TopCoordinate, image.LeftCoordinate, scale, image.EPSG_Code)
	Dim ZonesJson As String = Zones.As(JSON).ToCompactString
	Return ZonesJson
End Sub

Private Sub cmbModels_ValueChanged (Value As Object)
	If Value = Null Then Return
	Dim m As Model = mp.Models.Get(Value)
	lblModelDescription.Text = m.Description
	SelectedModel = m
	Dim r As Double = SelectedModel.Scale / image.ScaleCM
	txtScale1.Text =  $"$1.3{IIf(r < 1.2 And r > 0.8, image.ScaleCM, SelectedModel.Scale}"$)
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