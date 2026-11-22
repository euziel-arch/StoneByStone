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
	Public PythonPath As String
	Private mp As B4XMainPage
	Private ShortSleep As Boolean
	Private xui As XUI
End Sub

'Initializes the object. You can add parameters to this method if needed.
Public Sub Initialize
	mp = B4XPages.MainPage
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
	If PythonPath = "" Then
		mp.MyLog("Set path to python (Settings menu).")
	End If
	Do While True
		If Initialized(Py) Then
			Py.KillProcess
			Sleep(1000)
		End If
		If PythonPath <> "" Then
			Dim Py As PyBridge
			Py.Initialize(Me, "Py")
			Dim opt As PyOptions = Py.CreateOptions(PythonPath)
			opt.PythonPath = "D:\StoneByStone\python"
			Try
				Py.Start(opt)
				mp.MyLog("Starting python: " & PythonPath)
				Wait For Py_Connected (Success As Boolean)
			Catch
				mp.MyLog(LastException)
				mp.MyLog("Python path reset.")
				PythonPath = ""
				Success = False
			End Try
			If Success = False Then
				mp.MyLog("Failed to start Python process.")
				mp.HideProgress
			Else
				mp.ShowIndeterminateProgress
				Wait For (GetPythonVersion) Complete (Version As String)
				mp.MyLog("Connected to python process: " & Version)
				sbs = Py.ImportModule("sbs_main")
				config = Py.ImportModule("HU.config")
				config.GetField("config").SetField("models_folder", "D:\StoneByStone\models")
				pyvips = Py.ImportModule("pyvips")
				Py.ImportModule("rasterio")
				pyvips.Run("cache_set_max").Arg(0)
				mp.HideProgress
				PythonReady = True
				mp.UpdateState
				Wait For Py_Disconnected
				mp.MyLog("Disconnect")
				PythonReady = False
				mp.UpdateState
			End If
		End If
		Sleep(IIf(ShortSleep, 500, 5000))
		ShortSleep = False
	Loop
End Sub

Public Sub LoadAndScaleImage (img As SBSImage) As ResumableSub
	Dim image As PyWrapper = pyvips.GetField("Image").Run("new_from_file").Arg(img.Path).ArgNamed("access", "sequential")
	Wait For (Py.FetchObjects(Array(image.GetField("width"), image.GetField("height")))) Complete (Fetched As List)
	img.Width = Fetched.Get(0)
	img.Height = Fetched.Get(1)
	mp.MyLog($"Image size: $1.0{img.Width} x $1.0{img.Height}"$)
	If img.Path.EndsWith("tif") Or img.Path.EndsWith("tiff") Then
		Wait For (ReadTif(img.Path).Fetch) Complete (Info As PyWrapper)
		Dim in As List = Info.Value
		img.CRS = in.Get(0)
		img.ScaleCM = in.Get(1)
		img.Left = in.Get(2)
		img.Top = in.Get(3)
	End If
	If img.Width.As(Long) * img.Height > 2000 * 2000 Then
		Dim ScaledPath As String = File.Combine(img.WorkingFolder, img.Hash & "_scaled.jpg")
		If File.Exists(ScaledPath, "") = False Then
			Dim i As PyWrapper = image.Run("thumbnail_image").Arg(2000).ArgNamed("height", 2000) _
				.ArgNamed("size", "down")
			i.Run("write_to_file").Arg(ScaledPath)
			Wait For (Py.Flush) Complete (Success As Boolean)
		Else
			Success = True
		End If
		If Success Then
			img.Scaled = xui.LoadBitmap(ScaledPath, "")
		Else
			mp.MyLog("Error scaling image: " & Py.PyLastException)
		End If
	Else
		img.Scaled = xui.LoadBitmap(img.Path, "")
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

Public Sub FillCRS As ResumableSub
	Dim info As PyWrapper = Py.ImportModuleFrom("pyproj.database", "query_crs_info")
	Dim items As PyWrapper = Py.Map_(Py.Lambda($"crs: f"{crs.auth_name}:{crs.code} — {crs.name}""$), info.Call).ToList
	Wait For (items.Fetch) Complete (items As PyWrapper)
	mp.crsSearch.SetItems(items.Value)
	Return True
End Sub

Private Sub GetPythonVersion As ResumableSub
	Dim version As PyWrapper = Py.ImportModuleFrom("sys", "version")
	Dim cuda As PyWrapper = Py.ImportModule("torch").GetField("cuda").Run("is_available")
	Wait For (Py.FetchObjects(Array(version, cuda))) Complete (Fetched As List)
	Return Fetched.Get(0) & CRLF & IIf(Fetched.Get(1), "CUDA available", "CUDA not available")
End Sub
