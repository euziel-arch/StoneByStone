B4J=true
Group=Default Group
ModulesStructureVersion=1
Type=Class
Version=10.7
@EndOfDesignText@
Sub Class_Globals
	Private xui As XUI
	Public ZoomPolygonOverlay1 As ZoomPolygonOverlay
	
	Public lblScalePixels As B4XView
	Public btnCRS As B4XView
	Public txtScaleCM As B4XFloatTextField
	Private pnlScale As B4XView
	Private btnApprove As B4XView
	Private ScaledLengthPixels As Int
	Private lblScale As B4XView
	Private pnlZones As B4XView
	Private txtX As B4XFloatTextField
	Private txtY As B4XFloatTextField
	Private Label1 As Label
	Private Label2 As Label
	Public crsSearch As B4XSearchTemplate
	Private mp As B4XMainPage
	Private tglScale As B4XView
	Private tglCoordinage As B4XView
	Private DisabledButtons As B4XSet
	Private TempPolygons As Map = CreateMap()
	Type GeoMode (ZoomMode As Int, Name As String, Button As B4XView, ClosePolygonWhenLoading As Boolean)
	Private Const GM_SCALE = "scale", GM_COORDINATE = "coordinate", GM_ZONES = "zones" As String
	Private GeoModes As Map
	Private pnlToggles As B4XView
	Private CurrentGeoMode As GeoMode
	Private EMPTY_GEO_MODE As GeoMode
	Public pnlViewEdit As B4XView
	Public pnlScaleZones As B4XView
	Private lblInstructions As B4XView
End Sub

Public Sub Initialize (Parent As B4XView)
	Parent.LoadLayout("RightPane")
	pnlToggles.Visible = False
	DisabledButtons.Initialize
	ZoomPolygonOverlay1.ZoomManager = Me
	Label1.TooltipText = Label1.Text
	Label2.TooltipText = Label2.Text
	mp = B4XPages.MainPage
	btnCRS.Tag = 0
	crsSearch.Initialize
	GeoModes.Initialize
	CreateGeoMode(ZoomPolygonOverlay1.MODE_SCALE, GM_SCALE, tglScale)
	CreateGeoMode(ZoomPolygonOverlay1.MODE_POINT, GM_COORDINATE, tglCoordinage)
	CreateGeoMode(ZoomPolygonOverlay1.MODE_POLYGONS, GM_ZONES, Null)
	pnlZones.Visible = False
	lblInstructions.Visible = False
	pnlScaleZones.As(Node).PickOnBounds = False
End Sub

Public Sub SetBitmapForScale
	ZoomPolygonOverlay1.SetBitmap("", mp.Image.ScaledImage)
	ZoomPolygonOverlay1.Clear
	txtScaleCM.Text = ""
	lblScale.Text = ""
	lblInstructions.Visible = True
	CurrentGeoMode = EMPTY_GEO_MODE
	ScaleLineSet(0)
	Dim image As SBSImage = mp.Image
	TempPolygons = B4XCollections.MergeMaps(image.StoredValues.Get("points"), Null)
	For Each mode As GeoMode In GeoModes.Values
		If TempPolygons.ContainsKey(mode.Name) = False Then
			TempPolygons.Put(mode.Name, B4XCollections.CreateList)
		End If
	Next
	If image.ScaleCM = 0 Then
		Dim Coordinate As List = TempPolygons.Get(GM_COORDINATE)
		If Coordinate.Size = 0 Then
			Coordinate.Add(B4XCollections.CreateList(Array(CreateMap("x": mp.Image.ScaledImage.Width / 2, "y": mp.Image.ScaledImage.Height / 2))))
		End If
		pnlToggles.Visible = True
		EnterGeoMode(tglScale.Tag)
		SetDisabledModes(Array())
		pnlZones.Visible = False
		pnlScale.SetVisibleAnimated(500, True)
		txtX.Text = image.StoredValues.GetDefault("x", 0)
		txtY.Text = image.StoredValues.GetDefault("y", 0)
		txtScaleCM.Text = image.StoredValues.GetDefault("scale_cm", "")
		btnCRS.Tag = image.StoredValues.GetDefault("epsg_code", 0) 'constant used in ViewEditManager
		If btnCRS.Tag > 0 Then
			btnCRS.Text = mp.PythonManager.CrsCodeToDescription(btnCRS.Tag)
		Else
			btnCRS.Text = "Set CRS"
		End If
		CalcScale
	Else
		SwitchToZones
	End If
