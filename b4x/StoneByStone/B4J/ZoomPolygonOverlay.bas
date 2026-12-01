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
	Public ImageView As B4XView
	Private pnl As B4XView
	Private ImageRatio As Double
	#if B4A
	Private ScaleDetector As JavaObject
	Private PrevSpan As Float
	#Else If B4i
	Private PreNumberOfTouches As Int
	#End If
	Private pnlBGStartPoint, pnlStartPoint As POPoint
	Public ClickThreshold As Int = 200
	Private ClickStart As Long
	Private DisableClickEvent As Boolean 'ignore
	
	Public cvsFG, cvsBG As B4XCanvas
	Type POPoint (X As Double, Y As Double)
	Type POPolygon (Points As List, TopLeft As POPoint, BottomRight As POPoint)
	Public CurrentPolygon As POPolygon
	Public PointColor, LineColor, FillColor, FillColorOpaque, TempLineColor As Int
	Public PointRadius, LineWidth As Double
	Public Polygons As List
	Private Const FirstPointDistance As Double = 8
	Private DistanceBeforeStartingToMove As Int
	Public ImageSize As POPoint
	Private ImageScale As Double
	Private FirstMoveDone As Boolean
	Private CurrentMousePoint As POPoint
	Private ImageOffset As POPoint
	Private mMode As Int
	Public Const MODE_POLYGONS = 1, MODE_SCALE = 2, MODE_ARROW = 3, MODE_NONE = 4, MODE_POINT = 5 As Int
	#if Module(ZoomManager)
	Public ZoomManager As ZoomManager 'ignore
	#End If
	Private CurrentVisiblePolygons As List 'ignore
	Public MaxNumberOfVisiblePolygons As Int = 10000
End Sub

Public Sub Initialize (Callback As Object, EventName As String)
	mEventName = EventName
	mCallBack = Callback
End Sub

'Base type must be Object
Public Sub DesignerCreateView (Base As Object, Lbl As Label, Props As Map)
	mBase = Base
	Tag = mBase.Tag
	mBase.Tag = Me
	mBase.SetColorAndBorder(mBase.Color, 0, 0, 0)
	Dim IV As ImageView
	IV.Initialize("")
	ImageView = IV
	pnl = xui.CreatePanel("pnl")
	mBase.AddView(pnl, 0, 0, mBase.Width, mBase.Height)
	pnl.AddView(ImageView, 0, 0, mBase.Width, mBase.Height)
	cvsFG.Initialize(pnl)
	cvsBG.Initialize(pnl)
	ImageView.SendToBack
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
	setMode(MODE_NONE)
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

Public Sub SetBitmap(bmp As B4XBitmap)
	If Initialized(bmp) = False Then
		ImageView.SetBitmap(Null)
		Return
	Else
		ImageView.SetBitmap(bmp)
		ImageSize = CreatePOPoint(bmp.Width, bmp.Height)
	End If
	ImageRatio = bmp.Width / bmp.Height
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
	ImageScale = ivWidth / ImageSize.X
	SetImageViewLayout
End Sub

Public Sub Base_Resize (Width As Double, Height As Double)
	pnl.SetLayoutAnimated(0, 0, 0, Width, Height)
	cvsFG.Resize(Width, Height)
	cvsBG.Resize(Width, Height)
	DrawOverlay
End Sub

Private Sub SetImageViewLayout
	ImageView.SetLayoutAnimated(0, ImageOffset.X, ImageOffset.Y, ImageScale * ImageSize.X, ImageScale * ImageSize.Y)
	DrawOverlay
End Sub

Private Sub PnlToWorld (Screen As POPoint) As POPoint
	Return CreatePOPoint((Screen.X - ImageOffset.X) / ImageScale, _
		(Screen.Y - ImageOffset.Y) / ImageScale)
End Sub

Private Sub WorldToPnl(World As POPoint) As POPoint
	Return CreatePOPoint(World.X * ImageScale + ImageOffset.X, _
		World.Y * ImageScale + ImageOffset.Y)
End Sub

Private Sub ZoomChanged (MousePoint As POPoint, ZoomDelta As Float)
	Dim MousePointWorld As POPoint = PnlToWorld(MousePoint)
	ImageScale = ImageScale * ZoomDelta
	ImageScale = Max(0.2, Min(4, ImageScale))
	Dim NewPoint As POPoint = WorldToPnl(MousePointWorld)
	ImageOffset.X = ImageOffset.X - NewPoint.X + MousePoint.X
	ImageOffset.Y = ImageOffset.Y - NewPoint.Y + MousePoint.Y
	SetImageViewLayout
	pnl_Touch(pnl.TOUCH_ACTION_MOVE_NOTOUCH, CurrentMousePoint.X, CurrentMousePoint.Y)
