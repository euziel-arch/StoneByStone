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
	Type POPolygon (Points As List)
	Public CurrentPolygon As POPolygon
	Public PointColor, LineColor, FillColor, TempLineColor As Int
	Public PointRadius, LineWidth As Double
	Public Polygons As List
	Private Const FirstPointDistance As Double = 8
	Public ImageSize As POPoint
	Private ImageScale As Double
	Private FirstMoveDone As Boolean
	Private CurrentMousePoint As POPoint
	Private ImageOffset As POPoint
	Public PolygonMode As Boolean
	Public ZoomManager As ZoomManager 'ignore
	Public NoDrawing As Boolean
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
	#if B4J
	Dim jo As JavaObject = pnl
	Dim ScrollEvent As JavaObject = jo.CreateEventFromUI("javafx.event.EventHandler", "ScrollChanged", Null)
	jo.RunMethod("setOnScroll", Array(ScrollEvent))
	#Else If B4A
	Dim jo As JavaObject = pnl
	Dim TouchListener As Object = jo.CreateEvent("android.view.View$OnTouchListener", "TouchListener", False)
	jo.RunMethod("setOnTouchListener", Array(TouchListener))
	Dim ScaleListener As Object = jo.CreateEventFromUI("android.view.ScaleGestureDetector$OnScaleGestureListener", "ScaleListener", True)
	Dim ctxt As JavaObject
	ctxt.InitializeContext
	ScaleDetector.InitializeNewInstance("android.view.ScaleGestureDetector", Array(ctxt, ScaleListener))
	Dim version As JavaObject
	Dim sdk As Int = version.InitializeStatic("android.os.Build$VERSION").GetField("SDK_INT")
	If sdk >= 19 Then
		ScaleDetector.RunMethod("setQuickScaleEnabled", Array(False))
	End If
	#Else If B4i
	Dim nme As NativeObject = Me
	Dim no As NativeObject = pnl
	no.RunMethod("addGestureRecognizer:", Array(nme.RunMethod("CreateRecognizer", Null)))
	#end if
	CurrentPolygon = CreatePOPolygon
	PointColor = xui.PaintOrColorToColor(Props.Get("PointColor"))
	LineColor = xui.PaintOrColorToColor(Props.Get("LineColor"))
	FillColor = xui.PaintOrColorToColor(Props.Get("FillColor"))
	TempLineColor = xui.PaintOrColorToColor(Props.Get("TempLineColor"))
	PointRadius = Props.Get("PointRadius")
	LineWidth = Props.Get("LineWidth")
	Polygons = B4XCollections.CreateList
End Sub

#if B4J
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
#end if

Public Sub SetBitmap(bmp As B4XBitmap)
	If Initialized(bmp) = False Then
		ImageView.SetBitmap(Null)
		Return
	Else
		ImageView.SetBitmap(bmp)
		ImageSize = CreatePOPoint(bmp.Width, bmp.Height)
	End If
	#if B4A
	Dim iv As ImageView = ImageView
	iv.Gravity = Gravity.FILL
	#End If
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
		If FirstMoveDone = False And Distance(CreatePOPoint(X1, Y1), pnlStartPoint) < 100 Then Return
		FirstMoveDone = True
			ImageOffset.x = Min(0.5 * mBase.Width, pnlBGStartPoint.X + 1.2 * (X1 - pnlStartPoint.X))
		ImageOffset.x = Max(-(ImageView.Width - 0.5 * mBase.Width), ImageOffset.x)
		ImageOffset.Y = Min(0.5 * mBase.Height, pnlBGStartPoint.Y + 1.2 * (Y1 - pnlStartPoint.Y))
		ImageOffset.Y = Max(-(ImageView.Height - 0.5 * mBase.Height), ImageOffset.Y)
		SetImageViewLayout

	Else If Action = pnl.TOUCH_ACTION_MOVE_NOTOUCH Then
		CurrentMousePoint = CreatePOPoint(X1, Y1)
		cvsFG.ClearRect(cvsFG.TargetRect)
		If CurrentPolygon.Points.Size >= 1 Then
			Dim FirstPoint As POPoint = WorldToPnl(CurrentPolygon.Points.Get(0))
			cvsFG.DrawLine(FirstPoint.X, FirstPoint.Y, X1, Y1, TempLineColor, LineWidth)
			If PolygonMode And CurrentPolygon.Points.Size >= 2 Then
				Dim LastPoint As POPoint = WorldToPnl(CurrentPolygon.Points.Get(CurrentPolygon.Points.Size - 1))
				cvsFG.DrawLine(LastPoint.X, LastPoint.Y, X1, Y1, TempLineColor, LineWidth)
			End If
			If PolygonMode And Distance(FirstPoint, CurrentMousePoint) < FirstPointDistance And CurrentPolygon.Points.Size > 1 Then
				cvsFG.DrawCircle(FirstPoint.X, FirstPoint.Y, FirstPointDistance, xui.Color_Red, True, 0)
			End If
		End If
	End If
