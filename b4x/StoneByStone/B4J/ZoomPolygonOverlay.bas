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
	Private pnlBGStartPoint, pnlStartPoint As POPoint
	Public ClickThreshold As Int = 200
	Private ClickStart As Long
	Private DisableClickEvent As Boolean 'ignore
	
	Public cvsFG, cvsBG As B4XCanvas
	Type POPoint (X As Double, Y As Double)
	Type POPolygon (Points As List, TopLeft As POPoint, BottomRight As POPoint, Selected As Boolean)
	Public CurrentPolygon As POPolygon
	Public PointColor, LineColor, FillColor, FillColorOpaque, TempLineColor As Int
	Public PointRadius, LineWidth As Double
	Public Polygons As List
	Private Const FirstPointDistance As Double = 8
	Private DistanceBeforeStartingToMove As Int
	Public ViewScale, MinViewScale, MaxViewScale As Double
	Private FirstMoveDone As Boolean
	Private CurrentMousePoint As POPoint
	Public ImageOffset As POPoint
	Public LargeImagesThresholdScale As Double
	Private mMode As Int
	Public Const MODE_POLYGONS = 1, MODE_SCALE = 2, MODE_ARROW = 3, MODE_NONE = 4, MODE_POINT = 5 As Int
	#if Module(ZoomManager)
	Public ZoomManager As ZoomManager 'ignore
	#End If
	Private CurrentVisiblePolygons As List 'ignore
	Public MaxNumberOfVisiblePolygons As Int = 10000
	Public SelectionEnabled As Boolean = True
	Public SelectedLine As Int = xui.Color_Yellow
	Public SelectedFill As Int = 0x99FFFF00
	Private SelectedCount As Int
	Private fx As JFX
	Public CtrlHeld As Boolean
	Private ZoomTiles As ZoomTiles 'ignore
	Public TilesPanel As B4XView
	Public TilesAvailable As Boolean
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
	pnl = xui.CreatePanel("pnl")
	mBase.AddView(pnl, 0, 0, mBase.Width, mBase.Height)
	pnl.AddView(ScaledImageView, 0, 0, mBase.Width, mBase.Height)
	pnl.Color = xui.Color_LightGray
	pnl.As(Pane).Style = mBase.As(Pane).Style
	cvsFG.Initialize(pnl)
	cvsBG.Initialize(pnl)
	TilesPanel = xui.CreatePanel("")
	TilesPanel.Color = xui.Color_Transparent
	pnl.AddView(TilesPanel, 0, 0, pnl.Width, pnl.Height)
	TilesPanel.SendToBack
	ScaledImageView.SendToBack
	Dim jo As JavaObject = pnl
	Dim ScrollEvent As JavaObject = jo.CreateEventFromUI("javafx.event.EventHandler", "ScrollChanged", Null)
	jo.RunMethod("setOnScroll", Array(ScrollEvent))
	CurrentPolygon = CreatePOPolygon
	PointColor = xui.PaintOrColorToColor(Props.Get("PointColor"))
	LineColor = xui.PaintOrColorToColor(Props.Get("LineColor"))
	FillColor = xui.PaintOrColorToColor(Props.Get("FillColor"))
	FillColorOpaque = Bit.Or(0xff000000, FillColor)
	TempLineColor = xui.PaintOrColorToColor(Props.Get("TempLineColor"))
	PointRadius = Props.Get("PointRadius")
	LineWidth = Props.Get("LineWidth")
	Polygons = B4XCollections.CreateList
	pnl.As(Pane).PickOnBounds = True
	setMode(MODE_NONE)
	Dim r As Reflector
	r.Target = pnl
	r.AddEventHandler("Main_KeyPressed", "javafx.scene.input.KeyEvent.KEY_PRESSED")
	r.AddEventHandler("Main_KeyPressed", "javafx.scene.input.KeyEvent.KEY_RELEASED")
	ZoomTiles.Initialize(Me)
	#if DEBUG
	Me.As(JavaObject).RunMethod("RemoveWarning")
	#End If
