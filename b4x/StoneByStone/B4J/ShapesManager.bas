B4J=true
Group=Default Group
ModulesStructureVersion=1
Type=Class
Version=10.7
@EndOfDesignText@
Sub Class_Globals
	Private mZoom As ZoomPolygonOverlay
	Public Tree As RTree
	Public Selected As B4XSet
	Public Q(101) As Double
	Public LoadedCount As Int
End Sub

Public Sub Initialize (Zoom As ZoomPolygonOverlay)
	mZoom = Zoom
	Tree.Initialize(2)
	Selected.Initialize
	Q(0) = 0
	Q(100) = 10000
End Sub

Public Sub AddPolygon(Polygon As POPolygon)
	Tree.Insert(PolygonToEntry(Polygon))
End Sub

Public Sub ClearAllEntries
	Tree.Clear
	Selected.Clear
	For i = 1 To 99
		Q(i) = 0
	Next
	LoadedCount = 0
End Sub

'Returns list of RTreeEntries
Public Sub GetShapes(AABB As AABB, Limit As Int = 0) As List
	Dim res As List = Tree.QueryIntersect(ABMinKey(AABB), ABMaxKey(AABB), Limit)
	Return res
End Sub

Public Sub PolygonToEntry (Po As POPolygon) As RTreeEntry
	Dim e As RTreeEntry = Tree.CreateBox(ABMinKey(Po.Bounds), ABMaxKey(Po.Bounds), Po)
	Return e
End Sub

Public Sub ABMinKey(AB As AABB) As Double()
	Return Array As Double(AB.TopLeft.X, AB.TopLeft.Y)
End Sub

Public Sub ABMaxKey(AB As AABB) As Double()
	Return Array As Double(AB.BottomRight.X, AB.BottomRight.Y)
End Sub

Public Sub Load(Entries As List)
	ClearAllEntries
	If Entries.Size > 0 Then
		Tree.Load(Entries)
	End If
	Dim t As List = B4XCollections.CreateList
	For i = 1 To 500
		t.Add(Entries.Get(Rnd(0, Entries.Size)).As(RTreeEntry).Value.As(POPolygon).Bounds.LDim)
	Next
	t.Sort
	For i = 1 To 99
		Q(i) = t.Get(i * 5)
	Next
	LoadedCount = Entries.Size
End Sub

Public Sub FindPolygon (Point As POPoint) As POPolygon
	For Each e As RTreeEntry In GetShapes(mZoom.CreateAABB(Point, Point))
		Dim Pol As POPolygon = e.Value
		If PointInsidePolygon(Point, Pol) Then
			Return Pol
		End If
	Next
	Return Null
End Sub

Public Sub ClearSelected
	For Each pol As POPolygon In Selected.AsList
		pol.Selected = False
	Next
	Selected.Clear
End Sub

Public Sub SelectPolygon(pol As POPolygon)
	pol.Selected = True
	Selected.Add(pol)
End Sub

Private Sub UnselectPolygon(pol As POPolygon)
	pol.Selected = False
	Selected.Remove(pol)
End Sub

Public Sub PolygonClicked(Polygon As POPolygon)
	Dim CurrentState As Boolean = Polygon.Selected
	If mZoom.MouseManager.CtrlHeld = False Then
		ClearSelected
	End If
	If CurrentState Then UnselectPolygon(Polygon) Else SelectPolygon(Polygon)
End Sub

Public Sub DeleteSelected
	If Selected.Size = 0 Then Return
	For Each pol As POPolygon In Selected.AsList
		If Tree.Remove(ABMinKey(pol.Bounds), ABMaxKey(pol.Bounds)) = Null Then
			Log("Polygon not removed")
		End If
	Next
	Selected.Clear
End Sub

Public Sub PointInsidePolygon(Point As POPoint, Polygon As POPolygon) As Boolean
	Dim IntersectingEdges As Int
	Dim n As Int = Polygon.Points.Size
	For i = 0 To n - 1
		Dim p1 As POPoint = Polygon.Points.Get(i)
		Dim p2 As POPoint = Polygon.Points.Get((i + 1) Mod n)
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