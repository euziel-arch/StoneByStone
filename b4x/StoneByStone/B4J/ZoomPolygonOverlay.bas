B4J=true
Group=Default Group
ModulesStructureVersion=1
Type=Class
Version=8.45
@EndOfDesignText@
#DesignerProperty: Key: FillColor, DisplayName: Fill Color, FieldType: Color, DefaultValue: 0x640024FF, Description:
#DesignerProperty: Key: PointColor, DisplayName: Point Color, FieldType: Color, DefaultValue: 0xFF0024FF, Description:
#DesignerProperty: Key: PointRadius, DisplayName: Point Radius, FieldType: Int, DefaultValue: 4, Description:
#DesignerProperty: Key: LineColor, DisplayName: Line Color, FieldType: Color, DefaultValue: 0xFF00A7FF, Description:
#DesignerProperty: Key: TempLineColor, DisplayName: Temp Line Color, FieldType: Color, DefaultValue: 0xFF006DA9, Description:
#DesignerProperty: Key: LineWidth, DisplayName: Line Width, FieldType: Int, DefaultValue: 2, Description:
Sub Class_Globals
	Private mEventName As String 'ignore
	Private mCallBack As Object 'ignore
	Public mBase As B4XView
	Private xui As XUI 'ignore
	Public Tag As Object
	Public ScaledImageView As B4XView
	Private pnl As B4XView
	Private ImageRatio As Double
	

	Private DisableClickEvent As Boolean 'ignore
	
	Public cvsFG, cvsBG As B4XCanvas
	Type POPoint (X As Double, Y As Double)
	Type AABB (TopLeft As POPoint, BottomRight As POPoint)
	Type POPolygon (Points As List, Bounds As AABB, Selected As Boolean)
	Public CurrentPolygon As POPolygon
	Public PointColor, LineColor, FillColor, FillColorOpaque, TempLineColor As Int
	Public PointRadius, LineWidth As Double
	
	Public ViewScale, MinViewScale, MaxViewScale = 4 As Double
	
	Public ImageOffset As POPoint
	Private mMode As Int
	Public Const MODE_POLYGONS = 1, MODE_SCALE = 2, MODE_ARROW = 3, MODE_NONE = 4, MODE_POINT = 5 As Int
	#if Module(ZoomManager)
	Public ZoomManager As ZoomManager 'ignore
	#End If
	Public MaxNumberOfVisiblePolygons As Int = 50000
	Public CurrentNumberOfVisiblePolygons As Int
	Public SelectedLine As Int = xui.Color_Yellow
	Public SelectedFill As Int = 0x99FFFF00
	Private fx As JFX
	
	Public ZoomTiles As ZoomTiles 'ignore
	Public TilesPanel As B4XView
	Public TilesAvailable As Boolean
	Public shapes As ShapesManager
	Public DisplayWorldAABB As AABB
	Public TooManyShapes As Boolean
	Private DrawOverlayIndex As Int
	Public MouseManager As MouseManager 'ignore
	Public SelectionEnabled As Boolean
	Public OnlyOverlay As Boolean
End Sub

Public Sub Initialize (Callback As Object, EventName As String)
	mEventName = EventName
	mCallBack = Callback
End Sub


Public Sub DesignerCreateView (Base As Object, Lbl As Label, Props As Map)
	mBase = Base
	Tag = mBase.Tag
	mBase.Tag = Me
	mBase.SetColorAndBorder(mBase.Color, 0, 0, 0)
	Dim IV As ImageView
	IV.Initialize("")
	ScaledImageView = IV
	MouseManager.Initialize(Me)
	pnl = MouseManager.pnl
	mBase.AddView(pnl, 0, 0, mBase.Width, mBase.Height)
	pnl.AddView(ScaledImageView, 0, 0, mBase.Width, mBase.Height)
	pnl.Color = xui.Color_LightGray
	pnl.As(Pane).Style = mBase.As(Pane).Style
	cvsFG.Initialize(pnl)
	cvsBG.Initialize(pnl)
	TilesPanel = xui.CreatePanel("")
	TilesPanel.Color = xui.Color_Transparent
	pnl.AddView(TilesPanel, 0, 0, pnl.Width, pnl.Height)
	shapes.Initialize(Me)
	TilesPanel.SendToBack
	ScaledImageView.SendToBack
	
	CurrentPolygon = CreatePOPolygon
	PointColor = xui.PaintOrColorToColor(Props.Get("PointColor"))
	LineColor = xui.PaintOrColorToColor(Props.Get("LineColor"))
	FillColor = xui.PaintOrColorToColor(Props.Get("FillColor"))
	FillColorOpaque = Bit.Or(0xff000000, FillColor)
	TempLineColor = xui.PaintOrColorToColor(Props.Get("TempLineColor"))
	PointRadius = Props.Get("PointRadius")
	LineWidth = Props.Get("LineWidth")
	pnl.As(Pane).PickOnBounds = True
	setMode(MODE_NONE)
	
	ZoomTiles.Initialize(Me)
	#if DEBUG
	Me.As(JavaObject).RunMethod("RemoveWarning")
	#End If
	
