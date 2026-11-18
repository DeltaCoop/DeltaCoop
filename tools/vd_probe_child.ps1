# Helper for vd_probe.ps1: a tiny window owned by a separate process (closes itself after 25 s).
Add-Type -AssemblyName System.Windows.Forms
$g = New-Object System.Windows.Forms.Form
$g.Text = 'DeltaCoop probe B'; $g.Width = 160; $g.Height = 60
$g.StartPosition = 'Manual'; $g.Left = 170; $g.Top = 0
$t = New-Object System.Windows.Forms.Timer; $t.Interval = 25000; $t.Add_Tick({ $g.Close() }); $t.Start()
[System.Windows.Forms.Application]::Run($g)
