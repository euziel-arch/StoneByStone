B4J=true
Group=Default Group
ModulesStructureVersion=1
Type=Class
Version=10.7
@EndOfDesignText@
Sub Class_Globals
	Private xui As XUI
	Public ZoomPolygonOverlay1 As ZoomPolygonOverlay
	
	Public lblScalePixels As B4XView
	Public btnCRS As B4XView
	Public txtScaleCM As B4XFloatTextField
	Private pnlScale As B4XView
	Private btnApprove As B4XView
	Private ScaledLengthPixels As Int
	Private lblScale As B4XView
	Private pnlZones As B4XView
End Sub

Public Sub Initialize (Parent As B4XView)
	Parent.LoadLayout("RightPane")
	ZoomPolygonOverlay1.ZoomManager = Me
End Sub

Public Sub SetBitmap
	ZoomPolygonOverlay1.SetBitmap(B4XPages.MainPage.Image.Scaled)
	ZoomPolygonOverlay1.Clear
	txtScaleCM.Text = ""
	lblScale.Text = ""
	ScaleLineSet(0)
	If B4XPages.MainPage.Image.ScaleCM = 0 Then
		pnlZones.Visible = False
		pnlScale.SetVisibleAnimated(500, True)
		ZoomPolygonOverlay1.PolygonMode = False
	Else
		SwitchToZones
	End If
End Sub

Private Sub SwitchToZones
	pnlScale.Visible = False
	pnlZones.SetVisibleAnimated(500, True)
	ZoomPolygonOverlay1.PolygonMode = True
End Sub

Public Sub ScaleLineSet(Length As Double)
	Dim ScaledDownRatio As Double = B4XPages.MainPage.Image.Width / B4XPages.MainPage.Image.Scaled.Width
	ScaledLengthPixels = Round(Length * ScaledDownRatio)
	lblScalePixels.Text = $"$1.0{Length} pixels"$
	CalcScale
End Sub

Private Sub btnApprove_Click
	Dim scale As Double = CalcScale
	B4XPages.MainPage.MyLog($"Scale set to $1.3{scale} cm/pixel"$)
	B4XPages.MainPage.Image.ScaleCM = scale
	pnlScale.SetVisibleAnimated(300, False)
	ZoomPolygonOverlay1.Clear
	B4XPages.MainPage.UpdateState
	SwitchToZones
End Sub

Private Sub txtScaleCM_EnterPressed
	CalcScale
End Sub

Private Sub CalcScale As Double
	If ScaledLengthPixels > 0 And IsNumber(txtScaleCM.Text) And txtScaleCM.Text > 0 Then
		Dim scale As Double = txtScaleCM.Text / ScaledLengthPixels
		lblScale.Text = $"scale: $1.2{scale}"$
		btnApprove.Enabled = True
		Return scale
	Else
		btnApprove.Enabled = False
		lblScale.Text = ""
		Return 0
	End If
End Sub

Private Sub btnApproveZones_Click
	
End Sub

Private Sub btnClear_Click
	
End Sub

Private Sub btnUndo_Click
	
End Sub