End Sub

Private Sub Main_KeyPressed_Event(e As Event)
	Dim jo As JavaObject = e
	Dim KeyCode As String = jo.RunMethod("getCode")
	Dim EventType As String = jo.RunMethod("getEventType")
	Select EventType
		Case "KEY_PRESSED"
			Select KeyCode
				Case "ESCAPE"
					Log("ESC")
				Case "CONTROL"
					CtrlHeld = True
			End Select
		Case "KEY_RELEASED"
			If KeyCode = "CONTROL" Then
				CtrlHeld = False
			End If
	End Select
	e.Consume
End Sub

Private Sub ScrollChanged_Event (MethodName As String, Args() As Object) As Object
	If MethodName = "handle" Then
		Dim ev As JavaObject = Args(0)
		Dim delta As Float = ev.RunMethod("getDeltaY", Null)
		Dim Zoom As Float
		If delta > 0 Then
			Zoom = 1.1
		Else
			Zoom = 0.9
		End If
		ZoomChanged(CreatePOPoint(ev.RunMethod("getX"), ev.RunMethod("getY")), Zoom)
	End If
	Return Null
End Sub

Private Sub pnl_FocusChanged (HasFocus As Boolean)
	mBase.SetColorAndBorder(xui.Color_Transparent, IIf(HasFocus, 1dip, 0), 0xff039ED3, 0)
End Sub

Public Sub setMode (m As Int)
	mMode = m
	If mMode = MODE_NONE Then
		DistanceBeforeStartingToMove = 0
	Else
		DistanceBeforeStartingToMove = 50
	End If
	Clear
End Sub

Public Sub getMode As Int
	Return mMode
End Sub

Public Sub SetBitmap(TilesFolder As String, ScaledBitmap As B4XBitmap)
	TilesAvailable = TilesFolder <> ""
	ZoomTiles.SetImages(TilesFolder, ScaledBitmap)
	If Initialized(ScaledBitmap) = False Then
		ScaledImageView.SetBitmap(Null)
		Return
	Else
		ScaledImageView.SetBitmap(ScaledBitmap)
	End If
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
	ViewScale = ivWidth / ZoomTiles.FullSize.X
	CalcThreshold
	SetImageViewLayout
End Sub

Public Sub Base_Resize (Width As Double, Height As Double)
	pnl.SetLayoutAnimated(0, 0, 0, Width, Height)
	cvsFG.Resize(Width, Height)
	cvsBG.Resize(Width, Height)
	TilesPanel.SetLayoutAnimated(0, 0, 0, Width, Height)
	CalcThreshold
	SetImageViewLayout
	DrawOverlay
End Sub

Private Sub CalcThreshold
	LargeImagesThresholdScale = ZoomTiles.CalcThresholdBasedOnMemory(pnl.Width, pnl.Height)
	MinViewScale = Min(pnl.Width / ZoomTiles.FullSize.X, pnl.Height / ZoomTiles.FullSize.Y)
	MaxViewScale = 4
End Sub

Private Sub SetImageViewLayout
	If ViewScale > LargeImagesThresholdScale Then
		ZoomTiles.DrawTiles
		ScaledImageView.Visible = False
		TilesPanel.Visible = True
	Else
		TilesPanel.Visible = False
		ScaledImageView.Visible = True
		ScaledImageView.SetLayoutAnimated(0, ImageOffset.X, ImageOffset.Y, _
			ViewScale * ZoomTiles.FullSize.X, ViewScale * ZoomTiles.FullSize.Y)
	End If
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
	SetImageViewLayout
	pnl_Touch(pnl.TOUCH_ACTION_MOVE_NOTOUCH, CurrentMousePoint.X, CurrentMousePoint.Y)
End Sub


