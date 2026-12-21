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
	Type AABB (TopLeft As POPoint, BottomRight As POPoint, LDim As Double)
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
	Public MaxNumberOfVisiblePolygons As Int = 80000
	Public CurrentNumberOfVisiblePolygons As Int
	Public SelectedLine As Int = 0xFFFF9D00
	Public SelectedFill As Int = 0x99FF9D00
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
	Public Const OPTIMIZE_NO = -1, OPTIMIZE_STANDARD = 0, OPTIMIZE_SQUEEZE = 1, OPTIMIZE_NO_WITH_POINTS = -2, _
		OPTIMIZE_NO_WITH_CLEAR = -3 As Int
	Private LastDrawnOverlayTime As Long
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

Public Sub getLargeScaleMode As Boolean
	Return shapes.LoadedCount > 2000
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

Public Sub DrawCurrentPolygon (OptimizeLevel As Int)
	If OptimizeLevel = OPTIMIZE_NO_WITH_CLEAR Then
		CurrentPolygon = CalcPolygon(CurrentPolygon)
		Dim r As B4XRect
		Dim tl As POPoint = WorldToPnl(CurrentPolygon.Bounds.TopLeft)
		Dim br As POPoint = WorldToPnl(CurrentPolygon.Bounds.BottomRight)
		r.Initialize(tl.X, tl.Y, br.X, br.Y)
		cvsBG.ClearRect(r)
		OptimizeLevel = OPTIMIZE_NO_WITH_POINTS
	End If
	DrawPolygon(CurrentPolygon, OptimizeLevel, cvsBG)
End Sub

Public Sub DrawOverlay
	If DisplayWorldAABB.IsInitialized = False Then Return
	DrawOverlayIndex = DrawOverlayIndex + 1
	Dim MyIndex As Int = DrawOverlayIndex
	If getLargeScaleMode And LastDrawnOverlayTime + IIf(OnlyOverlay, 50, 100) > DateTime.Now Then
		Sleep(16)
		If MyIndex <> DrawOverlayIndex Then
			Return
		End If
	End If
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
	Dim OptimizeLevel As Int = OPTIMIZE_STANDARD
	If PolygonsToDraw.Size > 5000 Then
		OptimizeLevel = OPTIMIZE_SQUEEZE
	End If
	DrawCurrentPolygon (OPTIMIZE_NO_WITH_POINTS)
	Dim n As Long = DateTime.Now
	Dim TooSmall As Double = 3 / ViewScale
	Dim Delta As Int = Ceil(1000 / (CurrentNumberOfVisiblePolygons + 1) * 100)
	Dim QIndex As Int = 100 - Delta
	Dim Intervals As List = B4XCollections.CreateList
	Intervals.Add(Array As Int(Max(0, QIndex), 100))
	Do While QIndex > Delta
		Intervals.Add(Array As Int(QIndex - Delta, QIndex))
		QIndex = QIndex - Delta
	Loop
	If QIndex > 0 Then
		Intervals.Add(Array As Int(0, QIndex))
	End If
	Dim IntervalCount As Int
	For Each Interval() As Int In Intervals
		Dim MinSize As Double = shapes.Q(Interval(0))
		Dim MaxSize As Double = shapes.Q(Interval(1))
		If MaxSize < TooSmall Then Exit
		For Each Entry As RTreeEntry In PolygonsToDraw
			Dim pol As POPolygon = Entry.Value
			If pol.Bounds.LDim > MaxSize Or pol.Bounds.LDim <= MinSize Or pol.Bounds.LDim < TooSmall Then Continue
			DrawPolygon(pol, OptimizeLevel, cvsBG)
		Next
		If DateTime.Now - n > IIf(IntervalCount = 0, 6, 12) Then
			LastDrawnOverlayTime = DateTime.Now
			Sleep(16)
			If MyIndex <> DrawOverlayIndex Then
				Return
			End If
			n = DateTime.Now
		End If
		IntervalCount = IntervalCount + 1
	Next
	LastDrawnOverlayTime = DateTime.Now
End Sub

Public Sub DrawPolygon(Polygon As POPolygon, OptimizeLevel As Int, cvs As B4XCanvas, OverrideLineColor As Int = -2, _
		OverrideFillColor As Int = -2)
	If Polygon.Points.Size = 0 Then Return
	Dim DrawSize As Double = IIf(OptimizeLevel <= OPTIMIZE_NO, 100, Polygon.Bounds.LDim * ViewScale)
	Dim Fill As Boolean = Polygon.Points.Size > 2 And DrawSize > 8
	OverrideFillColor = IIf(OverrideFillColor = -2, FillColor, OverrideFillColor)
	OverrideLineColor = IIf(OverrideLineColor = -2, LineColor, OverrideLineColor)
	Dim DrawShape As Boolean = Polygon.Points.Size > 1
	Dim LineColorLocal As Int = OverrideLineColor
	Dim PointColorLocal As Int = PointColor
	Dim LocalLineWidth As Int = IIf(OptimizeLevel = OPTIMIZE_NO_WITH_POINTS, LineWidth * 2, LineWidth)
	If Polygon.Selected Then
		OverrideFillColor = SelectedFill
		LineColorLocal = SelectedLine
		PointColorLocal = SelectedLine
	End If
	If DrawShape Then
		Dim SkipEdges As Int = 1
		If DrawSize < 10 And Polygon.Points.Size > 4 Then
			SkipEdges = Max(1, Polygon.Points.Size / (Max(2, DrawSize / 2)))
		End If
		If Fill Then
			Dim xx(Ceil(Polygon.Points.Size / SkipEdges)) As Double
			Dim yy(Ceil(Polygon.Points.Size / SkipEdges)) As Double
		End If
		For i = 0 To Polygon.Points.Size - 1 Step SkipEdges
			Dim p As POPoint = WorldToPnl(Polygon.Points.Get(i))
			If Fill Then
				xx(i / SkipEdges) = p.X
				yy(i / SkipEdges) = p.Y
			End If
			If Polygon.Points.Size > 1 Then
				Dim NextPoint As POPoint = WorldToPnl(Polygon.Points.Get((i + SkipEdges) Mod Polygon.Points.Size))
				cvs.DrawLine(p.X, p.Y, NextPoint.X, NextPoint.Y, LineColorLocal, LocalLineWidth)
			End If
			If OptimizeLevel = OPTIMIZE_NO_WITH_POINTS Then
				cvs.DrawCircle(p.X, p.Y, IIf(mMode = MODE_POINT,  10, PointRadius), PointColorLocal, True, 1dip)
			End If
		Next
		If Fill Then
			cvs.As(JavaObject).RunMethod("DrawPolygonImpl", Array(xx, yy, OverrideFillColor, True, (0).As(Float)))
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
	DrawOverlay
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
	For i = 0 To polygon.Points.Size - 1
		Dim point As POPoint = polygon.Points.Get(i)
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
	t1.LDim = Max(BottomRight.X - TopLeft.X, BottomRight.Y - TopLeft.Y)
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