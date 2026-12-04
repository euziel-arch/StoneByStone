B4J=true
Group=Default Group
ModulesStructureVersion=1
Type=Class
Version=10.7
@EndOfDesignText@
Sub Class_Globals
	Private mZoom As ZoomPolygonOverlay
	Private TilesCache As B4XCache
	Type ZTile (TopLeft As POPoint, BottomRight As POPoint, FileExists As Boolean, Name As String, Visible As Boolean, ImageView As ImageView)
	Private TilesFolder As String
	Private Tiles(0, 0) As ZTile
	Type PyramidLevel (NumberOfTilesY as Int, NumberOfTilesX As Int, TileSize As Int, Stride As Int, Prefix as String
	Private NumberOfTilesY, NumberOfTilesX As Int
	Private TileSize As Int
	Private Stride As Int
	Private prefix As String
	Public FullSize As POPoint
	Private TilesParent As B4XView
	Private VisibleTiles As B4XSet
	Private ImageViews As List
	Private xui As XUI
	Public mScaledBitmap As B4XBitmap
	Public ScaledBitmapScale As Double
End Sub


Public Sub Initialize (Zoom As ZoomPolygonOverlay)
	mZoom = Zoom
	TilesCache.Initialize
	TilesCache.MaxSize = 20
	TilesParent = mZoom.TilesPanel
	VisibleTiles.Initialize
	ImageViews.Initialize
End Sub

Public Sub SetImages (Folder As String, ScaledBitmap As B4XBitmap)
	TilesFolder = Folder
	mScaledBitmap = ScaledBitmap
	If mZoom.TilesAvailable = False Then
		If Initialized(mScaledBitmap) Then
			FullSize = mZoom.CreatePOPoint(mScaledBitmap.Width, mScaledBitmap.Height)
		Else
			FullSize = mZoom.CreatePOPoint(0, 0)
		End If
		Return
	End If
	Dim meta As Map = File.ReadString(TilesFolder, "tile.json").As(JSON).ToList.Get(0)
	NumberOfTilesX = meta.Get("n_tiles_x")
	NumberOfTilesY = meta.Get("n_tiles_y")
	
	Dim Tiles(NumberOfTilesX, NumberOfTilesY) As ZTile
	Dim prefix As String = meta.Get("tile_prefix")
	Stride = meta.Get("stride_x")
	TileSize = meta.Get("tile_width")
	FullSize = mZoom.CreatePOPoint(meta.Get("full_image_width"), meta.Get("full_image_height"))
	TilesCache.Initialize
	VisibleTiles.Initialize
	ImageViews.Initialize
	ScaledBitmapScale = mScaledBitmap.Width / FullSize.X
	For col = 0 To NumberOfTilesX - 1
		For row = 0 To NumberOfTilesY - 1
			Dim Tile As ZTile
			Tile.Initialize
			Tile.TopLeft = mZoom.CreatePOPoint(Stride * col, Stride * row)
			Tile.BottomRight = mZoom.CreatePOPoint(Tile.TopLeft.X + TileSize, Tile.TopLeft.Y + TileSize)
			Tile.Name = $"${col}_${row}"$
			Tile.FileExists = File.Exists(TileFileName(Tile), "")
			Tiles(col, row) = Tile
		Next
	Next
End Sub

Public Sub CalcThresholdBasedOnMemory(Width As Int, Height As Int) As Double
	If mZoom.TilesAvailable = False Then
		Return 1000
	End If
	Dim Threshold As Double = Max(0.5, 2 * ScaledBitmapScale)
	Dim MaxNumberOfTiles As Double = (Width / (Stride * Threshold) + 1) * (Height / (Stride * Threshold) + 1)
	TilesCache.MaxSize = MaxNumberOfTiles * 2
	Log($"MaxNumberOfTiles: $1.2{MaxNumberOfTiles}"$)
	Return Threshold
End Sub

Public Sub DrawTiles
	Dim TopLeft As POPoint = mZoom.PnlToWorld(mZoom.CreatePOPoint(0, 0))
	Dim BottomRight As POPoint = mZoom.PnlToWorld(mZoom.CreatePOPoint(TilesParent.Width, TilesParent.Height))
	Dim TopLeftTile As POPoint = mZoom.CreatePOPoint(Floor(TopLeft.X / Stride), Floor(TopLeft.Y / Stride))
	Dim BottomRightTile As POPoint = mZoom.CreatePOPoint(Floor(BottomRight.X / Stride), Floor(BottomRight.Y / Stride))
	Dim NewVisible As B4XSet = B4XCollections.CreateSet
	For col = Max(0, TopLeftTile.x) To Min(NumberOfTilesX - 1, BottomRightTile.X)
		For row = Max(0, TopLeftTile.y) To Min(NumberOfTilesY - 1, BottomRightTile.Y)
			Dim tile As ZTile = Tiles(col, row)
			If tile.Visible = False Then
				Dim iv As ImageView = GetImageView
				iv.Visible = True
				Dim bmp As B4XBitmap = TilesCache.Get(tile.Name)
				If NotInitialized(bmp) Then
						Log("loading bitmap")
					If tile.FileExists Then
						bmp = LoadImageInBackground(TileFileName(tile))
					Else
'						bmp = mScaledBitmap.Crop(tile.TopLeft.X * ScaledBitmapScale, tile.TopLeft.Y * ScaledBitmapScale, TileSize * ScaledBitmapScale, TileSize * ScaledBitmapScale)
					End If
				Else
					Log("reusing bmp")
				End If
				If Initialized(bmp) Then iv.SetImage(bmp)
				tile.Visible = True
				tile.ImageView = iv
			End If
			Dim offset As POPoint = mZoom.WorldToPnl(tile.TopLeft)
			tile.ImageView.SetLayoutAnimated(0, Round(offset.X), Round(offset.Y), _
				Round(TileSize * mZoom.ViewScale), Round(TileSize * mZoom.ViewScale))
			NewVisible.Add(tile)
		Next
	Next
	For Each t As ZTile In VisibleTiles.AsList
		If NewVisible.Contains(t) = False Then
			t.Visible = False
			Dim image As Image = t.ImageView.GetImage
			If Initialized(image) Then
				TilesCache.Put(t.Name, image)
			End If
			ImageViews.Add(t.ImageView)
			t.ImageView.Visible = False
			t.ImageView.SetImage(Null)
			t.ImageView = Null
		End If
	Next
	VisibleTiles = NewVisible
	Log("Visible tiles: " & VisibleTiles.Size)
	Log("Pnl size: " & mZoom.mBase.Width & " x " & mZoom.mBase.Height)
	Log("Visible width = " & (mZoom.mBase.Width / mZoom.ViewScale))
	Log("view scale: " & NumberFormat(mZoom.ViewScale, 1, 3))
End Sub

Private Sub GetImageView As ImageView
	If ImageViews.Size > 0 Then
		Dim iv As ImageView = ImageViews.Get(ImageViews.Size - 1)
		ImageViews.RemoveAt(ImageViews.Size - 1)
		Return iv
	Else
		Dim iv As ImageView
		iv.Initialize("")
		TilesParent.AddView(iv, 0, 0, 0, 0)
		Return iv
	End If
End Sub

Private Sub TileFileName(t As ZTile) As String
	Return File.Combine(TilesFolder, prefix & "_" & t.Name & ".jpg")
End Sub

Private Sub LoadImageInBackground(Path As String) As B4XBitmap
	Dim jo As JavaObject
	jo.InitializeNewInstance("javafx.scene.image.Image", Array(xui.FileUri(Path, "")))
	Return jo
End Sub