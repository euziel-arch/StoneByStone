B4J=true
Group=Default Group
ModulesStructureVersion=1
Type=Class
Version=10.7
@EndOfDesignText@
Sub Class_Globals
	Public FilePath As String
	Public FileSize As Long
	Public ScaleCM As Double
	Public ImageWidth As Long
	Public ImageHeight As Long
	Public ScaledImage As B4XBitmap
	Public LeftCoordinate As Double
	Public TopCoordinate As Double
	Public EPSG_Code As Int
	Public ImageTime As Long
	Public Hash As String
	Public WorkingFolder As String
	Public ManualSetCRS As Boolean
	Public Zones As List
	Public StoredValues As Map
	Private mp As B4XMainPage
	Private StoredFilePath As String
	Public Model As Model
	Public DetectionScale1, DetectionScale2 As Double
	Public Valid As Boolean
End Sub

Public Sub Initialize (Path As String)
	mp = B4XPages.MainPage
	If Path = "" Then
		Valid = False
		Return
	End If
	Valid = True
	FilePath = Path
	FileSize = File.Size(Path, "")
	ImageTime = File.LastModified(Path, "")
	Hash = CalcHash
	mp.MyLog($"Loading: ${FilePath}"$)
	WorkingFolder = File.Combine(File.GetFileParent(FilePath), "SBS")
	mp.MyLog($"Working folder: ${WorkingFolder}
File hash: ${Hash}"$)
	File.MakeDir(WorkingFolder, "")
	StoredFilePath = File.Combine(WorkingFolder, Hash & "_reference.txt")
	StoredValues = CreateMap("version": mp.VersionFloat)
	If File.Exists(StoredFilePath, "") Then
		Try
			StoredValues = File.ReadString(StoredFilePath, "").As(JSON).ToMap
		Catch
			mp.MyLog("Error loading stored data: " & LastException)
		End Try
	End If
End Sub

Public Sub PersistStoredValues
	File.WriteString(StoredFilePath, "", StoredValues.As(JSON).ToString)
End Sub

Private Sub CalcHash  As String
	Dim s As String = FilePath & ImageTime & FileSize
	Dim hsh As Int = s.As(JavaObject).RunMethod("hashCode")
	Dim bc As ByteConverter
	s = B4XStrUtils.SubString(File.GetName(FilePath), 0, 4) & "_" & bc.HexFromBytes(bc.IntsToBytes(Array As Int(hsh))).SubString2(0, 4).ToLowerCase & "_" & _
		B4XStrUtils.SubString(B4XFileUtils.NameWithoutExtension(FilePath), -2)
	Return s
End Sub

Public Sub TilesFolder(Scale As Double) As String
	Dim scl As String = NumberFormat2(Scale, 1, 4, 2, False)
	Dim folder As String = File.Combine(WorkingFolder, File.Combine(Hash & "_tiles", Model.Name & "_" & scl))
	Return folder
End Sub

Public Sub ScaledImagePath As String
	Return File.Combine(WorkingFolder, Hash & "_scaled.jpg")
End Sub

Public Sub getCRS As String
	If Valid = False Or EPSG_Code = 0 Then ThrowException("CRS not set")
	Return "EPSG:" & EPSG_Code
End Sub

Public Sub PreviousDetectionValid As Boolean
	If Valid = False Then Return False
	Dim m As Map = PreviousDetectionMeta
	Return Initialized(m) And File.Exists(m.Get("shape_file"), "") And File.Exists(m.Get("tiles_folder"), "tile.json")
End Sub

Public Sub PreviousDetectionMeta As Map
	Return StoredValues.Get("previous_detection")
End Sub

Public Sub PreviewScaleMeters As Double
	Return ImageWidth / ScaledImage.Width * ScaleCM / 100
End Sub