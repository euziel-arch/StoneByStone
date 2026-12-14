B4J=true
Group=Default Group
ModulesStructureVersion=1
Type=Class
Version=10.7
@EndOfDesignText@
Sub Class_Globals
	Private mZoom As ZoomPolygonOverlay
	Private TilesCache As B4XCache
	Type ZTile (Pyramid As Pyramid, TopLeft As POPoint, BottomRight As POPoint, FileExists As Boolean, Name As String, Visible As Boolean, ImageView As ImageView, RX As Double, RY As Double)
	Private TilesFolder As String
	Type Pyramid (NumberOfTilesY As Int, NumberOfTilesX As Int, _
		TileSize As Int, Stride As Int, Prefix As String, FullSize As POPoint, Tiles(,) As ZTile, Scale As Double, Index As Int)
	Private Pyramids As List
	Private TilesParent As B4XView
	Private VisibleTiles As B4XSet
	Private ImageViews As List
	Private xui As XUI
	Public mScaledBitmap As B4XBitmap
	Private ScaledBitmapScale As Double
	Public CurrentPyramid As Pyramid
	Public LargePyramid, SmallPyramid As Pyramid
	Private DrawingTimer As Timer
	Private LastMovement As Long
	Private LastDrawnTime As Long
	Public CurrentlyMoving As Boolean
End Sub


Public Sub Initialize (Zoom As ZoomPolygonOverlay)
	mZoom = Zoom
	TilesCache.Initialize
	TilesCache.MaxSize = 50
	TilesParent = mZoom.TilesPanel
	VisibleTiles.Initialize
	ImageViews.Initialize
	DrawingTimer.Initialize("DrawingTimer", 16)
	LargePyramid.FullSize = mZoom.CreatePOPoint(0, 0)
End Sub

Public Sub SetImages (Folder As String, ScaledBitmap As B4XBitmap)
	TilesFolder = Folder
	mScaledBitmap = ScaledBitmap
	Pyramids = B4XCollections.CreateList
	ManagePreviousVisibleTiles(B4XCollections.CreateSet, False) 'remove old image views.
	TilesCache.Initialize
	VisibleTiles.Initialize
	If mZoom.TilesAvailable = False Then
		LargePyramid.Initialize
		LargePyramid.Scale = 1
		If Initialized(mScaledBitmap) Then
			LargePyramid.FullSize = mZoom.CreatePOPoint(mScaledBitmap.Width, mScaledBitmap.Height)
		Else
			LargePyramid.FullSize = mZoom.CreatePOPoint(0, 0)
		End If
		DrawingTimer.Enabled = False
		Return
	End If
	LoadPyramids
	CurrentPyramid = Pyramids.Get(0)
	SmallPyramid = Pyramids.Get(Pyramids.Size - 1)
	DrawingTimer.Enabled = True
	ScaledBitmapScale = mScaledBitmap.Width / LargePyramid.FullSize.X
End Sub

Private Sub LoadPyramids
	For Each meta As Map In File.ReadString(TilesFolder, "tile.json").As(JSON).ToList
		Dim p As Pyramid
		p.Initialize
		p.NumberOfTilesX = meta.Get("n_tiles_x")
		p.NumberOfTilesY = meta.Get("n_tiles_y")
		Dim Tiles(p.NumberOfTilesX, p.NumberOfTilesY) As ZTile
		p.Tiles = Tiles
		p.Prefix = meta.Get("tile_prefix")
		p.Stride = meta.Get("stride_x")
		p.TileSize = meta.Get("tile_width")
		p.FullSize = mZoom.CreatePOPoint(meta.Get("full_image_width"), meta.Get("full_image_height"))
		If Pyramids.Size = 0 Then
			LargePyramid = p
			p.Scale = 1
		Else
			p.Scale = p.FullSize.X / LargePyramid.FullSize.X
		End If
		Log($"Pyramid scale: $1.2{p.Scale}"$)
		p.Index = Pyramids.Size
		Pyramids.Add(p)
		For col = 0 To p.NumberOfTilesX - 1
			For row = 0 To p.NumberOfTilesY - 1
				Dim Tile As ZTile
				Tile.Initialize
				Tile.TopLeft = mZoom.CreatePOPoint(p.Stride * col, p.Stride * row)
				Tile.BottomRight = mZoom.CreatePOPoint(Tile.TopLeft.X + p.TileSize, Tile.TopLeft.Y + p.TileSize)
				Tile.Pyramid = p
				Tile.Name = $"${p.Prefix}_${col}_${row}"$
				Tile.FileExists = File.Exists(TileFileName(Tile), "")
				Tile.RX = 1
				Tile.RY = 1
				Tiles(col, row) = Tile
			Next
		Next
	
	Next
