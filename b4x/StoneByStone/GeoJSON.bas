B4J=true
Group=Default Group
ModulesStructureVersion=1
Type=Class
Version=10.7
@EndOfDesignText@
Sub Class_Globals
End Sub

Public Sub Initialize
	
End Sub

Public Sub Generate(LocalPolygons As List, Top As Double, Left As Double, ScaleMeter As Double, EPSG As Int) As Map
	Dim g As Map = CreateMap()
	g.Put("crs", CreateMap("type": "name", "properties": CreateMap("name": "urn:ogc:def:crs:EPSG::" & EPSG)))
	g.Put("type", "FeatureCollection")
	Dim features As List = B4XCollections.CreateList
	g.Put("features", features)
	For Each pol As POPolygon In LocalPolygons
		Dim m As Map = CreateMap("type": "Feature")
		features.Add(m)
		m.Put("properties", Null)
		Dim coordinates As List = B4XCollections.CreateList
		m.Put("geometry", CreateMap("type": "Polygon", "coordinates": Array(coordinates)))
		For Each Po As POPoint In pol.Points
			coordinates.Add(PointToRealWorld(Po, Top, Left, ScaleMeter))
		Next
		coordinates.Add(PointToRealWorld(pol.Points.Get(0), Top, Left, ScaleMeter))
	Next
	Return g
End Sub

Private Sub PointToRealWorld(p As POPoint, Top As Double, Left As Double, Scale As Double) As List
	Return Array(p.X * Scale + Left, Top - p.Y * Scale)
End Sub