End Sub



Public Sub setMode (m As Int)
	mMode = m
	SelectionEnabled = mMode = MODE_POLYGONS
	Clear
End Sub

Public Sub getMode As Int
	Return mMode
End Sub

Public Sub NoBitmap
	SetBitmap("", Null)
End Sub

Public Sub SetBitmap(TilesFolder As String, ScaledBitmap As B4XBitmap)
	TilesAvailable = TilesFolder <> ""
	ScaledImageView.Visible = Not(TilesAvailable)
	TilesPanel.Visible = TilesAvailable
	If Initialized(ScaledBitmap) = False Then
		ScaledImageView.SetBitmap(Null)
		ZoomTiles.SetImages("", ScaledBitmap)
		mMode = MODE_NONE
		Return
	Else
		ZoomTiles.SetImages(TilesFolder, ScaledBitmap)
		ScaledImageView.SetBitmap(ScaledBitmap)
	End If
	shapes.Tree.Clear
	ImageRatio = ScaledBitmap.Width / ScaledBitmap.Height
	Dim ivr As Double = mBase.Width / mBase.Height
	Dim ivWidth, ivHeight As Int
	If ImageRatio > ivr Then 'image wider than parent
		ivWidth = mBase.Width
		ivHeight = Round(ivWidth / ImageRatio)
		ImageOffset = CreatePOPoint(0, mBase.Height / 2 - ivHeight / 2)
	Else
		ivHeight = mBase.Height
		ivWidth = Round(ivHeight * ImageRatio)
		ImageOffset = CreatePOPoint(mBase.Width / 2 - ivWidth / 2, 0)
	End If
	ViewScale = ivWidth / ZoomTiles.LargePyramid.FullSize.X
	ZoomTiles.RequestScaleChanged
	SetImageViewLayout
End Sub

Public Sub Base_Resize (Width As Double, Height As Double)
	pnl.SetLayoutAnimated(0, 0, 0, Width, Height)
	cvsFG.Resize(Width, Height)
	cvsBG.Resize(Width, Height)
	TilesPanel.SetLayoutAnimated(0, 0, 0, Width, Height)
	SetImageViewLayout
	DrawOverlay
End Sub

Public Sub SetImageViewLayout
	If TilesAvailable Then
		If Not(OnlyOverlay) Then
			ZoomTiles.RequestDraw
		End If
	Else
		ScaledImageView.SetLayoutAnimated(0, ImageOffset.X, ImageOffset.Y, _
			ViewScale * ZoomTiles.LargePyramid.FullSize.X, ViewScale * ZoomTiles.LargePyramid.FullSize.Y)
	End If
	DisplayWorldAABB = CreateAABB(PnlToWorld(CreatePOPoint(0, 0)), PnlToWorld(CreatePOPoint(pnl.Width, pnl.Height)))
	DrawOverlay
End Sub

Public Sub PnlToWorld (Screen As POPoint) As POPoint
	Return CreatePOPoint((Screen.X - ImageOffset.X) / ViewScale, _
		(Screen.Y - ImageOffset.Y) / ViewScale)
End Sub

Public Sub WorldToPnl(World As POPoint) As POPoint
	Return CreatePOPoint(World.X * ViewScale + ImageOffset.X, _
		World.Y * ViewScale + ImageOffset.Y)
End Sub

Public Sub ZoomChanged (MousePoint As POPoint, ZoomDelta As Float)
	Dim MousePointWorld As POPoint = PnlToWorld(MousePoint)
	ViewScale = ViewScale * ZoomDelta
	ViewScale = Min(MaxViewScale, Max(MinViewScale, ViewScale))
	Dim NewPoint As POPoint = WorldToPnl(MousePointWorld)
	ImageOffset.X = ImageOffset.X - NewPoint.X + MousePoint.X
	ImageOffset.Y = ImageOffset.Y - NewPoint.Y + MousePoint.Y
	ZoomTiles.RequestScaleChanged
	SetImageViewLayout
	MouseManager.DrawForegroundHints
End Sub


Public Sub ClearForegroundCanvas
	cvsFG.ClearRect(cvsFG.TargetRect)
End Sub