End Sub

Private Sub pnl_MouseClicked (EventData As MouseEvent)
	If ImageScale = 0 Or NoDrawing Then Return
	Dim po As POPoint = CreatePOPoint(EventData.X, EventData.Y)
	If DateTime.Now - ClickStart < ClickThreshold And Distance(po, pnlStartPoint) < 50 Then
		Dim NewPoint As POPoint = PnlToWorld(CreatePOPoint(EventData.X, EventData.Y))
		If EventData.ClickCount = 2 Then
			ClosePolygon
		Else If CurrentPolygon.Points.Size > 0 And Distance(WorldToPnl(CurrentPolygon.Points.Get(0)), po) < FirstPointDistance Then
			ClosePolygon
		Else
			CurrentPolygon.Points.Add(NewPoint)
			If Not(PolygonMode) And CurrentPolygon.Points.Size = 2 Then ClosePolygon
		End If
		DrawOverlay
		EventData.Consume
	End If
End Sub


Private Sub DrawOverlay
	cvsBG.ClearRect(cvsBG.TargetRect)
	cvsFG.ClearRect(cvsFG.TargetRect)
	For Each Polygon In Polygons
		DrawPolygon(Polygon)
	Next
	DrawPolygon(CurrentPolygon)
End Sub

Private Sub DrawPolygon(polygon As POPolygon)
	Dim xx(polygon.Points.Size) As Double
	Dim yy(polygon.Points.Size) As Double
	For i = 0 To polygon.Points.Size - 1
		Dim p As POPoint = WorldToPnl(polygon.Points.Get(i))
		xx(i) = p.X
		yy(i) = p.Y
		If polygon.Points.Size > 1 Then
			Dim NextPoint As POPoint = WorldToPnl(polygon.Points.Get((i + 1) Mod polygon.Points.Size))
			cvsBG.DrawLine(p.X, p.Y, NextPoint.X, NextPoint.Y, LineColor, LineWidth)
		End If
		cvsBG.DrawCircle(p.X, p.Y, PointRadius, PointColor, True, 1dip)
	Next
	If PolygonMode Then
		cvsBG.As(JavaObject).RunMethod("DrawPolygonImpl", Array(xx, yy, FillColor, True, (0).As(Float)))
	End If
End Sub

Public Sub ClosePolygon
	If PolygonMode Then
		If CurrentPolygon.Points.Size >= 3 Then
			Polygons.Add(CurrentPolygon)
		End If
	Else
		If CurrentPolygon.Points.Size = 2 Then
			Polygons.Clear
			Polygons.Add(CurrentPolygon)
			ZoomManager.ScaleLineSet(Distance(CurrentPolygon.Points.Get(0), CurrentPolygon.Points.Get(1)))
		End If
	End If
	CurrentPolygon = CreatePOPolygon
	cvsFG.ClearRect(cvsFG.TargetRect)
End Sub



#if OBJC
- (NSObject*) CreateRecognizer{
 	 UIPinchGestureRecognizer  *rec = [[UIPinchGestureRecognizer  alloc] initWithTarget:self action:@selector(action:)];
	return rec;
}
-(void) action:(UIPanGestureRecognizer*)rec {
	[self.bi raiseEvent:nil event:@"pinch_event:" params:@[rec]];
}
#End If

Private Sub Distance(p1 As POPoint, p2 As POPoint) As Double
	Return Sqrt(Power(p1.X - p2.X, 2) + Power(p1.Y - p2.Y, 2))
End Sub


Private Sub CreatePOPolygon As POPolygon
	Dim t1 As POPolygon
	t1.Initialize
	t1.Points.Initialize
	Return t1
End Sub

Private Sub CreatePOPoint (X As Double, Y As Double) As POPoint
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
	Return pol
End Sub