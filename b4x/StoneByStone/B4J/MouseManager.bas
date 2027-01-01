B4J=true
Group=Map
ModulesStructureVersion=1
Type=Class
Version=10.7
@EndOfDesignText@
Sub Class_Globals
	Private mZoom As ZoomPolygonOverlay
	Public pnl As B4XView
	Private xui As XUI
	Private fx As JFX
	Private Const FirstPointDistance As Double = 8
	Private DistanceBeforeStartingSelectionWindow As Int = 20
	Private SelectionWindowStart As Boolean
	Private CurrentMousePoint As POPoint
	Private pnlBGStartPoint, pnlStartPoint As POPoint
	Public CtrlHeld As Boolean
	Public ClickThreshold As Int = 200
	Private ClickStart As Long
	Private SelectionColor As Int = 0xFFFF9D00
	Private LassoPoints As POPolygon
	Private DrawSelectedPolygons As Boolean
End Sub

Public Sub Initialize (Zoom As ZoomPolygonOverlay)
	mZoom = Zoom
	pnl = xui.CreatePanel("pnl")
	Dim r As Reflector
	r.Target = pnl
	r.AddEventHandler("Main_KeyPressed", "javafx.scene.input.KeyEvent.KEY_PRESSED")
	r.AddEventHandler("Main_KeyPressed", "javafx.scene.input.KeyEvent.KEY_RELEASED")
	Dim jo As JavaObject = pnl
	Dim ScrollEvent As JavaObject = jo.CreateEventFromUI("javafx.event.EventHandler", "ScrollChanged", Null)
	jo.RunMethod("setOnScroll", Array(ScrollEvent))
	LassoPoints = mZoom.CreatePOPolygon
End Sub

Private Sub Main_KeyPressed_Event(e As Event)
	Dim jo As JavaObject = e
	Dim KeyCode As String = jo.RunMethod("getCode")
	Dim EventType As String = jo.RunMethod("getEventType")
	Select EventType
		Case "KEY_PRESSED"
			Select KeyCode
				Case "ESCAPE"
					EscPressed
				Case "CONTROL"
					CtrlHeld = True
				Case "ENTER"
					EnterPressed
				Case "DELETE"
					DelPressed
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
		If delta = 0 Then Return Null
		Dim Zoom As Float = IIf(delta > 0, 1.1, 1 / 1.1)
		mZoom.ZoomChanged(mZoom.CreatePOPoint(ev.RunMethod("getX"), ev.RunMethod("getY")), Zoom)
	End If
	Return Null
End Sub

Private Sub pnl_FocusChanged (HasFocus As Boolean)
	mZoom.mBase.SetColorAndBorder(xui.Color_Transparent, IIf(HasFocus, 1dip, 0), 0xff039ED3, 0)
End Sub


Private Sub LeftClick(WorldPoint As POPoint)
	If mZoom.PolygonBeingDrawn = False Then
		Dim PolygonUnderMouse As POPolygon = mZoom.shapes.FindPolygon(WorldPoint)
		If Initialized(PolygonUnderMouse) Then
			mZoom.shapes.PolygonClicked(PolygonUnderMouse)
			mZoom.DrawOverlay
			Return '<---
		End If
		If mZoom.shapes.Selected.Size > 0 Then
			mZoom.shapes.ClearSelected
			mZoom.DrawOverlay
			Return '<---
		End If
	End If
	If mZoom.PolygonBeingDrawn And PnlDistanceWorldPoints(mZoom.CurrentPolygon.Points.Get(0), WorldPoint) < FirstPointDistance Then
		'click near first point
		mZoom.ClosePolygon
	Else
		'add point
		If mZoom.PolygonBeingDrawn = False Then StartDrawingPolygon
		mZoom.CurrentPolygon.Points.Add(WorldPoint)
		If mZoom.LargeScaleMode Then
			mZoom.DrawCurrentPolygon(mZoom.OPTIMIZE_NO_WITH_CLEAR)
		Else
			mZoom.Refresh
		End If
		If (mZoom.Mode = mZoom.MODE_SCALE Or mZoom.Mode = mZoom.MODE_ARROW) And mZoom.CurrentPolygon.Points.Size = 2 Then mZoom.ClosePolygon
		If mZoom.Mode = mZoom.MODE_POINT And mZoom.CurrentPolygon.Points.Size = 1 Then mZoom.ClosePolygon
	End If