Private Sub pnl_Touch (Action As Int, X1 As Float, Y1 As Float)
	If ViewScale = 0 Then Return
	If Action = pnl.TOUCH_ACTION_DOWN Then
		pnlBGStartPoint = CreatePOPoint(ImageOffset.X, ImageOffset.y)
		pnlStartPoint = CreatePOPoint(X1, Y1)
		FirstMoveDone = False
		If xui.IsB4A = False Then ClickStart = DateTime.Now
	Else If Action = pnl.TOUCH_ACTION_MOVE Then
		If FirstMoveDone = False And Distance(CreatePOPoint(X1, Y1), pnlStartPoint) < DistanceBeforeStartingToMove Then Return
		FirstMoveDone = True
		ImageOffset.x = Min(0.5 * mBase.Width, pnlBGStartPoint.X + 1.2 * (X1 - pnlStartPoint.X))
		ImageOffset.x = Max(-(ViewScale * ZoomTiles.FullSize.X - 0.5 * mBase.Width), ImageOffset.x)
		ImageOffset.Y = Min(0.5 * mBase.Height, pnlBGStartPoint.Y + 1.2 * (Y1 - pnlStartPoint.Y))
		ImageOffset.Y = Max(-(ViewScale * ZoomTiles.FullSize.Y - 0.5 * mBase.Height), ImageOffset.Y)
		SetImageViewLayout

	Else If Action = pnl.TOUCH_ACTION_MOVE_NOTOUCH Then
		CurrentMousePoint = CreatePOPoint(X1, Y1)
		cvsFG.ClearRect(cvsFG.TargetRect)
		If CurrentPolygon.Points.Size >= 1 And (mMode = MODE_ARROW Or mMode = MODE_POLYGONS Or mMode = MODE_SCALE) Then
			Dim FirstPoint As POPoint = WorldToPnl(CurrentPolygon.Points.Get(0))
			cvsFG.DrawLine(FirstPoint.X, FirstPoint.Y, X1, Y1, TempLineColor, LineWidth)
			If mMode = MODE_POLYGONS And CurrentPolygon.Points.Size >= 2 Then
				Dim LastPoint As POPoint = WorldToPnl(CurrentPolygon.Points.Get(CurrentPolygon.Points.Size - 1))
				cvsFG.DrawLine(LastPoint.X, LastPoint.Y, X1, Y1, TempLineColor, LineWidth)
			End If
			If mMode = MODE_POLYGONS And Distance(FirstPoint, CurrentMousePoint) < FirstPointDistance And CurrentPolygon.Points.Size > 1 Then
				cvsFG.DrawCircle(FirstPoint.X, FirstPoint.Y, FirstPointDistance, xui.Color_Red, True, 0)
			End If
		Else If SelectionEnabled And CurrentPolygon.Points.Size = 0 Then
			Dim Hovered As POPolygon = FindTopPolygon(PnlToWorld(CurrentMousePoint), CurrentVisiblePolygons)
			If Initialized(Hovered) Then DrawPolygon(Hovered, 0, cvsFG, xui.Color_Yellow)
		End If
	End If
End Sub

Private Sub pnl_MouseEntered (EventData As MouseEvent)
	If Initialized(ZoomTiles.mScaledBitmap) Then
		pnl.RequestFocus
	End If
	EventData.Consume
End Sub