End Sub


Private Sub pnl_Touch (Action As Int, X1 As Float, Y1 As Float)
	If ImageScale = 0 Then Return
	If Action = pnl.TOUCH_ACTION_DOWN Then
		pnlBGStartPoint = CreatePOPoint(ImageView.Left, ImageView.Top)
		pnlStartPoint = CreatePOPoint(X1, Y1)
		FirstMoveDone = False
		If xui.IsB4A = False Then ClickStart = DateTime.Now
	Else If Action = pnl.TOUCH_ACTION_MOVE Then
		If FirstMoveDone = False And Distance(CreatePOPoint(X1, Y1), pnlStartPoint) < DistanceBeforeStartingToMove Then Return
		FirstMoveDone = True
			ImageOffset.x = Min(0.5 * mBase.Width, pnlBGStartPoint.X + 1.2 * (X1 - pnlStartPoint.X))
		ImageOffset.x = Max(-(ImageView.Width - 0.5 * mBase.Width), ImageOffset.x)
		ImageOffset.Y = Min(0.5 * mBase.Height, pnlBGStartPoint.Y + 1.2 * (Y1 - pnlStartPoint.Y))
		ImageOffset.Y = Max(-(ImageView.Height - 0.5 * mBase.Height), ImageOffset.Y)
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
		End If
	End If
End Sub

Private Sub pnl_MouseClicked (EventData As MouseEvent)
	If ImageScale = 0 Or mMode = MODE_NONE Then Return
	Dim po As POPoint = CreatePOPoint(EventData.X, EventData.Y)
	If DateTime.Now - ClickStart < ClickThreshold And Distance(po, pnlStartPoint) < 50 Then
		Dim NewPoint As POPoint = PnlToWorld(CreatePOPoint(EventData.X, EventData.Y))
		If EventData.ClickCount = 2 Then
			ClosePolygon
		Else If CurrentPolygon.Points.Size > 0 And Distance(WorldToPnl(CurrentPolygon.Points.Get(0)), po) < FirstPointDistance Then
			ClosePolygon
		Else
			CurrentPolygon.Points.Add(NewPoint)
			If (mMode = MODE_SCALE Or mMode = MODE_ARROW) And CurrentPolygon.Points.Size = 2 Then ClosePolygon
			If mMode = MODE_POINT And CurrentPolygon.Points.Size = 1 Then ClosePolygon
		End If
		DrawOverlay
		EventData.Consume
	End If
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
		DrawPolygon(Polygon, OptimizeLevel)
	Next
	DrawPolygon(CurrentPolygon, -1)
	Dim DrawingTime As Int = DateTime.Now - n
	If DrawingTime > 15 Then
		Log("drawing: " & PolygonsToDraw.Size)
		Log("DrawOverlay: " & (DrawingTime))
	End If
	CurrentVisiblePolygons = PolygonsToDraw
End Sub

Private Sub DrawPolygon(Polygon As POPolygon, OptimizeLevel As Int)
	Dim Fill As Boolean = OptimizeLevel <= 1 And Polygon.Points.Size > 2
	Dim DrawShape As Boolean = OptimizeLevel <= 2
	Dim FillColorLocal As Int = IIf(OptimizeLevel >= 1,FillColorOpaque, FillColor)
	Dim LineColorLocal As Int = IIf(Fill, LineColor, FillColorOpaque)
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
				cvsBG.DrawLine(p.X, p.Y, NextPoint.X, NextPoint.Y, LineColorLocal, LineWidth)
			End If
			If OptimizeLevel < 0 Then
				cvsBG.DrawCircle(p.X, p.Y, IIf(mMode = MODE_POINT,  10, PointRadius), PointColor, True, 1dip)
			End If
		Next
		If Fill Then
			cvsBG.As(JavaObject).RunMethod("DrawPolygonImpl", Array(xx, yy, FillColorLocal, True, (0).As(Float)))
		End If
	Else
		Dim p As POPoint = WorldToPnl(Polygon.Points.Get(0))
		cvsBG.DrawCircle(p.X, p.Y, IIf(mMode = MODE_POINT,  10, PointRadius), PointColor, True, 1dip)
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