End Sub

Private Sub DrawingTimer_Tick
	Dim Moving As Boolean = LastMovement + 100 > DateTime.Now
	If Moving = CurrentlyMoving And LastDrawnTime >= LastMovement Then Return
	LastDrawnTime = DateTime.Now
	Dim MaxNumberOfTilesToLoad As Int = IIf(CurrentlyMoving, 6, 10)
	Dim ShouldContinueLoading As Boolean = DrawTiles (CurrentPyramid, Moving And CurrentPyramid.Index < Pyramids.Size - 1, MaxNumberOfTilesToLoad)
	If ShouldContinueLoading Then
		LastMovement = LastDrawnTime + 1
	End If
	CurrentlyMoving = Moving
End Sub

Public Sub RequestScaleChanged
	LastMovement = DateTime.Now
	If mZoom.ViewScale > 0.5 Then
		CurrentPyramid = LargePyramid
	Else if mZoom.ViewScale < SmallPyramid.Scale * 2 Then
		CurrentPyramid = SmallPyramid
	Else
		For Each p As Pyramid In Pyramids
			If mZoom.ViewScale >= p.Scale / 2 And mZoom.ViewScale <= p.Scale * 2 Then
				CurrentPyramid = p
				Exit
			End If
		Next
	End If
End Sub

Private Sub WorldToPyramid(po As POPoint, Pyramid As Pyramid = Pyramid) As POPoint
	Return mZoom.CreatePOPoint(po.X * Pyramid.Scale, po.Y * Pyramid.Scale)
End Sub

Private Sub PyramidToWorld(po As POPoint, Pyramid As Pyramid = Pyramid) As POPoint
	Return mZoom.CreatePOPoint(po.X / Pyramid.Scale, po.Y / Pyramid.Scale)
End Sub

Public Sub RequestDraw
	LastMovement = DateTime.Now
End Sub