Public Sub DrawOverlay
	If DisplayWorldAABB.IsInitialized = False Then Return
	DrawOverlayIndex = DrawOverlayIndex + 1
	Dim MyIndex As Int = DrawOverlayIndex
	cvsBG.ClearRect(cvsBG.TargetRect)
	cvsFG.ClearRect(cvsFG.TargetRect)
	Dim PolygonsToDraw As List = shapes.GetShapes(DisplayWorldAABB, MaxNumberOfVisiblePolygons)
	CurrentNumberOfVisiblePolygons = PolygonsToDraw.Size
	If CurrentNumberOfVisiblePolygons = MaxNumberOfVisiblePolygons Then
		If TooManyShapes = False Then
			TooManyShapes = True
		#if module(ZoomManager)
			ZoomManager.TooManyPolygonsStateChanges
		#End If
		End If
		Return
	End If
	If TooManyShapes Then
		TooManyShapes = False
		#if module(ZoomManager)
		ZoomManager.TooManyPolygonsStateChanges
		#End If
	End If
	Dim OptimizeLevel As Int = 0
'	If PolygonsToDraw.Size > 5000 Then
'		OptimizeLevel = 3 'only point
	If PolygonsToDraw.Size > 5000 Then
		OptimizeLevel = 2 'no fill
	End If
	DrawPolygon(CurrentPolygon, -1, cvsBG)
	Dim ChunkSize As Int = IIf(OnlyOverlay, 4000, 2000)
	Dim i As Int = 0
	For Each Entry As RTreeEntry In PolygonsToDraw
		DrawPolygon(Entry.Value, OptimizeLevel, cvsBG)
		i = i + 1
		If i Mod ChunkSize = 0 And PolygonsToDraw.Size - i > ChunkSize / 2 Then
			Sleep(10)
			If MyIndex <> DrawOverlayIndex Then
				 Return
			End If
		End If
	Next
End Sub

Public Sub DrawPolygon(Polygon As POPolygon, OptimizeLevel As Int, cvs As B4XCanvas, OverrideLineColor As Int = -2, _
		OverrideFillColor As Int = -2)
	If Polygon.Points.Size = 0 Then Return
	Dim Fill As Boolean = OptimizeLevel <= 1 And Polygon.Points.Size > 2
	OverrideFillColor = IIf(OverrideFillColor = -2, FillColor, OverrideFillColor)
	OverrideLineColor = IIf(OverrideLineColor = -2, LineColor, OverrideLineColor)
	Dim DrawShape As Boolean = OptimizeLevel <= 2 And Polygon.Points.Size > 1
	Dim FillColorLocal As Int = IIf(OptimizeLevel >= 1,FillColorOpaque, OverrideFillColor)
	Dim LineColorLocal As Int = OverrideLineColor
	Dim PointColorLocal As Int = PointColor
	Dim LocalLineWidth As Int = IIf(OptimizeLevel < 0, LineWidth * 2, LineWidth)
	If Polygon.Selected Then
		FillColorLocal = SelectedFill
		LineColorLocal = SelectedLine
		PointColorLocal = SelectedLine
	End If
	If DrawShape Then
		If Fill Then
			Dim xx(Polygon.Points.Size) As Double
			Dim yy(Polygon.Points.Size) As Double
		End If
		For i = 0 To Polygon.Points.Size - 1
			Dim p As POPoint = WorldToPnl(Polygon.Points.Get(i))
			If Fill Then
				xx(i) = p.X
				yy(i) = p.Y
			End If
			If Polygon.Points.Size > 1 Then
				Dim NextPoint As POPoint = WorldToPnl(Polygon.Points.Get((i + 1) Mod Polygon.Points.Size))
				cvs.DrawLine(p.X, p.Y, NextPoint.X, NextPoint.Y, LineColorLocal, LocalLineWidth)
			End If
			If OptimizeLevel < 0 Then
				cvs.DrawCircle(p.X, p.Y, IIf(mMode = MODE_POINT,  10, PointRadius), PointColorLocal, True, 1dip)
			End If
		Next
		If Fill Then
			cvs.As(JavaObject).RunMethod("DrawPolygonImpl", Array(xx, yy, FillColorLocal, True, (0).As(Float)))
		End If
	Else
		Dim p As POPoint = WorldToPnl(Polygon.Points.Get(0))
		cvs.DrawCircle(p.X, p.Y, IIf(mMode = MODE_POINT,  10, PointRadius), PointColorLocal, True, 1dip)
	End If
End Sub

