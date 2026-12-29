B4J=true
Group=Default Group
ModulesStructureVersion=1
Type=Class
Version=10.7
@EndOfDesignText@
Sub Class_Globals
	Private mp As B4XMainPage
	Private zm As ZoomManager
	Private Parent As B4XView
	Private ZoomPolygon As ZoomPolygonOverlay
	
	Private btnReload As B4XView
	Private btnSave As B4XView
	Private xui As XUI
	Private TilesMeta As Map
	Private btnShowGround As B4XView
	Public LoadedShapeFileSuccess As Boolean
	Private lblName As B4XView
End Sub

Public Sub Initialize
	mp = B4XPages.MainPage
	zm = mp.zoom
	ZoomPolygon = zm.ZoomPolygonOverlay1
	Parent = zm.pnlViewEdit
	Parent.LoadLayout("ViewEditLayout")
	Parent.Visible = False
	Parent.As(Pane).PickOnBounds = False
End Sub

Public Sub ViewDetection (TilesFolder As String, ShapeFile As String)
	LoadedShapeFileSuccess = False
	UpdateState
	ZoomPolygon.SetBitmap(TilesFolder, mp.Image.ScaledImage)
	ZoomPolygon.Mode = ZoomPolygon.MODE_POLYGONS
	ZoomPolygon.OnlyOverlay = False
	UpdateOverlayState
	mp.ShowIndeterminateProgress
	lblName.Text = B4XFileUtils.NameWithoutExtension(ShapeFile)
	TilesMeta = File.ReadString(TilesFolder, "tile.json").As(JSON).ToList.Get(0)
	Dim ZoomScale As Double = TilesMeta.Get("target_scale")
	Dim res As PyWrapper = mp.PythonManager.LoadShapeFile(ShapeFile, TilesMeta.Get("top_left_utm_y"), TilesMeta.Get("top_left_utm_x") , ZoomScale)
	Wait For (res.Fetch) Complete (res As PyWrapper)
	mp.HideProgress
	If res.IsSuccess = False Then
		mp.MyLog("Error loading shape file: " & ShapeFile)
		Return
	End If
	Dim o() As Object = res.Value
	Dim Entries As List = DecodePolygons(o(0), o(1))
	ZoomPolygon.shapes.Load(Entries)
	mp.MyLog($"Loaded shape file with $1.0{Entries.Size} objects."$)
	ZoomPolygon.Refresh
	LoadedShapeFileSuccess = True
	UpdateState
End Sub

Public Sub UpdateState
	btnSave.Enabled = LoadedShapeFileSuccess And Not(mp.PythonManager.RunningTask)
	btnReload.Enabled = btnSave.Enabled
End Sub

Private Sub Save
	Dim o() As Object = EncodePolygons(ZoomPolygon.shapes.Tree.AllEntries)
	mp.ShowIndeterminateProgress
	Dim ShapeFile As String = mp.Image.PreviousDetectionMeta.Get("shape_file")
	If mp.Image.EPSG_Code = 0 Then mp.Image.EPSG_Code = mp.Image.StoredValues.GetDefault("epsg_code", 0)
	Dim res As PyWrapper = mp.PythonManager.SaveShapeFile(ShapeFile, TilesMeta.Get("top_left_utm_y"), TilesMeta.Get("top_left_utm_x"), _
		TilesMeta.Get("target_scale"), _
		o(0), o(1), mp.Image.CRS, mp.Image.PreviousDetectionMeta.Get("model"))
	Wait For (res.Fetch) Complete (res As PyWrapper)
	mp.HideProgress
	If res.IsSuccess = False Then
		mp.MyLog("Error saving file: " & ShapeFile)
		Return
	End If
	mp.MyLog("File saved: " & ShapeFile)
End Sub


Private Sub DecodePolygons(Counts() As Byte, Coords() As Byte) As List
	Dim rCounts As RandomAccessFile
	rCounts.Initialize3(Counts, True)
	Dim rCoords As RandomAccessFile
	rCoords.Initialize3(Coords, True)
	Dim res As List = B4XCollections.CreateList
	Do While rCounts.CurrentPosition < Counts.Length
		Dim cnt As Int = rCounts.ReadInt(rCounts.CurrentPosition)
		Dim pol As POPolygon = ZoomPolygon.CreatePOPolygon
		For i = 0 To cnt - 1
			Dim x As Double = rCoords.ReadDouble(rCoords.CurrentPosition)
			Dim y As Double = rCoords.ReadDouble(rCoords.CurrentPosition)
			pol.Points.Add(ZoomPolygon.CreatePOPoint(x, y))
		Next
		res.Add(ZoomPolygon.shapes.PolygonToEntry(ZoomPolygon.CalcPolygon(pol)))
	Loop
	Return res
End Sub

Private Sub EncodePolygons(Polygons As List) As Object()
	Dim Counts(Polygons.Size * 4) As Byte
	Dim TotalPoints As Int
	For Each e As RTreeEntry In Polygons
		TotalPoints = TotalPoints + e.Value.As(POPolygon).Points.Size
	Next
	Dim Coords(TotalPoints * 2 * 8) As Byte
	Dim rCounts As RandomAccessFile
	rCounts.Initialize3(Counts, True)
	Dim rCoords As RandomAccessFile
	rCoords.Initialize3(Coords, True)
	For Each e As RTreeEntry In Polygons
		Dim pol As POPolygon = e.Value
		rCounts.WriteInt(pol.Points.Size, rCounts.CurrentPosition)
		For Each p As POPoint In pol.Points
			rCoords.WriteDouble(p.X, rCoords.CurrentPosition)
			rCoords.WriteDouble(p.Y, rCoords.CurrentPosition)
		Next
	Next
	
	Return Array(Counts, Coords)
End Sub

Private Sub tglMode_SelectedChange(Selected As Boolean)
	Dim btn As B4XView = Sender
	btn.Enabled = Not(Selected)
End Sub

Private Sub btnSave_Click
	
	Save
End Sub


Private Sub btnReload_Click
	Wait For (mp.Dialog.Show("Changes will be discarded. Continue?", "Yes", "No", "Cancel")) Complete (Result As Int)
	If Result = xui.DialogResponse_Positive Then
		mp.ShowDetection
		UpdateOverlayState
	End If
End Sub

Private Sub btnShowGround_Click
	ZoomPolygon.OnlyOverlay = Not(ZoomPolygon.OnlyOverlay)
	UpdateOverlayState
End Sub

Private Sub UpdateOverlayState
	btnShowGround.Text = IIf(ZoomPolygon.OnlyOverlay, Chr(0xF070), Chr(0xF06E))
	ZoomPolygon.TilesPanel.Visible = Not(ZoomPolygon.OnlyOverlay)
	ZoomPolygon.SetImageViewLayout
End Sub