End Sub

Private Sub tglMode_SelectedChange(Selected As Boolean)
	Dim btn As B4XView = Sender
	btn.Enabled = Not(DisabledButtons.Contains(btn)) And Not(Selected)
	If mp.Image.FilePath = "" Then Return
	Dim Mode As GeoMode = btn.Tag
	If Selected Then
		EnterGeoMode(Mode)
	End If
End Sub

Private Sub EnterGeoMode(NewMode As GeoMode)
	If NewMode = CurrentGeoMode Then Return
	pnlScaleZones.Visible = True
	pnlViewEdit.Visible = False
	mp.ViewEditManager.LoadedShapeFileSuccess = False
	If Initialized(CurrentGeoMode) Then
		TempPolygons.Put(CurrentGeoMode.Name, PolygonsToJson)
	End If
	CurrentGeoMode = NewMode
	If Initialized(NewMode.Button) Then
		NewMode.Button.Checked = True
	End If
	ZoomPolygonOverlay1.Mode = NewMode.ZoomMode
	JsonToPolygons(TempPolygons.Get(NewMode.Name))
	ZoomPolygonOverlay1.Refresh
End Sub

Public Sub EnterDetectionViewMode
	CurrentGeoMode = Null
	pnlScaleZones.Visible = False
	pnlViewEdit.Visible = True
End Sub

Public Sub ClearBitmap
	ZoomPolygonOverlay1.SetBitmap("", Null)
	ZoomPolygonOverlay1.Mode = ZoomPolygonOverlay1.MODE_NONE
	pnlScale.Visible = False
	pnlZones.Visible = False
End Sub

Private Sub SetDisabledModes(Buttons As List)
	DisabledButtons.Clear
	For Each mode As GeoMode In GeoModes.Values
		If NotInitialized(mode.Button) Then Continue
		Dim btn As B4XView = mode.Button
		If Buttons.IndexOf(btn) > -1 Then
			DisabledButtons.Add(btn)
			btn.Enabled = False
		Else
			btn.Enabled = Not(btn.Checked)
		End If
	Next
End Sub

Private Sub JsonToPolygons(Polygons As List)
	If Initialized(Polygons) And Polygons.Size > 0 Then
		If CurrentGeoMode.ClosePolygonWhenLoading Then
			ZoomPolygonOverlay1.CurrentPolygon = ZoomPolygonOverlay1.ListToPolygon(Polygons.Get(0))
			ZoomPolygonOverlay1.ClosePolygon 'raise the event
		Else
			For Each Pol As List In Polygons
				ZoomPolygonOverlay1.shapes.AddPolygon(ZoomPolygonOverlay1.ListToPolygon(Pol))
			Next
		End If
	End If
End Sub

Private Sub PolygonsToJson As List
	Dim Polygons As List = B4XCollections.CreateList
	For Each e As RTreeEntry In ZoomPolygonOverlay1.shapes.Tree.AllEntries
		Polygons.Add(ZoomPolygonOverlay1.PolygonToList(e.Value))
	Next
	Return Polygons
End Sub

Private Sub SwitchToZones
	EnterGeoMode(GeoModes.Get(GM_ZONES))
	SetDisabledModes(Array(tglScale, tglCoordinage))
	pnlScale.Visible = False
	pnlToggles.Visible = False
	pnlZones.SetVisibleAnimated(500, True)
End Sub

Public Sub ScaleLineSet(Length As Double)
	Dim ScaledDownRatio As Double = mp.Image.ImageWidth / mp.Image.ScaledImage.Width
	ScaledLengthPixels = Round(Length * ScaledDownRatio)
	lblScalePixels.Text = $"$1.0{Length} pixels"$
	CalcScale
End Sub

Public Sub PointSet
	TempPolygons.Put(GM_COORDINATE, PolygonsToJson)
	CalcScale
End Sub

Public Sub TooManyPolygonsStateChanges
End Sub