Public Sub ClosePolygon
	If mMode = MODE_POLYGONS Then
		If CurrentPolygon.Points.Size >= 3 Then
			shapes.AddPolygon(CalcPolygon(CurrentPolygon))
		End If
	Else if mMode = MODE_SCALE Or mMode = MODE_ARROW Then
		If CurrentPolygon.Points.Size = 2 Then
			shapes.ClearAllEntries
			CurrentPolygon.Bounds = DisplayWorldAABB
			shapes.AddPolygon(CurrentPolygon)
			#if Module(ZoomManager)
			ZoomManager.ScaleLineSet(Distance(CurrentPolygon.Points.Get(0), CurrentPolygon.Points.Get(1)))
			#end if
		End If
	Else If mMode = MODE_POINT Then
		If CurrentPolygon.Points.Size = 1 Then
			shapes.ClearAllEntries
			CurrentPolygon.Bounds = DisplayWorldAABB
			shapes.AddPolygon(CurrentPolygon)
			#if Module(ZoomManager)
			ZoomManager.PointSet
			#end if
		End If
	End If
	CurrentPolygon = CreatePOPolygon
	ClearForegroundCanvas
End Sub


Public Sub Distance(p1 As POPoint, p2 As POPoint) As Double
	Return Sqrt(Power(p1.X - p2.X, 2) + Power(p1.Y - p2.Y, 2))
End Sub


Public Sub CreatePOPolygon As POPolygon
	Dim t1 As POPolygon
	t1.Initialize
	t1.Points.Initialize
	Return t1
End Sub

Public Sub CreatePOPoint (X As Double, Y As Double) As POPoint
	Dim t1 As POPoint
	t1.Initialize
	t1.X = X
	t1.Y = Y
	Return t1
End Sub

Public Sub Refresh
	DrawOverlay
End Sub

Public Sub CancelCurrent
	CurrentPolygon = CreatePOPolygon
End Sub

Public Sub PolygonBeingDrawn As Boolean
	Return CurrentPolygon.Points.Size > 0
End Sub

Public Sub Clear
	shapes.ClearAllEntries
	CancelCurrent
	Refresh
End Sub

Public Sub CalcPolygon(polygon As POPolygon) As POPolygon
	Dim TopLeft As POPoint = CreatePOPoint(999999999, 999999999)
	Dim BottomRight As POPoint
	BottomRight.Initialize
	Dim floats(polygon.Points.Size * 2 + 1) As Float
	floats(0) = polygon.Points.Size
	For i = 0 To polygon.Points.Size - 1
		Dim point As POPoint = polygon.Points.Get(i)
		floats(i * 2 + 1) = point.X
		floats(i * 2 + 2) = point.Y
		TopLeft.X = Min(point.x, TopLeft.X)
		TopLeft.Y = Min(point.Y, TopLeft.Y)
		BottomRight.X = Max(point.X, BottomRight.X)
		BottomRight.Y = Max(point.Y, BottomRight.Y)
	Next
	polygon.Bounds = CreateAABB(TopLeft, BottomRight)
	Return polygon
End Sub

Public Sub PolygonToList (p As POPolygon) As List
	Dim res As List = B4XCollections.CreateList
	For Each point As POPoint In p.Points
		res.Add(CreateMap("x": point.X, "y": point.Y))
	Next
	Return res
End Sub

Public Sub ListToPolygon (l As List) As POPolygon
	Dim pol As POPolygon = CreatePOPolygon
	For Each m As Map In l 
		pol.Points.Add(CreatePOPoint(m.Get("x"), m.Get("y")))
	Next
	Return CalcPolygon(pol)
End Sub

#if DEBUG
#if JAVA
public void RemoveWarning() throws Exception{
	anywheresoftware.b4a.shell.Shell s = anywheresoftware.b4a.shell.Shell.INSTANCE;
	java.lang.reflect.Field f = s.getClass().getDeclaredField("errorMessagesForSyncEvents");
	f.setAccessible(true);
	java.util.HashSet<String> h = (java.util.HashSet<String>)f.get(s);
	if (h == null) {
		h = new java.util.HashSet<String>();
		f.set(s, h);
	}
	h.add("pnl_focuschanged");
}
#End If
#End If

Public Sub CreateAABB (TopLeft As POPoint, BottomRight As POPoint) As AABB
	Dim t1 As AABB
	t1.Initialize
	t1.TopLeft = TopLeft
	t1.BottomRight = BottomRight
	Return t1
End Sub

Public Sub AABBFromTwoPoints(p1 As POPoint, p2 As POPoint) As AABB
	Dim t1 As AABB
	t1.Initialize
	t1.TopLeft = CreatePOPoint(Min(p1.X, p2.X), Min(p1.Y, p2.Y))
	t1.BottomRight = CreatePOPoint(Max(p1.X, p2.X), Max(p1.Y, p2.Y))
	Return t1
End Sub

Public Sub GetShapes As List
	Dim res As List = B4XCollections.CreateList
	For Each e As RTreeEntry In shapes.Tree.AllEntries
		res.Add(e.Value)
	Next
	Return res
End Sub