Private Sub DrawTiles (Pyramid As Pyramid, ScaleDownIfNeeded As Boolean, MaxTilesToLoadAtOnce As Int) As Boolean
	Dim TopLeft As POPoint = WorldToPyramid(mZoom.PnlToWorld(mZoom.CreatePOPoint(0, 0)))
	Dim BottomRight As POPoint = WorldToPyramid(mZoom.PnlToWorld(mZoom.CreatePOPoint(TilesParent.Width, TilesParent.Height)))
	Dim TopLeftTile As POPoint = mZoom.CreatePOPoint(Floor(TopLeft.X / Pyramid.Stride), Floor(TopLeft.Y / Pyramid.Stride))
	Dim BottomRightTile As POPoint = mZoom.CreatePOPoint(Floor(BottomRight.X / Pyramid.Stride), Floor(BottomRight.Y / Pyramid.Stride))
	If ScaleDownIfNeeded Then
		Dim NeedToLoad As Int
		For col = Max(0, TopLeftTile.x) To Min(Pyramid.NumberOfTilesX - 1, BottomRightTile.X)
			For row = Max(0, TopLeftTile.y) To Min(Pyramid.NumberOfTilesY - 1, BottomRightTile.Y)
				Dim Tile As ZTile = Pyramid.Tiles(col, row)
				If Tile.Visible = False Then
					If TilesCache.ContainsKey(Tile.Name) = False Then
						NeedToLoad = NeedToLoad + 1
					End If
				End If
			Next
		Next
		If NeedToLoad > 8 Then
			Return DrawTiles(Pyramids.Get(Pyramid.Index + 1), False, 20)
		End If
	End If
	Dim LoadedNewBitmaps As Int
	Dim NewVisible As B4XSet = B4XCollections.CreateSet
	Dim ShouldContinueLoading As Boolean
	For col = Max(0, TopLeftTile.x) To Min(Pyramid.NumberOfTilesX - 1, BottomRightTile.X)
		For row = Max(0, TopLeftTile.y) To Min(Pyramid.NumberOfTilesY - 1, BottomRightTile.Y)
			Dim Tile As ZTile = Pyramid.Tiles(col, row)
			Dim WorldTopLeft As POPoint = PyramidToWorld(Tile.TopLeft)
			Dim WorldBottomRight As POPoint = PyramidToWorld(Tile.BottomRight)
			If Tile.Visible = False Then
				Dim iv As ImageView = GetImageView
				iv.Visible = True
				Dim bmp As B4XBitmap = TilesCache.Get(Tile.Name)
				If NotInitialized(bmp) Then
					If LoadedNewBitmaps < MaxTilesToLoadAtOnce Then
						If Tile.FileExists Then
							bmp = xui.LoadBitmap(TileFileName(Tile), "")
						Else
							bmp = CropFromScaled(WorldTopLeft, WorldBottomRight, Tile)
						End If
						LoadedNewBitmaps = LoadedNewBitmaps + 1
					Else
						iv.Visible = False
						ShouldContinueLoading = True
					End If
				End If
				If Initialized(bmp) Then
					 iv.SetImage(bmp)
				End If
				iv.As(B4XView).SetColorAndBorder(xui.Color_Red, 2dip, xui.Color_Blue, 4dip)
				Tile.Visible = iv.Visible
				Tile.ImageView = iv
			End If
			Dim PnlTopLeft As POPoint = mZoom.WorldToPnl(WorldTopLeft)
			Dim PnlBottomRight As POPoint = mZoom.WorldToPnl(WorldBottomRight)
			Tile.ImageView.SetLayoutAnimated(0, Round(PnlTopLeft.X), Round(PnlTopLeft.Y), _
				Round((PnlBottomRight.X - PnlTopLeft.X) * Tile.RX), Round((PnlBottomRight.Y - PnlTopLeft.Y) * Tile.RY))
			NewVisible.Add(Tile)
		Next
	Next
	ManagePreviousVisibleTiles(NewVisible, ShouldContinueLoading)
	Return ShouldContinueLoading
End Sub

Private Sub ManagePreviousVisibleTiles(NewVisibleTiles As B4XSet, ShouldKeep As Boolean)
	For Each t As ZTile In VisibleTiles.AsList
		If ShouldKeep Then
			NewVisibleTiles.Add(t)
		Else If NewVisibleTiles.Contains(t) = False Then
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
	VisibleTiles = NewVisibleTiles
End Sub

Private Sub CropFromScaled (WorldTopLeft As POPoint, WorldBottomRight As POPoint, Tile As ZTile) As B4XBitmap
	Dim Size As Int = Round((WorldBottomRight.X - WorldTopLeft.X) * ScaledBitmapScale)
	Dim Left As Int = Round(WorldTopLeft.X * ScaledBitmapScale)
	Dim Top As Int = Round(WorldTopLeft.Y * ScaledBitmapScale)
	If mScaledBitmap.Width - Left < Size Then
		Tile.RX = (mScaledBitmap.Width - Left) / Size
	End If
	If mScaledBitmap.Height - Top < Size Then
		Tile.RY = (mScaledBitmap.Height - Top) / Size
	End If
	Return mScaledBitmap.Crop(Left, Top, Min(mScaledBitmap.Width - Left, Size), Min(mScaledBitmap.Height - Top, Size))
End Sub

Private Sub GetImageView As ImageView
	If ImageViews.Size > 0 Then
		Dim iv As ImageView = ImageViews.Get(ImageViews.Size - 1)
		ImageViews.RemoveAt(ImageViews.Size - 1)
		Return iv
	Else
		Dim iv As ImageView
		iv.Initialize("")
		iv.PreserveRatio = True
		TilesParent.AddView(iv, 0, 0, 0, 0)
		Return iv
	End If
End Sub

Private Sub TileFileName(t As ZTile) As String
	Return File.Combine(TilesFolder, t.Name & ".jpg")
End Sub
