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
	Public ImageWidth As Int
	Public ImageHeight As Int
	Public ScaledImage As B4XBitmap
	Public LeftCoordinate As Double
	Public TopCoordinate As Double
	Public EPSG_Code As Int
	Public ImageTime As Long
	Public Hash As String
	Public WorkingFolder As String
	Public ManualSetCRS As Boolean
	Public ZonesSet As Boolean
	Public StoredValues As Map
	Private mp As B4XMainPage
	Private StoredFilePath As String
End Sub

Public Sub Initialize (Path As String)
	FilePath = Path
	FileSize = File.Size(Path, "")
	ImageTime = File.LastModified(Path, "")
	Hash = CalcHash
	mp = B4XPages.MainPage
	mp.MyLog($"Loading: ${FilePath}"$)
	WorkingFolder = File.Combine(File.GetFileParent(FilePath), "SBS")
	mp.MyLog($"Working folder: ${WorkingFolder}
File hash: ${Hash}"$)
	File.MakeDir(WorkingFolder, "")
	StoredFilePath = File.Combine(WorkingFolder, Hash & "_reference.txt")
	If File.Exists(StoredFilePath, "") Then
		StoredValues = File.ReadString(StoredFilePath, "").As(JSON).ToMap
	Else
		StoredValues = CreateMap()
	End If
End Sub

Public Sub PersistStoredValues
	File.WriteString(StoredFilePath, "", StoredValues.As(JSON).ToString)
End Sub

Private Sub CalcHash  As String
	Dim s As String = FilePath & ImageTime & FileSize
	Dim hsh As Int = s.As(JavaObject).RunMethod("hashCode")
	Dim bc As ByteConverter
	s = FileUtils.SubString(File.GetName(FilePath), 0, 4) & "_" & bc.HexFromBytes(bc.IntsToBytes(Array As Int(hsh))).SubString2(0, 4)
	Return s
End Sub