End Sub

Private Sub PnlDistanceWorldPoints(p1 As POPoint, p2 As POPoint) As Double
	Return mZoom.Distance(mZoom.WorldToPnl(p1), mZoom.WorldToPnl(p2))
End Sub

Private Sub LeftClickWithCtrl(WorldPoint As POPoint)
	If mZoom.SelectionEnabled = False Then Return
	If mZoom.PolygonBeingDrawn Then
		mZoom.CancelCurrent
	Else
		Dim PolygonUnderMouse As POPolygon = mZoom.shapes.FindPolygon(WorldPoint)
		If Initialized(PolygonUnderMouse) Then
			mZoom.shapes.PolygonClicked(PolygonUnderMouse)
		End If
	End If
	mZoom.Refresh
End Sub

Private Sub LeftDoubleClick(WorldPoint As POPoint) 'ignore
	mZoom.ClosePolygon
End Sub

Private Sub EscPressed
	If mZoom.PolygonBeingDrawn Then
		mZoom.CancelCurrent
		mZoom.Refresh
	Else If mZoom.shapes.Selected.Size > 0 Then
		mZoom.shapes.ClearSelected
		mZoom.Refresh
	End If
End Sub

Private Sub EnterPressed
	If mZoom.PolygonBeingDrawn Then
		mZoom.ClosePolygon
		mZoom.Refresh
	End If
End Sub

Private Sub DelPressed
	If mZoom.PolygonBeingDrawn Then
		If mZoom.CurrentPolygon.Points.Size = 1 Then
			mZoom.CancelCurrent
		Else
			mZoom.CurrentPolygon.Points.RemoveAt(mZoom.CurrentPolygon.Points.Size - 1)
		End If
	Else If mZoom.shapes.Selected.Size > 0 Then
		mZoom.shapes.DeleteSelected
	End If
	mZoom.Refresh
	DrawForegroundHints
End Sub

Private Sub StartDrawingPolygon
	mZoom.shapes.ClearSelected
End Sub

Private Sub pnl_MouseMoved (EventData As MouseEvent)
	CurrentMousePoint = mZoom.CreatePOPoint(EventData.X, EventData.Y)
	DrawForegroundHints
	EventData.Consume
End Sub

Private Sub pnl_MousePressed (EventData As MouseEvent)
	pnlBGStartPoint = mZoom.CreatePOPoint(mZoom.ImageOffset.X, mZoom.ImageOffset.y)
	pnlStartPoint = mZoom.CreatePOPoint(EventData.X, EventData.Y)
	ClickStart = DateTime.Now
	EventData.Consume
	If EventData.SecondaryButtonDown Then
		pnl.As(Node).MouseCursor = fx.Cursors.CLOSED_HAND
	End If
	
End Sub

Private Sub pnl_MouseReleased (EventData As MouseEvent)
	pnl.As(Node).MouseCursor = fx.Cursors.DEFAULT
	If EventData.SecondaryButtonPressed Then Return
	CurrentMousePoint = mZoom.CreatePOPoint(EventData.X, EventData.Y)
	If SelectionWindowStart Then
		LassoSelection(mZoom.CalcPolygon(LassoPoints), False)
		mZoom.Refresh
	End If
	LassoPoints.Points.Clear
	SelectionWindowStart = False
	mZoom.ClearForegroundCanvas
End Sub

