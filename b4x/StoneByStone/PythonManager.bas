B4J=true
Group=Default Group
ModulesStructureVersion=1
Type=Class
Version=10.7
@EndOfDesignText@
Sub Class_Globals
	Public Py As PyBridge
	Private sbs As PyWrapper
	Private config As PyWrapper
	Private pyvips As PyWrapper
	Public PythonReady As Boolean
	Private mp As B4XMainPage
	Private ShortSleep As Boolean
	Private xui As XUI
	Public CRSData As ListOfArrays
	Public ClosingProgram As Boolean
	Public RunningTask As Boolean
	Type InferParams (img As SBSImage, Score As Double, MinSize As List, MaxSize As List, _
		 TileFolder As List, OutputFile As String, min_mrr As Double, min_convex As Double)

End Sub

'Initializes the object. You can add parameters to this method if needed.
Public Sub Initialize
	mp = B4XPages.MainPage
	CRSData = LOAUtils.CreateEmpty(Array("code", "description"))
	Py.Initialize
	
End Sub

Public Sub Start
	PythonStateLoop
End Sub

Public Sub RestartPython
	If Initialized(Py) Then
		mp.MyLog("Restarting python process")
		Py.KillProcess
		ShortSleep = True
	End If
End Sub

Private Sub PythonStateLoop
	Do While Not(ClosingProgram)
		Try
			Py.KillProcess
			Sleep(500)
			If mp.PythonSettings.IsValidFast Then
				Dim opt As PyOptions = Py.CreateOptions(mp.PythonSettings.PythonExecutable)
				opt.PythonPath = mp.PythonSettings.PythonCodeFolder
				Try
					Py.Start(opt)
					mp.MyLog("Starting python process: " & mp.PythonSettings.PythonExecutable)
					Wait For Py_Connected (Success As Boolean)
				Catch
					mp.MyLog(LastException)
					mp.MyLog("Python path reset.")
					Success = False
				End Try
				If Success = False Then
					mp.MyLog("Failed to start Python process.")
					mp.HideProgress
				Else
					AfterPythonConnected
					Wait For Py_Disconnected
					mp.MyLog("Python disconnected")
					PythonReady = False
				End If
				mp.UpdateState
			End If
		Catch
			Log(LastException)
			mp.MyLog("Error: " & LastException.Message)
			PythonReady = False
			mp.UpdateState
		End Try
		Sleep(IIf(ShortSleep, 500, 5000))
		ShortSleep = False
	Loop
End Sub

Private Sub AfterPythonConnected
	mp.ShowIndeterminateProgress
	Wait For (GetPythonVersion) Complete (Version As String)
	mp.MyLog("Connected to python process: " & Version)
	sbs = Py.ImportModule("sbs_main")
	config = Py.ImportModule("HU.config")
	config.GetField("config").SetField("models_folder", mp.PythonSettings.ModelsFolder)
	mp.MyLog("Models folder: " & mp.PythonSettings.ModelsFolder)
	If mp.PythonSettings.ForceCPU Then
		mp.MyLog("Force CPU is set. GPU will not be used.")
	End If
	pyvips = Py.ImportModule("pyvips")
	Py.ImportModule("rasterio")
	Py.ImportModule("pyproj.database")
	Py.ImportModule("geopandas")
	Py.ImportModule("shapely")
	Py.ImportModule("numpy")
	Py.ImportModule("pathlib")
	
	pyvips.Run("cache_set_max").Arg(0)
	mp.HideProgress
	RunningTask = False
	PythonReady = True
	AddDataFrameConverter
	mp.UpdateState
	Wait For (FillCRS) Complete (Unused As Boolean)
	mp.UpdateState
End Sub

Public Sub Restart
	PythonReady = False
	ShortSleep = True
	mp.HideProgress(True)
	Py.KillProcess
End Sub

Private Sub AddDataFrameConverter
	Dim Pandas As PyWrapper = Py.ImportModule("pandas")
	Dim converters As PyWrapper = Py.Bridge.GetField("comm").GetField("serializator").GetField("converters")
	converters.Set(Pandas.GetField("DataFrame"), Py.Lambda("df: [tuple(df.columns)] + list(df.itertuples(index=False, name=None))"))
End Sub

Public Sub Py_TQDM (Args As Map)
	mp.AnotherProgressBar1.Value = Max(10, Args.Get("progress").As(Float) * 100)
	mp.lblLogs.Text = $"${Args.Get("description")} | ${Args.Get("current")}/${Args.Get("total")} ["$ & _
		$"${ConvertSecondsToString(Args.Get("elapsed"))}<${ConvertSecondsToString(Args.Get("remaining"))}, "$ _
		& $"$1.2{Args.GetDefault("rate", 0)}it/s] ${Args.GetDefault("postfix", "")}"$