Private Sub pnl_MouseClicked (EventData As MouseEvent)
	EventData.Consume
	If ViewScale = 0 Or mMode = MODE_NONE Then Return
	Dim Po As POPoint = CreatePOPoint(EventData.X, EventData.Y)
	If DateTime.Now - ClickStart < ClickThreshold And Distance(Po, pnlStartPoint) < 50 Then
		Dim NewPoint As POPoint = PnlToWorld(CreatePOPoint(EventData.X, EventData.Y))
		Dim ClickHandled As Boolean
		If CurrentPolygon.Points.Size = 0 Then
			Dim PolygonUnderMouse As POPolygon = FindTopPolygon(NewPoint, CurrentVisiblePolygons)
			If Initialized(PolygonUnderMouse) Then
				PolygonUnderMouse.Selected = Not(PolygonUnderMouse.Selected)
				ClickHandled = True
			End If
		End If
		If ClickHandled = False Then
			If EventData.ClickCount = 2 Then
				ClosePolygon
			Else If CurrentPolygon.Points.Size > 0 And Distance(WorldToPnl(CurrentPolygon.Points.Get(0)), Po) < FirstPointDistance Then
				ClosePolygon
			Else
				CurrentPolygon.Points.Add(NewPoint)
				If (mMode = MODE_SCALE Or mMode = MODE_ARROW) And CurrentPolygon.Points.Size = 2 Then ClosePolygon
				If mMode = MODE_POINT And CurrentPolygon.Points.Size = 1 Then ClosePolygon
			End If
		End If
		DrawOverlay
	End If
End Sub

Private Sub ClearSelection
	If SelectedCount = 0 Then Return
	For Each po As POPolygon In Polygons
		po.Selected = False
	Next
	SelectedCount = 0
End Sub

Private Sub FindTopPolygon (Point As POPoint, All As List) As POPolygon
	Dim res As POPolygon
	For Each pol As POPolygon In All
		If PointInRectangle(Point, pol.TopLeft, pol.BottomRight) Then
			If PointInsidePolygon(Point, pol) Then
				res = pol
			End If
		End If
	Next
	Return res
End Sub


Private Sub PointInsidePolygon(Point As POPoint, Polygon As POPolygon) As Boolean
	Dim IntersectingEdges As Int
	For i = 0 To Polygon.Points.Size - 1
		Dim p1 As POPoint = Polygon.Points.Get(i)
		Dim p2 As POPoint = Polygon.Points.Get((i + 1) Mod Polygon.Points.Size)
		If (p1.Y > Point.Y) = (p2.Y > Point.Y) Then Continue
		If p1.X < Point.X And p2.X < Point.X Then Continue
		If p1.X = p2.X Then
			IntersectingEdges = IntersectingEdges + 1
			Continue
		End If
		Dim a As Double = (p2.Y - p1.Y) / (p2.X - p1.X)
		Dim X_Intersection As Double = (Point.Y - p1.Y) / a + p1.X
		If X_Intersection > Point.X Then
			IntersectingEdges = IntersectingEdges + 1
		End If
	Next
	Return IntersectingEdges Mod 2 = 1
End Sub

Private Sub PointInRectangle(Point As POPoint, TopLeft As POPoint, BottomRight As POPoint) As Boolean
	Return Point.X >= TopLeft.X And Point.Y >= TopLeft.Y And Point.X <= BottomRight.X And Point.Y <= BottomRight.Y
End Sub

Private Sub DrawOverlay
	Dim n As Long = DateTime.Now
	Dim TopLeft As POPoint = PnlToWorld(CreatePOPoint(0, 0))
	Dim BottomRight As POPoint = PnlToWorld(CreatePOPoint(pnl.Width, pnl.Height))
	cvsBG.ClearRect(cvsBG.TargetRect)
	cvsFG.ClearRect(cvsFG.TargetRect)
	Dim PolygonsToDraw As List = B4XCollections.CreateList
	For Each Polygon As POPolygon In Polygons
		If Polygon.TopLeft.X > BottomRight.X Then Continue
		If Polygon.TopLeft.Y > BottomRight.Y Then Continue
		If Polygon.BottomRight.X < TopLeft.X Then Continue
		If Polygon.BottomRight.Y < TopLeft.Y Then Continue
		PolygonsToDraw.Add(Polygon)
		If PolygonsToDraw.Size >= MaxNumberOfVisiblePolygons Then Exit
	Next
	Dim OptimizeLevel As Int = 0
	If PolygonsToDraw.Size > 5000 Then
		OptimizeLevel = 3 'only point
	Else If PolygonsToDraw.Size > 3000 Then
		OptimizeLevel = 2 'no fill