Private Sub pnl_MouseDragged (EventData As MouseEvent)
	EventData.Consume
	CurrentMousePoint = mZoom.CreatePOPoint(EventData.X, EventData.Y)
	If EventData.SecondaryButtonDown Then
		mZoom.ImageOffset.x = Min(0.5 * pnl.Width, pnlBGStartPoint.X + 1.2 * (EventData.X - pnlStartPoint.X))
		mZoom.ImageOffset.x = Max(-(mZoom.ViewScale * mZoom.ZoomTiles.LargePyramid.FullSize.X - 0.5 * pnl.Width), mZoom.ImageOffset.x)
		mZoom.ImageOffset.Y = Min(0.5 * pnl.Height, pnlBGStartPoint.Y + 1.2 * (EventData.Y - pnlStartPoint.Y))
		mZoom.ImageOffset.Y = Max(-(mZoom.ViewScale * mZoom.ZoomTiles.LargePyramid.FullSize.Y - 0.5 * pnl.Height), mZoom.ImageOffset.Y)
		mZoom.SetImageViewLayout
	Else If EventData.PrimaryButtonDown Then
		If mZoom.TooManyShapes Or mZoom.PolygonBeingDrawn Or mZoom.SelectionEnabled = False Then Return
		LassoPoints.Points.Add(mZoom.PnlToWorld(CurrentMousePoint))
		If SelectionWindowStart = True Then
			DrawForegroundHints
		Else If mZoom.Distance(mZoom.CreatePOPoint(EventData.X, EventData.Y), pnlStartPoint) > DistanceBeforeStartingSelectionWindow Then
			SelectionWindowStart = True
			DrawSelectedPolygons = True
			If CtrlHeld = False Then 
				mZoom.shapes.ClearSelected
				mZoom.Refresh
			End If
			DrawForegroundHints
		End If
	End If
End Sub

Private Sub pnl_MouseEntered (EventData As MouseEvent)
	If Initialized(mZoom.ZoomTiles.mScaledBitmap) Then
		pnl.RequestFocus
	End If
	EventData.Consume
End Sub

Private Sub pnl_MouseClicked (EventData As MouseEvent)
	EventData.Consume
	If mZoom.ViewScale = 0 Or mZoom.Mode = mZoom.MODE_NONE Or mZoom.TooManyShapes Then Return
	Dim Po As POPoint = mZoom.CreatePOPoint(EventData.X, EventData.Y)
	If DateTime.Now - ClickStart < ClickThreshold And mZoom.Distance(Po, pnlStartPoint) < 100 Then
		Dim WorldPoint As POPoint = mZoom.PnlToWorld(mZoom.CreatePOPoint(EventData.X, EventData.Y))
		If EventData.ClickCount > 1 Then
			If CtrlHeld = False And EventData.PrimaryButtonPressed Then
				LeftDoubleClick(WorldPoint)
			End If
		Else If EventData.PrimaryButtonPressed Then
			If CtrlHeld Then LeftClickWithCtrl(WorldPoint) Else LeftClick(WorldPoint)
		End If
	End If
End Sub

Public Sub DrawForegroundHints
	mZoom.ClearForegroundCanvas
	If mZoom.PolygonBeingDrawn And (mZoom.Mode <> mZoom.MODE_POINT) Then
		DrawNewPolygonHints
	Else If SelectionIsBeingDrawn Then
		DrawSelectionHints
	Else If mZoom.SelectionEnabled And Not(mZoom.PolygonBeingDrawn) Then
		DrawHoverOverPolygonHint
	End If
End Sub

Private Sub DrawHoverOverPolygonHint
	Dim Hovered As POPolygon = mZoom.shapes.FindPolygon(mZoom.PnlToWorld(CurrentMousePoint))
	If Initialized(Hovered) Then
		mZoom.DrawPolygon(Hovered, mZoom.OPTIMIZE_NO, mZoom.cvsFG, SelectionColor)
	End If
End Sub

