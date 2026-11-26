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
End Sub

Public Sub Initialize (Parent As B4XView)
	Parent.LoadLayout("RightPane")
	ZoomPolygonOverlay1.ZoomManager = Me
	Label1.TooltipText = Label1.Text
	Label2.TooltipText = Label2.Text
	mp = B4XPages.MainPage
	btnCRS.Tag = 0
	crsSearch.Initialize
End Sub

Public Sub SetBitmap
	ZoomPolygonOverlay1.SetBitmap(mp.Image.ScaledImage)
	ZoomPolygonOverlay1.Clear
	txtScaleCM.Text = ""
	lblScale.Text = ""
	ScaleLineSet(0)
	ZoomPolygonOverlay1.NoDrawing = False
	Dim image As SBSImage = mp.Image
	If image.ScaleCM = 0 Then
		pnlZones.Visible = False
		pnlScale.SetVisibleAnimated(500, True)
		ZoomPolygonOverlay1.PolygonMode = False
		txtX.Text = image.StoredValues.GetDefault("left", 0)
		txtY.Text = image.StoredValues.GetDefault("top", 0)
		txtScaleCM.Text = image.StoredValues.GetDefault("scale_cm", "")
		If image.StoredValues.ContainsKey("scale_points") Then
			ZoomPolygonOverlay1.CurrentPolygon = ZoomPolygonOverlay1.ListToPolygon(image.StoredValues.Get("scale_points"))
			ZoomPolygonOverlay1.ClosePolygon
			ZoomPolygonOverlay1.Refresh
		End If
		btnCRS.Tag = image.StoredValues.GetDefault("epsg_code", 0)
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

Public Sub ClearBitmap
	ZoomPolygonOverlay1.Clear
	ZoomPolygonOverlay1.SetBitmap(Null)
	pnlScale.Visible = False
	pnlZones.Visible = False
End Sub

Private Sub SwitchToZones
	pnlScale.Visible = False
	pnlZones.SetVisibleAnimated(500, True)
	ZoomPolygonOverlay1.PolygonMode = True
	ZoomPolygonOverlay1.Clear
	If mp.image.StoredValues.ContainsKey("zones") Then
		Dim polygons As List = mp.image.StoredValues.Get("zones")
		For Each pol As List In polygons
			ZoomPolygonOverlay1.Polygons.Add(ZoomPolygonOverlay1.ListToPolygon(pol))
		Next
		ZoomPolygonOverlay1.Refresh
	End If
End Sub

Public Sub ScaleLineSet(Length As Double)
	Dim ScaledDownRatio As Double = mp.Image.ImageWidth / mp.Image.ScaledImage.Width
	ScaledLengthPixels = Round(Length * ScaledDownRatio)
	lblScalePixels.Text = $"$1.0{Length} pixels"$
	CalcScale
End Sub

Private Sub btnApprove_Click
	Dim scale As Double = CalcScale
	mp.MyLog($"Scale set to $1.3{scale} cm/pixel"$)
	Dim Image As SBSImage = mp.Image
	Image.ScaleCM = scale
	Image.TopCoordinate = txtY.Text
	Image.LeftCoordinate = txtX.Text
	Image.EPSG_Code = btnCRS.Tag
	Image.StoredValues = B4XCollections.MergeMaps(Image.StoredValues, CreateMap("scale_points": ZoomPolygonOverlay1.PolygonToList(ZoomPolygonOverlay1.Polygons.Get(0)) _
		, "left": Image.LeftCoordinate, "top": Image.TopCoordinate, "scale_cm": txtScaleCM.Text, "epsg_code": Image.EPSG_Code))
	Image.PersistStoredValues
	pnlScale.SetVisibleAnimated(300, False)
	Image.ManualSetCRS = True
	mp.MyLog("CRS set to: " & mp.PythonManager.CrsCodeToDescription(Image.EPSG_Code))
	mp.MyLog("Select Tools - Generate GeoTIFF to create a referenced raster.")
	mp.UpdateState
	SwitchToZones
End Sub



Private Sub txtScales_TextChanged (Old As String, New As String)
	CalcScale
End Sub

Private Sub CalcScale As Double
	If ScaledLengthPixels > 0 And IsNumber(txtScaleCM.Text) And txtScaleCM.Text > 0 _
		And IsNumber(txtX.Text) And IsNumber(txtY.Text) And btnCRS.Tag > 0 Then
		Dim scale As Double = txtScaleCM.Text / ScaledLengthPixels
		lblScale.Text = $"scale: $1.2{scale}"$
		btnApprove.Enabled = True
		Return scale
	Else
		btnApprove.Enabled = False
		lblScale.Text = ""
		Return 0
	End If
End Sub

Private Sub btnApproveZones_Click
	Dim Polygons As List = B4XCollections.CreateList
	For Each pol As POPolygon In ZoomPolygonOverlay1.Polygons
		Polygons.Add(ZoomPolygonOverlay1.PolygonToList(pol))
	Next
	mp.Image.StoredValues.Put("zones", Polygons)
	mp.Image.PersistStoredValues
	mp.Image.Zones = B4XCollections.CreateList(ZoomPolygonOverlay1.Polygons)
	mp.UpdateState
	ZoomPolygonOverlay1.NoDrawing = True
	pnlZones.Visible = False
End Sub

Private Sub btnClear_Click
	ZoomPolygonOverlay1.Clear
End Sub

Private Sub btnUndo_Click
	If ZoomPolygonOverlay1.PolygonBeingDrawn Then
		ZoomPolygonOverlay1.CancelCurrent
	Else If ZoomPolygonOverlay1.Polygons.Size > 0 Then
		ZoomPolygonOverlay1.Polygons.RemoveAt(ZoomPolygonOverlay1.Polygons.Size - 1)
	End If
	ZoomPolygonOverlay1.Refresh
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