Private Sub btnApprove_Click
	If btnCRS.Tag <= 0 Then
		Wait For (mp.Dialog.Show("Select a CRS. If the geographic location is not important, you can use an arbitrary CRS.", "OK")) Complete (Unused As Int)
		EnterGeoMode(GeoModes.Get(GM_COORDINATE))
		btnCRS_Click
		Return
	End If
	Dim scale As Double = CalcScale
	mp.MyLog($"Scale set to $1.3{scale} cm/pixel"$)
	Dim Image As SBSImage = mp.Image
	Image.ScaleCM = scale
	Dim pxy As POPoint = ZoomPolygonOverlay1.ListToPolygon(TempPolygons.Get(GM_COORDINATE).As(List).Get(0)).Points.Get(0)
	Image.TopCoordinate = txtY.Text + pxy.y * scale / 100
	Image.LeftCoordinate = txtX.Text - pxy.x * scale / 100
	Image.EPSG_Code = btnCRS.Tag
	Dim m As Map = CreateMap("x": txtX.Text, "y": txtY.Text, "scale_cm": txtScaleCM.Text, "epsg_code": Image.EPSG_Code, _
		"points": TempPolygons)
	Image.StoredValues = B4XCollections.MergeMaps(Image.StoredValues, m)
	Image.PersistStoredValues
	pnlScale.SetVisibleAnimated(300, False)
	Image.ManualSetCRS = True
	mp.MyLog("CRS set to: " & mp.PythonManager.CrsCodeToDescription(Image.EPSG_Code))
	mp.MyLog("Select Tools - Generate GeoTIFF to create a referenced raster.")
	mp.UpdateState
	SwitchToZones
End Sub

Private Sub btnApproveZones_Click
	TempPolygons.Put(GM_ZONES, PolygonsToJson)
	mp.Image.StoredValues.Put("points", TempPolygons)
	mp.Image.PersistStoredValues
	mp.Image.Zones = ZoomPolygonOverlay1.GetShapes
	mp.UpdateState
	ZoomPolygonOverlay1.Mode = ZoomPolygonOverlay1.MODE_NONE
	pnlZones.Visible = False
	pnlScaleZones.Visible = False
End Sub


Private Sub CalcScale As Double
	Dim scale As Double
	Dim enabled As Boolean = True
	If ScaledLengthPixels > 0 And IsNumber(txtScaleCM.Text) And txtScaleCM.Text > 0 _
		And IsNumber(txtX.Text) And IsNumber(txtY.Text) Then
		Dim scale As Double = txtScaleCM.Text / ScaledLengthPixels
		lblScale.Text = $"scale: $1.2{scale}"$
	Else
		enabled = False
		lblScale.Text = ""
	End If
	enabled = enabled And TempPolygons.Get(GM_COORDINATE).As(List).Size = 1
	btnApprove.Enabled = enabled
	Return scale
End Sub


Private Sub btnCRS_Click
	Dim TextColor As Int = 0xFF5B5B5B
	crsSearch.Resize(600, 400)
	crsSearch.SearchField.TextField.TextColor = TextColor
	crsSearch.SearchField.NonFocusedHintColor = TextColor
	crsSearch.CustomListView1.sv.ScrollViewInnerPanel.Color = 0xFFDFDFDF
	crsSearch.CustomListView1.sv.Color = mp.Dialog.BackgroundColor
	crsSearch.CustomListView1.DefaultTextBackgroundColor = xui.Color_White
	crsSearch.CustomListView1.DefaultTextColor = TextColor
	If crsSearch.SearchField.lblV.IsInitialized Then crsSearch.SearchField.lblV.TextColor = TextColor
	If crsSearch.SearchField.lblClear.IsInitialized Then crsSearch.SearchField.lblClear.TextColor = TextColor
	Dim rs As Object = mp.Dialog.ShowTemplate(crsSearch, "", "", "Cancel")
	Wait For (rs) Complete (Result As Int)
	If Result = xui.DialogResponse_Positive Then
		Dim m As Matcher = Regex.Matcher("EPSG:(\d+)\s", crsSearch.SelectedItem)
		m.Find
		btnCRS.Tag = m.Group(1)
		btnCRS.Text = crsSearch.SelectedItem
		CalcScale
	End If
End Sub

Private Sub CreateGeoMode (ZoomMode As Int, Name As String, Button As B4XView) As GeoMode
	Dim t1 As GeoMode
	t1.Initialize
	t1.ZoomMode = ZoomMode
	t1.Name = Name
	t1.ClosePolygonWhenLoading = ZoomMode <> ZoomPolygonOverlay1.MODE_POLYGONS
	If Initialized(Button) Then
		t1.Button = Button
		Button.Tag = t1
	End If
	GeoModes.Put(t1.Name, t1)
	Return t1
End Sub

Private Sub txtScales_TextChanged (Old As String, New As String)
	CalcScale
End Sub