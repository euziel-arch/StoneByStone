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
	Private tglView As B4XView
	Private tglEdit As B4XView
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
	tglView.Enabled = False
	tglView.Checked = True
	tglEdit.Checked = False
	tglEdit.Enabled = True
	zm.pnlViewEdit.Visible = True
	zm.pnlScaleZones.Visible = False
	
	ZoomPolygon.SetBitmap(TilesFolder, mp.Image.ScaledImage)
	ZoomPolygon.Mode = ZoomPolygon.MODE_NONE
	mp.ShowIndeterminateProgress
	Dim res As PyWrapper = mp.PythonManager.LoadShapeFile(ShapeFile, mp.Image.TopCoordinate, mp.Image.LeftCoordinate , mp.Image.PreviewScaleMeters)
	Wait For (res.Fetch) Complete (res As PyWrapper)
	mp.HideProgress
	If res.IsSuccess = False Then
		mp.MyLog("Error loading shape file: " & ShapeFile)
		Return
	End If
	Dim Polygons As List = res.Value
	For Each polygon As List In Polygons
		Dim pol As POPolygon = ZoomPolygon.CreatePOPolygon
		For i = 0 To polygon.Size - 1 Step 2
			Dim point As POPoint = ZoomPolygon.CreatePOPoint(polygon.Get(i), polygon.Get(i + 1))
			pol.Points.Add(point)
		Next
		ZoomPolygon.Polygons.Add(ZoomPolygon.CalcPolygon(pol))
		If ZoomPolygon.Polygons.Size >= 50000 Then
			mp.MyLog("Stopped loading after 50,000 shapes.")
			Exit
		End If
	Next
	ZoomPolygon.Refresh
End Sub

Private Sub tglMode_SelectedChange(Selected As Boolean)
	Dim btn As B4XView = Sender
	btn.Enabled = Not(Selected)
End Sub