End Sub

Public Sub GenerateTiff(img As SBSImage) As ResumableSub
	Dim output As String = File.Combine(img.WorkingFolder, img.Hash & "_referenced.tif")
	Dim args As List = Array("img_to_tif", "-input", img.FilePath, _
		"-output", output, "-crs", img.CRS, _
		"-img_spec", img.ScaleCM / 100, 1, img.LeftCoordinate, img.TopCoordinate)
	Wait For (RunTask(args, True)) Complete (Result As PyWrapper)
	If Result.IsSuccess = False Then ThrowException(Result.ErrorMessage)
	mp.MyLog("Referenced file: " & output)
	Return Result
End Sub

Public Sub SplitTile(img As SBSImage, DetectionScales As List) As ResumableSub
	Dim TilesFolder As String = img.TilesFolder(DetectionScales.Get(0))
	Dim args As List = B4XCollections.CreateList
	args.AddAll(Array("create_tiles", "-input", img.FilePath, "-output", TilesFolder))
	If img.Zones.Size > 0 Then
		args.Add("-zones_file")
		args.Add("zones.geojson")
	End If
	args.AddAll(Array("-img_spec", img.LeftCoordinate, img.TopCoordinate, img.ScaleCM / 100))
	args.AddAll(Array("-crs", img.CRS))
	args.AddAll(Array("-model_json", img.Model.JsonFile))
	args.Add("-stone_detection_scales")
	For Each s As Double In DetectionScales
		args.Add(s / 100)
	Next
	Wait For (RunTask(args, False)) Complete (Result As PyWrapper)
	If Result.IsSuccess = False Then ThrowException(Result.ErrorMessage)
	mp.MyLog("Tiles created: " & B4XFileUtils.Name(TilesFolder))
	Return Result
End Sub

Public Sub Infer(Params As InferParams) As ResumableSub
	Dim args As List = B4XCollections.CreateList
	args.Add("infer")
	args.Add("-input")
	args.AddAll(Params.TileFolder)
	args.AddAll(Array("-model_json", Params.img.Model.JsonFile))
	args.AddAll(Array("-crs", Params.img.CRS))
	args.Add("-stone_min_sizes")
	args.AddAll(Params.MinSize)
	args.Add("-stone_max_sizes")
	args.AddAll(Params.MaxSize)
	If Params.img.Zones.Size > 0 Then
		args.Add("-zones_file")
		args.Add("zones.geojson")
	End If
	args.Add("-output")
	args.Add(Params.OutputFile)
	args.Add("-batch")
	args.Add(mp.PythonSettings.BatchSize)
	args.Add("-stone_score_threshold")
	args.Add(Params.Score)
	args.Add("-min_mrr")
	args.Add(Params.min_mrr)
	args.Add("-min_convex")
	args.Add(Params.min_convex)
	If Params.OutputFile.EndsWith("shp") Then args.Add("-shp")
	If mp.PythonSettings.ForceCPU Then
		args.Add("-force_cpu")
	End If
	Wait For (RunTask(args, False)) Complete (Result As PyWrapper)
	If Result.IsSuccess = False Then ThrowException(Result.ErrorMessage)
	Return Result
End Sub

Public Sub RunTask (Args As List, ShowIndeterminate As Boolean) As ResumableSub
	For i = 0 To Args.Size - 1
		Args.Set(i, Args.Get(i).As(String))
	Next
	If ShowIndeterminate Then
		mp.ShowIndeterminateProgress
	Else
		mp.ShowProgressDeterminate
	End If
	If RunningTask Then LogError("Task is already running!")
	RunningTask = True
	mp.UpdateState
	Try
		Wait For (sbs.RunAwait("process_args_from_b4j", Array(Args, Py.Bridge))) Complete (Result As PyWrapper)
		If Result.IsSuccess = False Then
			mp.MyLog("Error: " & Result.ErrorMessage)
		End If
	Catch
		Log(LastException)
		mp.MyLog("Error: " & Py.PyLastException)
	End Try
	RunningTask = False
	mp.HideProgress
	mp.UpdateState
	Return Result
End Sub