'	Else If PolygonsToDraw.Size > 1000 Then
'		OptimizeLevel = 0 'opaque
	End If
	For Each Polygon As POPolygon In PolygonsToDraw
		DrawPolygon(Polygon, OptimizeLevel, cvsBG)
	Next
	DrawPolygon(CurrentPolygon, -1, cvsBG)
	Dim DrawingTime As Int = DateTime.Now - n
	If DrawingTime > 15 Then
		Log("drawing: " & PolygonsToDraw.Size)
		Log("DrawOverlay: " & (DrawingTime))
	End If
	CurrentVisiblePolygons = PolygonsToDraw
End Sub

Private Sub DrawPolygon(Polygon As POPolygon, OptimizeLevel As Int, cvs As B4XCanvas, OverrideLineColor As Int = LineColor)
	Dim Fill As Boolean = OptimizeLevel <= 1 And Polygon.Points.Size > 2
	Dim DrawShape As Boolean = OptimizeLevel <= 2
	Dim FillColorLocal As Int = IIf(OptimizeLevel >= 1,FillColorOpaque, FillColor)
	Dim LineColorLocal As Int = OverrideLineColor
	If Polygon.Selected Then
		FillColorLocal = SelectedFill
		LineColorLocal = SelectedLine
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
				cvs.DrawLine(p.X, p.Y, NextPoint.X, NextPoint.Y, LineColorLocal, LineWidth)
			End If
			If OptimizeLevel < 0 Then
				cvs.DrawCircle(p.X, p.Y, IIf(mMode = MODE_POINT,  10, PointRadius), PointColor, True, 1dip)
			End If
		Next
		If Fill Then
			cvs.As(JavaObject).RunMethod("DrawPolygonImpl", Array(xx, yy, FillColorLocal, True, (0).As(Float)))
		End If
	Else
		Dim p As POPoint = WorldToPnl(Polygon.Points.Get(0))
		cvs.DrawCircle(p.X, p.Y, IIf(mMode = MODE_POINT,  10, PointRadius), PointColor, True, 1dip)
	End If
End Sub

Public Sub ClosePolygon
	If mMode = MODE_POLYGONS Then
		If CurrentPolygon.Points.Size >= 3 Then
			Polygons.Add(CalcPolygon(CurrentPolygon))
		End If
	Else if mMode = MODE_SCALE Or mMode = MODE_ARROW Then
		If CurrentPolygon.Points.Size = 2 Then
			Polygons.Clear
			Polygons.Add(CurrentPolygon)
			#if Module(ZoomManager)
			ZoomManager.ScaleLineSet(Distance(CurrentPolygon.Points.Get(0), CurrentPolygon.Points.Get(1)))
			#end if
		End If
	Else If mMode = MODE_POINT Then
		If CurrentPolygon.Points.Size = 1 Then
			Polygons.Clear
			Polygons.Add(CurrentPolygon)
			#if Module(ZoomManager)
			ZoomManager.PointSet
			#end if
		End If
	End If
	CurrentPolygon = CreatePOPolygon
	cvsFG.ClearRect(cvsFG.TargetRect)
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
	Refresh
End Sub

Public Sub getPolygonBeingDrawn As Boolean
	Return CurrentPolygon.Points.Size > 0
End Sub

Public Sub Clear
	Polygons.Initialize
	CancelCurrent
End Sub

Public Sub CalcPolygon(polygon As POPolygon) As POPolygon
	Dim TopLeft As POPoint = CreatePOPoint(999999999, 999999999)
	Dim BottomRight As POPoint
	BottomRight.Initialize
	For Each point As POPoint In polygon.Points
		TopLeft.X = Min(point.x, TopLeft.X)
		TopLeft.Y = Min(point.Y, TopLeft.Y)
		BottomRight.X = Max(point.X, BottomRight.X)
		BottomRight.Y = Max(point.Y, BottomRight.Y)
	Next
	polygon.TopLeft = TopLeft
	polygon.BottomRight = BottomRight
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