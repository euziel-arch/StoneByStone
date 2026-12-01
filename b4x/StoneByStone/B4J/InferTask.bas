B4J=true
Group=Default Group
ModulesStructureVersion=1
Type=Class
Version=10.7
@EndOfDesignText@
Sub Class_Globals
	Private mp As B4XMainPage
	Private image As SBSImage
	Private barScore As B4XSeekBar
	Private btnDetect As B4XView
	Private lblWarning As B4XView
	Private lblScale2 As B4XView
	Private lblScale1 As B4XView
	Private lblScore As B4XView
	Private txtMinSize1 As B4XFloatTextField
	Private txtMaxSize1 As B4XFloatTextField
	Private txtMinSize2 As B4XFloatTextField
	Private txtMaxSize2 As B4XFloatTextField
	Private RelevantTextFields As List
	Private txtName As B4XFloatTextField
	Private xui As XUI
End Sub

Public Sub Initialize
	mp = B4XPages.MainPage
End Sub

Public Sub Enter (BasePanel As B4XView)
	image = mp.Image
	BasePanel.RemoveAllViews
	BasePanel.LoadLayout("InferTask")
	lblScale1.Text = $"Scale: $1.2{image.DetectionScale1}"$
	For Each txt As B4XFloatTextField In Array(txtMinSize1, txtMaxSize1, txtMaxSize2, txtMinSize2, txtName)
		mp.SetTextFieldFontSizes(txt)
	Next
	RelevantTextFields = B4XCollections.CreateList(Array(txtMinSize1, txtMaxSize1))
	If image.DetectionScale2 > 0 Then
		lblScale2.Text = $"Scale: $1.2{image.DetectionScale2}"$
		RelevantTextFields.AddAll(Array(txtMinSize2, txtMaxSize2))
	Else
		For Each v As B4XView In Array(txtMinSize2.mBase, txtMaxSize2.mBase, lblScale2)
			v.Visible = False
		Next
	End If
	Dim StoredSizes As List = image.StoredValues.GetDefault("detect_sizes", B4XCollections.CreateList)
	For i = 0 To Min(StoredSizes.Size, RelevantTextFields.Size) - 1
		RelevantTextFields.Get(i).As(B4XFloatTextField).Text = StoredSizes.Get(i)
	Next
	If txtMinSize1.Text = "" Then txtMinSize1.Text = image.Model.MinStoneSize
	If txtMaxSize1.Text = "" Then txtMaxSize1.Text = image.Model.MaxStoneSize
	barScore.Value = image.StoredValues.GetDefault("detect_score", image.Model.DefaultScore * 100)
	Dim DefaultName As String = Regex.Replace("[\s\.]", B4XFileUtils.NameWithoutExtension(image.FilePath), "_")
	txtName.Text = image.StoredValues.GetDefault("output_name", DefaultName)
	UpdateState
End Sub

Public Sub UpdateState
	lblScore.Text = $"Score: ${NumberFormat2(barScore.Value / 100, 1, 2, 2, False)}"$
	Dim good As Boolean = True
	For Each txt As B4XFloatTextField In RelevantTextFields
		If txt.Text <> "" And IsNumber(txt.Text) = False Then good = False
	Next
	btnDetect.Enabled = mp.PythonManager.PythonReady And good And txtName.Text <> ""
	Dim Warnings As String
	If txtName.Text <> "" And File.Exists(OutputFiles.Get(0), "") Then
		Warnings = Warnings & "Output file exists and will be overwritten." & CRLF
	End If
	If Warnings <> "" Then
		lblWarning.Text = "Warnings:" & CRLF & Warnings
	Else
		lblWarning.Text = ""
	End If
End Sub

Private Sub barScore_ValueChanged (Value As Int)
	UpdateState
End Sub

Private Sub btnDetect_Click
	StoreValues
	Detect
End Sub

Private Sub Detect
	Dim score As Double = barScore.Value / 100
	Dim TileFolders As List = B4XCollections.CreateList
	Dim MinSize As List = B4XCollections.CreateList
	Dim MaxSize As List = B4XCollections.CreateList
	TileFolders.Add(image.TilesFolder(image.DetectionScale1))
	MinSize.Add(IIf(IsNumber(txtMinSize1.Text), txtMinSize1.Text.As(Double), 0))
	MaxSize.Add(IIf(IsNumber(txtMaxSize1.Text), txtMaxSize1.Text.As(Double), 9999999))
	If image.DetectionScale2 > 0 Then
		TileFolders.Add(image.TilesFolder(image.DetectionScale2))
		MinSize.Add(IIf(IsNumber(txtMinSize2.Text), txtMinSize2.Text.As(Double), 0))
		MaxSize.Add(IIf(IsNumber(txtMaxSize2.Text), txtMaxSize2.Text.As(Double), 9999999))
	End If
	Dim rs As Object = mp.PythonManager.Infer(image, score, MinSize, MaxSize, TileFolders, OutputFiles)
	Wait For (rs) Complete (Result As PyWrapper)
	If Result.IsSuccess Then
		image.StoredValues.Put("previous_detection", OutputFiles.Get(0))
		image.PersistStoredValues
		mp.UpdateState
		mp.ShowDetection
	End If
End Sub

Private Sub OutputFiles As List
	Return Array(File.Combine(image.WorkingFolder, $"${txtName.Text}.gpkg"$), _
		File.Combine(image.WorkingFolder, $"${txtName.Text}_fig.jpg"$))
End Sub

Private Sub StoreValues
	Dim values As List = B4XCollections.CreateList
	For Each t As B4XFloatTextField In RelevantTextFields
		values.Add(t.Text)
	Next
	image.StoredValues.Put("detect_sizes", values)
	image.StoredValues.Put("detect_score", barScore.Value)
	image.StoredValues.Put("output_name", txtName.Text)
	image.PersistStoredValues
End Sub

Private Sub txtScales_TextChanged (Old As String, New As String)
	UpdateState
End Sub