Public Sub LoadAndScaleImage (img As SBSImage) As ResumableSub
	Dim image As PyWrapper = pyvips.GetField("Image").Run("new_from_file").Arg(img.FilePath).ArgNamed("access", "sequential")
	Wait For (Py.FetchObjects(Array(image.GetField("width"), image.GetField("height")))) Complete (Fetched As List)
	img.ImageWidth = Fetched.Get(0)
	img.ImageHeight = Fetched.Get(1)
	mp.MyLog($"Image size: $1.0{img.ImageWidth} x $1.0{img.ImageHeight}"$)
	
	If img.FilePath.EndsWith("tif") Or img.FilePath.EndsWith("tiff") Then
		Wait For (ReadTif(img.FilePath).Fetch) Complete (Info As PyWrapper)
		Dim in As List = Info.Value
		img.EPSG_Code = in.Get(0)
		img.ScaleCM = in.Get(1)
		img.LeftCoordinate = in.Get(2)
		img.TopCoordinate = in.Get(3)
	End If
	Dim ImageSize As Long = img.ImageWidth.As(Long) * img.ImageHeight
	If ImageSize < 4000 * 4000 Then
		Try
			img.ScaledImage = xui.LoadBitmap(img.FilePath, "")
		Catch
			mp.MyLog("Error loading image: " & LastException)
		End Try
	End If
	If NotInitialized(img.ScaledImage) Or img.ScaledImage.Width = 0 Then
		Dim ScaledPath As String = img.ScaledImagePath
		If File.Exists(ScaledPath, "") = False Then
			mp.MyLog("Creating scaled down image.")
			Dim i As PyWrapper = image.Run("thumbnail_image").Arg(4000).ArgNamed("height", 4000) _
				.ArgNamed("size", "down")
			i.Run("write_to_file").Arg(ScaledPath)
			Wait For (Py.Flush) Complete (Success As Boolean)
		Else
			Success = True
		End If
		If Success Then
			img.ScaledImage = xui.LoadBitmap(ScaledPath, "")
			mp.MyLog("Scaled down image: " & B4XFileUtils.Name(ScaledPath))
		Else
			mp.MyLog("Error scaling image: " & Py.PyLastException)
		End If
	End If
	image.Delete
	Return True
End Sub

Private Sub ReadTif (Path As Object) As PyWrapper
	Dim Code As String = $"
from pyproj import CRS, Transformer
from pyproj.aoi import AreaOfInterest
from pyproj.database import query_utm_crs_info
from pyproj import CRS
def ReadTif (path):
	scale = 0.0
	epsg = 0
	left = 0.0
	top = 0.0
	with rasterio.open(path) as src:
		if src.crs is not None:
			epsg = src.crs.to_epsg()
			if src.crs.is_geographic:
				crs = CRS.from_wkt(src.crs.to_wkt())
				geod = crs.get_geod()
				top_left = src.xy(0, 0)    
				right = src.xy(0, 1)
				below = src.xy(1, 0)
				cm_per_pixel_x = geod.inv(*top_left, *right)[2] * 100
				cm_per_pixel_y = geod.inv(*top_left, *below)[2] * 100
				to_wgs84 = Transformer.from_crs(crs, "EPSG:4326", always_xy=True)
				lon, lat = to_wgs84.transform(top_left[0], top_left[1], errcheck=True)
				crs_info = query_utm_crs_info(datum_name="WGS 84", area_of_interest=AreaOfInterest(lon, lat, lon, lat),)[0]
				epsg = int(crs_info.code)
				left, top = Transformer.from_crs("EPSG:4326", epsg, always_xy=True).transform(lon, lat, errcheck=True)
			else:
				p1 = src.xy(0, 0)
				p2 = src.xy(1, 1)
				cm_per_pixel_x = (p2[0] - p1[0]) * 100
				cm_per_pixel_y = (p1[1] - p2[1]) * 100
				epsg = src.crs.to_epsg()
				left = p1[0]
				top = p1[1]
			scale = (cm_per_pixel_x + cm_per_pixel_y) / 2
		return [epsg, float(scale), float(left), float(top)]
"$
	Return Py.RunCode("ReadTif", Array(Path), Code)
End Sub

Public Sub LoadShapeFile (path As Object, top As Double, left As Double, scale As Double) As PyWrapper
	Dim Code As String = $"
def LoadShapeFile (path, top, left, scale):
	shapes = geopandas.read_file(path)
	rings = shapely.get_exterior_ring(shapes.geometry)
	coords, indices = shapely.get_coordinates(rings, return_index=True)
	counts = shapely.get_num_coordinates(rings) - 1
	mask = numpy.ones(len(coords), dtype=bool)
	mask[numpy.cumsum(counts + 1) - 1] = False
	coords = coords[mask]
	coords[:, 0] = (coords[:, 0] - left) / scale
	coords[:, 1] = (top - coords[:, 1]) / scale
	counts_bytes = numpy.asarray(counts, dtype='<i4').tobytes()
	coords_bytes = numpy.asarray(coords, dtype='<f8').tobytes()
	return (counts_bytes, coords_bytes)