Private Sub DrawSelectionHints
	mZoom.DrawPolygon(LassoPoints, mZoom.OPTIMIZE_NO, mZoom.cvsFG, xui.Color_Red, 0x88FF3000)
	If DrawSelectedPolygons Then
		LassoSelection(mZoom.CalcPolygon(LassoPoints), True)
	End If
End Sub

'Private Sub SelectBox (Draw As Boolean = False)
'	Dim ab As AABB = mZoom.AABBFromTwoPoints(pnlStartPoint, CurrentMousePoint)
'	Dim WorldAb As AABB = mZoom.CreateAABB(mZoom.PnlToWorld(ab.TopLeft), mZoom.PnlToWorld(ab.BottomRight))
'	Dim IntersectingShapes As List = mZoom.shapes.GetShapes(WorldAb)
'	If Draw Then
'		For Each e As RTreeEntry In IntersectingShapes
'			mZoom.DrawPolygon(e.Value, 0, mZoom.cvsFG, SelectionColor)
'		Next
'		Dim r As B4XRect
'		r.Initialize(ab.TopLeft.X, ab.TopLeft.Y, ab.BottomRight.X, ab.BottomRight.Y)
'		mZoom.cvsFG.DrawRect(r, SelectionColor, False, 2dip)
'	Else
'		For Each e As RTreeEntry In IntersectingShapes
'			Dim pol As POPolygon = e.Value
'			mZoom.shapes.SelectPolygon(pol)
'		Next
'		mZoom.Refresh
'	End If
'End Sub

Private Sub LassoSelection(Lasso As POPolygon, Draw As Boolean)
	Dim n As Long = DateTime.Now
	Dim Candidates As List = mZoom.shapes.GetShapes(Lasso.Bounds)
	For Each e As RTreeEntry In Candidates
		Dim pol As POPolygon = e.Value
		Dim Match As Boolean = False
		For Each p As POPoint In pol.Points
			If mZoom.shapes.PointInsidePolygon(p, Lasso) Then
				Match = True
				Exit
			End If
		Next
		If Not(Match) Then
			For Each p As POPoint In Lasso.Points
				If mZoom.shapes.PointInsidePolygon(p, pol) Then
					Match = True
					Exit
				End If
			Next
		End If
		If Match Then
			If Draw Then
				mZoom.DrawPolygon(pol, mZoom.OPTIMIZE_NO, mZoom.cvsFG, SelectionColor)
			Else
				mZoom.shapes.SelectPolygon(pol)
			End If
		End If
	Next
	If DateTime.Now - n > 16 Then DrawSelectedPolygons = False
End Sub

Private Sub DrawNewPolygonHints
	Dim FirstPoint As POPoint = mZoom.WorldToPnl(mZoom.CurrentPolygon.Points.Get(0))
	mZoom.cvsFG.DrawLine(FirstPoint.X, FirstPoint.Y, CurrentMousePoint.X, CurrentMousePoint.Y, mZoom.TempLineColor, mZoom.LineWidth * 2)
	If mZoom.Mode = mZoom.MODE_POLYGONS And mZoom.CurrentPolygon.Points.Size >= 2 Then
		Dim LastPoint As POPoint = mZoom.WorldToPnl(mZoom.CurrentPolygon.Points.Get(mZoom.CurrentPolygon.Points.Size - 1))
		mZoom.cvsFG.DrawLine(LastPoint.X, LastPoint.Y, CurrentMousePoint.X, CurrentMousePoint.Y, mZoom.TempLineColor, mZoom.LineWidth * 2)
	End If
	If mZoom.Mode = mZoom.MODE_POLYGONS And mZoom.Distance(FirstPoint, CurrentMousePoint) < FirstPointDistance Then
		mZoom.cvsFG.DrawCircle(FirstPoint.X, FirstPoint.Y, FirstPointDistance, xui.Color_Red, True, 0)
	End If
End Sub

Public Sub SelectionIsBeingDrawn As Boolean
	Return SelectionWindowStart
End Sub