"$
	Return Py.RunCode("LoadShapeFile", Array(path, top, left, scale), Code)
End Sub

Public Sub SaveShapeFile(path As Object, top As Double, left As Double, _
		scale As Double, Counts() As Byte, Coords() As Byte, CRS As String, ModelLabel As String) As PyWrapper
	
	Dim Code As String = $"
import HU.model_manager
def SaveShapeFile(path, top, left, scale, counts_bytes, coords_bytes, crs, model_label):
	counts = numpy.frombuffer(counts_bytes, dtype='<i4')
	coords = numpy.frombuffer(coords_bytes, dtype='<f8').reshape(-1, 2).copy()
	coords[:, 0] = coords[:, 0] * scale + left
	coords[:, 1] = top - coords[:, 1] * scale
	polygons = shapely.polygons(
		shapely.linearrings(
		coords,
		indices=numpy.repeat(numpy.arange(len(counts)), counts))
	)
	shapes = geopandas.GeoDataFrame(geometry=polygons, crs=crs)
	shapes = HU.model_manager.ModelManager.add_meta_to_polygons(shapes)
	if path.endswith(".shp"):
		shapes.to_file(path)
	else:
		shapes.to_file(path, driver="GPKG", layer=f"{pathlib.Path(path).stem}_{model_label}")
"$
	Return Py.RunCode("SaveShapeFile", Array(path, top, left, scale, Counts, Coords, CRS, ModelLabel), Code)
End Sub

Private Sub FillCRS As ResumableSub
	Dim database As PyWrapper = Py.ImportModule("pyproj.database")
	Dim Info As PyWrapper = Py.ImportModuleFrom("pyproj.database", "query_crs_info")
	Dim Rows As PyWrapper = Py.Map_(Py.Lambda($"crs: (crs.code, crs.name)"$), _
		Info.Call.ArgNamed("auth_name", "EPSG").ArgNamed("pj_types", database.GetField("PJType").GetField("PROJECTED_CRS"))).ToList
	Dim DataFrame As PyWrapper = Py.ImportModuleFrom("pandas", "DataFrame")
	Dim CrsTable As PyWrapper = DataFrame.Call.Arg(Rows).ArgNamed("columns", Array As String("code", "description"))
	CrsTable = CrsTable.Run("sort_values").Arg("code")
	Wait For (CrsTable.Fetch) Complete (CrsTable As PyWrapper)
	CRSData = LOAUtils.WrapWithHeader(CrsTable.Value)
	Dim SearchContent As List = B4XCollections.CreateList
	Dim ls As LOASet = CRSData.CreateLOASet
	Do While ls.NextRow
		SearchContent.Add("EPSG:" & ls.GetValue("code") & " - " & ls.GetValue("description"))
	Loop
	mp.zoom.crsSearch.SetItems(SearchContent)
	Return True
End Sub

Public Sub CrsCodeToDescription (code As Int) As String
	If code <= 0 Then Return "Unknown CRS"
	Dim index As Int = CRSData.BinarySearch("code", code)
	Dim crs As String = "EPSG:" & code
	If index > -1 Then crs = crs & " " & CRSData.GetValue(index, "description")
	Return crs
End Sub

Private Sub GetPythonVersion As ResumableSub
	Dim version As PyWrapper = Py.ImportModuleFrom("sys", "version")
	Dim cuda As PyWrapper = Py.ImportModule("torch").GetField("cuda").Run("is_available")
	Wait For (Py.FetchObjects(Array(version, cuda))) Complete (Fetched As List)
	Return Fetched.Get(0) & CRLF & IIf(Fetched.Get(1), "CUDA GPU available", "CUDA GPU not available")
End Sub

Private Sub ConvertSecondsToString(t As Object) As String
	If t = Null Then Return "NA"
	t = t * 1000
	Dim hours, minutes, seconds As Int
	hours = t / DateTime.TicksPerHour
	minutes = (t Mod DateTime.TicksPerHour) / DateTime.TicksPerMinute
	seconds = (t Mod DateTime.TicksPerMinute) / DateTime.TicksPerSecond
	Return $"$1.0{hours}:$2.0{minutes}:$2.0{seconds}"$
End Sub