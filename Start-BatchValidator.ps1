#requires -Version 5.1
[CmdletBinding()] param($Security,$Owner,[switch]$SmokeTest,[string]$PreviewPath)
$ErrorActionPreference='Stop'
Add-Type -AssemblyName System.Windows.Forms
Add-Type -AssemblyName System.Drawing
Import-Module (Join-Path $PSScriptRoot 'PatchValidator.psd1')
. (Join-Path $PSScriptRoot 'Diagnostics.ps1')
Write-PatchDiagnostic -Event GuiStarted
. (Join-Path $PSScriptRoot 'CredentialDialog.ps1')
. (Join-Path $PSScriptRoot 'SecurityDialog.ps1')
if ([Threading.Thread]::CurrentThread.ApartmentState -ne 'STA') { throw 'Start Patch Validator with PowerShell -STA.' }
[Windows.Forms.Application]::EnableVisualStyles()
if ($null -eq $Security) {
    $Security=[pscustomobject]@{Authentication='Kerberos';ConfigurationName='';CheckAuthenticode=$false;RequireValidSignature=$false;ExpectedPublisher='';SigningCertificateThumbprint='';TrustedSignerThumbprint=@();RequireSignedEvidence=$false}
}
$batch=@{Items=@();Task=$null;Cursor=0;Stage='';Stop=$false;Locked=$false;Saved=$true;Credential=$null;Security=$Security}
$moduleFile=Join-Path $PSScriptRoot 'PatchValidator.psd1'
$captureScript={param($Module,$Target,$Connection);$ErrorActionPreference='Stop';Import-Module $Module;Get-PatchBatchCapture -Target $Target -Connection $Connection}
$ink=[Drawing.ColorTranslator]::FromHtml('#172B4D');$blue=[Drawing.ColorTranslator]::FromHtml('#185ABD')
function New-BatchButton([string]$Text) {
    $control=New-Object Windows.Forms.Button;$control.Text=$Text;$control.AutoSize=$true
    $control.Padding=New-Object Windows.Forms.Padding(7,3,7,3);$control.Margin=New-Object Windows.Forms.Padding(0,3,8,3)
    $control.FlatStyle='Flat';$control.FlatAppearance.BorderColor=[Drawing.Color]::LightSteelBlue;$control.BackColor=[Drawing.Color]::White
    return $control
}
function New-BatchLabel([string]$Text) {
    $control=New-Object Windows.Forms.Label;$control.Text=$Text;$control.AutoSize=$true;$control.Anchor='Left';$control.Margin=New-Object Windows.Forms.Padding(0,8,10,0);return $control
}
function New-BatchBox([string]$Text='') {
    $control=New-Object Windows.Forms.TextBox;$control.Text=$Text;$control.Dock='Fill';$control.Margin=New-Object Windows.Forms.Padding(0,6,8,6);return $control
}
function New-BatchChoice([string[]]$Items) {
    $control=New-Object Windows.Forms.ComboBox;$control.DropDownStyle='DropDownList';$control.Width=180
    $control.Margin=New-Object Windows.Forms.Padding(0,5,12,5);[void]$control.Items.AddRange($Items);$control.SelectedIndex=0;return $control
}
function Show-BatchProblem([string]$Text) { Write-PatchDiagnostic -Event GuiError -Level Error -Failure ([pscustomobject]@{Exception=[pscustomobject]@{Message=$Text}}); [void][Windows.Forms.MessageBox]::Show($window,$Text,'Patch Validator','OK','Error') }
$window=New-Object Windows.Forms.Form
$version=(Import-PowerShellDataFile (Join-Path $PSScriptRoot 'PatchValidator.psd1')).ModuleVersion
$window.Text='Patch Validator '+$version
$window.Size=New-Object Drawing.Size(1200,940);$window.MinimumSize=New-Object Drawing.Size(1060,820)
$window.Font=New-Object Drawing.Font('Segoe UI',10);$window.ForeColor=$ink;$window.BackColor=[Drawing.ColorTranslator]::FromHtml('#F4F7FB')
$window.StartPosition='CenterScreen';$window.AutoScaleMode='Dpi';$window.AutoScroll=$true
$layout=New-Object Windows.Forms.TableLayoutPanel
$layout.Dock='Fill';$layout.Padding=New-Object Windows.Forms.Padding(20,12,20,12);$layout.ColumnCount=1;$layout.RowCount=9
$layout.MinimumSize=New-Object Drawing.Size(1010,760)
[void]$layout.RowStyles.Add((New-Object Windows.Forms.RowStyle('AutoSize')))
foreach ($height in @(68,168,48,92)) { [void]$layout.RowStyles.Add((New-Object Windows.Forms.RowStyle('Absolute',$height))) }
[void]$layout.RowStyles.Add((New-Object Windows.Forms.RowStyle('Percent',70)))
[void]$layout.RowStyles.Add((New-Object Windows.Forms.RowStyle('Percent',30)))
[void]$layout.RowStyles.Add((New-Object Windows.Forms.RowStyle('Absolute',36)))
[void]$layout.RowStyles.Add((New-Object Windows.Forms.RowStyle('Absolute',8)))
$window.Controls.Add($layout)
$window.Add_Shown({
    $area=[Windows.Forms.Screen]::FromControl($window).WorkingArea
    $width=[Math]::Min($window.Width,$area.Width-32);$height=[Math]::Min($window.Height,$area.Height-48)
    $window.MinimumSize=New-Object Drawing.Size([Math]::Min($window.MinimumSize.Width,$width),[Math]::Min($window.MinimumSize.Height,$height))
    $window.Size=New-Object Drawing.Size($width,$height)
    $window.Location=New-Object Drawing.Point(($area.Left+[int](($area.Width-$width)/2)),($area.Top+[int](($area.Height-$height)/2)))
})
# Let Windows measure the title at the active font/DPI; no fixed label bounds.
$heading=New-Object Windows.Forms.TableLayoutPanel
$heading.Dock='Fill';$heading.AutoSize=$true;$heading.AutoSizeMode='GrowAndShrink'
$heading.ColumnCount=2;$heading.RowCount=2;$heading.Margin=New-Object Windows.Forms.Padding(3,0,3,12)
[void]$heading.ColumnStyles.Add((New-Object Windows.Forms.ColumnStyle('Percent',100)))
[void]$heading.ColumnStyles.Add((New-Object Windows.Forms.ColumnStyle('AutoSize')))
[void]$heading.RowStyles.Add((New-Object Windows.Forms.RowStyle('AutoSize')))
[void]$heading.RowStyles.Add((New-Object Windows.Forms.RowStyle('AutoSize')))
$headingTitle=New-BatchLabel 'Patch Validator'
$headingTitle.Font=New-Object Drawing.Font('Segoe UI',23,[Drawing.FontStyle]::Bold)
$headingTitle.Anchor='Top,Left';$headingTitle.Margin=New-Object Windows.Forms.Padding(0)
$subtitle=New-BatchLabel 'Compare services and installed applications before and after patching.'
$subtitle.Anchor='Top,Left';$subtitle.Margin=New-Object Windows.Forms.Padding(2,2,0,0)
$release=New-BatchLabel ('VERSION '+$version)
$release.Anchor='Top,Right';$release.ForeColor=$blue;$release.Margin=New-Object Windows.Forms.Padding(12,12,0,0)
$heading.Controls.Add($headingTitle,0,0);$heading.Controls.Add($release,1,0)
$heading.Controls.Add($subtitle,0,1);$heading.SetColumnSpan($subtitle,2)
$layout.Controls.Add($heading,0,0)
$header=New-Object Windows.Forms.FlowLayoutPanel;$header.Dock='Fill'
$mode=New-BatchChoice @('Services','Installed applications');$mode.Width=240;$mode.Font=New-Object Drawing.Font('Segoe UI',11,[Drawing.FontStyle]::Bold)
$mode.AccessibleName='Check type: Services or Installed applications'
$title=New-BatchLabel 'One item or a list. One computer or many.'
$coverage=New-BatchLabel 'Services: installed component version and observed service state.'
$header.Controls.AddRange(@((New-BatchLabel 'What would you like to check?'),$mode,$title,$coverage));$header.SetFlowBreak($title,$true)
$layout.Controls.Add($header,0,1)
$inputs=New-Object Windows.Forms.TableLayoutPanel;$inputs.Dock='Fill';$inputs.ColumnCount=5;$inputs.RowCount=4
foreach ($spec in @(@('Absolute',155),@('Absolute',195),@('Percent',100),@('Absolute',130),@('Absolute',90))) { [void]$inputs.ColumnStyles.Add((New-Object Windows.Forms.ColumnStyle($spec[0],$spec[1]))) }
for($i=0;$i -lt 4;$i++){[void]$inputs.RowStyles.Add((New-Object Windows.Forms.RowStyle('Absolute',42)))}
$hostSource=New-BatchChoice @('Single computer','Hosts CSV');$itemSource=New-BatchChoice @('Single item','Names CSV')
$hostBox=New-BatchBox $env:COMPUTERNAME;$serviceBox=New-BatchBox
$hostFile=New-BatchBox;$hostFile.ReadOnly=$true;$serviceFile=New-BatchBox;$serviceFile.ReadOnly=$true
$hostPanel=New-Object Windows.Forms.Panel;$hostPanel.Dock='Fill';$hostPanel.Controls.AddRange(@($hostBox,$hostFile))
$itemPanel=New-Object Windows.Forms.Panel;$itemPanel.Dock='Fill';$itemPanel.Controls.AddRange(@($serviceBox,$serviceFile))
$hostBrowse=New-BatchButton 'Choose CSV...';$hostClear=New-BatchButton 'Clear'
$serviceBrowse=New-BatchButton 'Choose CSV...';$serviceClear=New-BatchButton 'Clear'
$inputs.Controls.Add((New-BatchLabel 'Computers'),0,0);$inputs.Controls.Add($hostSource,1,0);$inputs.Controls.Add($hostPanel,2,0);$inputs.Controls.Add($hostBrowse,3,0);$inputs.Controls.Add($hostClear,4,0)
$targetLabel=New-BatchLabel 'Single service'
$inputs.Controls.Add($targetLabel,0,1);$inputs.Controls.Add($itemSource,1,1);$inputs.Controls.Add($itemPanel,2,1);$inputs.Controls.Add($serviceBrowse,3,1);$inputs.Controls.Add($serviceClear,4,1)
$settingsLabel=New-BatchLabel 'Compare against'
$inputs.Controls.Add($settingsLabel,0,2)
$expectedBox=New-BatchBox;$expectedBox.Dock='None';$expectedBox.Width=140
$versionChoice=New-BatchChoice @('Auto','ProductVersion','FileVersion');$versionChoice.Width=145
$stateChoice=New-BatchChoice @('Same as before','Running','Stopped','Paused');$stateChoice.Width=155
$versionLabel=New-BatchLabel 'Version field';$stateLabel=New-BatchLabel 'Service state'
$serviceSettings=New-Object Windows.Forms.FlowLayoutPanel;$serviceSettings.Dock='Fill';$serviceSettings.WrapContents=$false
$serviceSettings.Controls.AddRange(@((New-BatchLabel 'Expected version'),$expectedBox,$versionLabel,$versionChoice,$stateLabel,$stateChoice))
$inputs.Controls.Add($serviceSettings,1,2);$inputs.SetColumnSpan($serviceSettings,4)
$componentLabel=New-BatchLabel 'Version file (optional)';$componentBox=New-BatchBox
$inputs.Controls.Add($componentLabel,0,3);$inputs.Controls.Add($componentBox,1,3);$inputs.SetColumnSpan($componentBox,4)
$layout.Controls.Add($inputs,0,2)
$securityBar=New-Object Windows.Forms.FlowLayoutPanel;$securityBar.Dock='Fill';$securityBar.WrapContents=$false
$securityButton=New-BatchButton 'Security settings';$credentialButton=New-BatchButton 'Set credentials';$clearCredential=New-BatchButton 'Clear credentials'
$ssl=New-Object Windows.Forms.CheckBox;$ssl.Text='HTTPS';$ssl.AutoSize=$true;$ssl.Margin=New-Object Windows.Forms.Padding(2,12,12,0)
$identityLabel=New-BatchLabel 'Current Windows identity'
$securityBar.Controls.AddRange(@($securityButton,$credentialButton,$clearCredential,$ssl,$identityLabel));$layout.Controls.Add($securityBar,0,3)
$actions=New-Object Windows.Forms.TableLayoutPanel;$actions.Dock='Fill';$actions.RowCount=2;$actions.ColumnCount=1
for($i=0;$i -lt 2;$i++){[void]$actions.RowStyles.Add((New-Object Windows.Forms.RowStyle('Percent',50)))}
$primary=New-Object Windows.Forms.FlowLayoutPanel;$primary.Dock='Fill';$primary.WrapContents=$false
$secondary=New-Object Windows.Forms.FlowLayoutPanel;$secondary.Dock='Fill';$secondary.WrapContents=$false
$preview=New-BatchButton '1. Preview list';$before=New-BatchButton '2. Capture before';$save=New-BatchButton 'Save baseline'
$after=New-BatchButton '3. Capture after';$cancel=New-BatchButton 'Stop'
foreach($button in @($preview,$before,$after)){$button.BackColor=$blue;$button.ForeColor=[Drawing.Color]::White;$button.FlatAppearance.BorderColor=$blue}
$cancel.ForeColor=[Drawing.Color]::DarkRed
$load=New-BatchButton 'Load baseline';$export=New-BatchButton 'Export report';$reset=New-BatchButton 'New comparison'
$summary=New-BatchLabel 'No items selected'
$primary.Controls.AddRange(@($preview,$before,$save,$after,$cancel));$secondary.Controls.AddRange(@($load,$export,$reset,$summary))
$actions.Controls.Add($primary,0,0);$actions.Controls.Add($secondary,0,1);$layout.Controls.Add($actions,0,4)
$resultsGroup=New-Object Windows.Forms.GroupBox;$resultsGroup.Text='Results - select an item for details';$resultsGroup.Dock='Fill';$resultsGroup.Padding=New-Object Windows.Forms.Padding(8)
$grid=New-Object Windows.Forms.DataGridView;$grid.Dock='Fill';$grid.ReadOnly=$true;$grid.AllowUserToAddRows=$false;$grid.AllowUserToDeleteRows=$false
$grid.RowHeadersVisible=$false;$grid.SelectionMode='FullRowSelect';$grid.MultiSelect=$false;$grid.AutoSizeColumnsMode='Fill';$grid.BackgroundColor=[Drawing.Color]::White
$grid.BorderStyle='None';$grid.CellBorderStyle='SingleHorizontal';$grid.GridColor=[Drawing.ColorTranslator]::FromHtml('#E3EAF3')
$grid.EnableHeadersVisualStyles=$false;$grid.ColumnHeadersDefaultCellStyle.BackColor=$ink;$grid.ColumnHeadersDefaultCellStyle.ForeColor=[Drawing.Color]::White
$grid.ColumnHeadersHeight=38;$grid.ColumnHeadersHeightSizeMode='DisableResizing';$grid.RowTemplate.Height=32
$grid.DefaultCellStyle.SelectionBackColor=[Drawing.ColorTranslator]::FromHtml('#DCEBFF');$grid.DefaultCellStyle.SelectionForeColor=$ink
$grid.AlternatingRowsDefaultCellStyle.BackColor=[Drawing.ColorTranslator]::FromHtml('#F5F8FC')
foreach($column in @('Computer','Service / application','Expected version','Before state','Before version','After state','After version','Result')){[void]$grid.Columns.Add($column,$column)}
$grid.Columns[1].FillWeight=160;$grid.Columns[0].FillWeight=115
foreach($column in $grid.Columns){$column.MinimumWidth=75;$column.SortMode='NotSortable'}
$resultsGroup.Controls.Add($grid);$layout.Controls.Add($resultsGroup,0,5)
$detailGroup=New-Object Windows.Forms.GroupBox;$detailGroup.Text='Evidence and check details';$detailGroup.Dock='Fill';$detailGroup.Padding=New-Object Windows.Forms.Padding(8)
$details=New-BatchBox;$details.Multiline=$true;$details.ReadOnly=$true;$details.ScrollBars='Vertical';$details.BackColor=[Drawing.Color]::White;$details.BorderStyle='None'
$detailGroup.Controls.Add($details);$layout.Controls.Add($detailGroup,0,6)
$status=New-BatchLabel '';$status.Dock='Fill';$layout.Controls.Add($status,0,7)
$progress=New-Object Windows.Forms.ProgressBar;$progress.Dock='Fill';$progress.Minimum=0;$progress.Maximum=1;$layout.Controls.Add($progress,0,8)
$tips=New-Object Windows.Forms.ToolTip
$tips.SetToolTip($preview,'Build and review the list before collecting. Preview does not contact any computer.')
$tips.SetToolTip($expectedBox,'Optional target version. Without it, versions are compared but patch confirmation requires Review.')
$tips.SetToolTip($itemSource,'Names CSV accepts only a DisplayName column. Each item is checked on every selected computer.')
$tips.SetToolTip($save,'Save the baseline before patching. Loaded unsigned evidence requires Review.')


function Update-BatchControls {
    $busy=$null -ne $batch.Task
    $inputs.Enabled=-not $busy
    $mode.Enabled=-not $busy -and -not $batch.Locked
    $hostCsv=$hostSource.SelectedIndex -eq 1;$itemCsv=$itemSource.SelectedIndex -eq 1
    $targetLabel.Text=if($mode.SelectedIndex -eq 1){if($itemCsv){'Applications'}else{'Single application'}}else{if($itemCsv){'Services'}else{'Single service'}}
    $hostBox.Visible=-not $hostCsv;$hostFile.Visible=$hostCsv;$serviceBox.Visible=-not $itemCsv;$serviceFile.Visible=$itemCsv
    $hostBox.Enabled=-not $batch.Locked -and -not $hostCsv;$serviceBox.Enabled=-not $batch.Locked -and -not $itemCsv
    foreach($control in @($hostSource,$itemSource,$hostFile,$serviceFile)){$control.Enabled=-not $batch.Locked}
    $hostBrowse.Enabled=$hostCsv -and -not $batch.Locked;$hostClear.Enabled=$hostBrowse.Enabled
    $serviceBrowse.Enabled=$itemCsv -and -not $batch.Locked;$serviceClear.Enabled=$serviceBrowse.Enabled
    $serviceSettings.Enabled=if($batch.Locked){$batch.Items.Count -eq 1}else{-not $itemCsv}
    $componentBox.Enabled=-not $itemCsv -and -not $batch.Locked
    $preview.Enabled=-not $busy -and -not $batch.Locked
    $before.Enabled=-not $busy -and -not $batch.Locked -and $batch.Items.Count -gt 0
    $after.Enabled=-not $busy -and $batch.Locked -and @($batch.Items | Where-Object { $null -ne $_.Before }).Count -gt 0
    $save.Enabled=$after.Enabled;$export.Enabled=-not $busy -and $batch.Locked
    $load.Enabled=-not $busy;$reset.Enabled=-not $busy;$cancel.Enabled=$busy -and -not $batch.Stop
    $securityButton.Enabled=-not $busy -and -not $batch.Locked
    $credentialButton.Enabled=-not $busy;$clearCredential.Enabled=-not $busy -and $null -ne $batch.Credential;$ssl.Enabled=-not $busy -and -not $batch.Locked
    $progress.Maximum=[Math]::Max(1,$batch.Items.Count);$progress.Value=[Math]::Min($progress.Maximum,$batch.Cursor)
    $counts=@{};foreach($item in $batch.Items){$counts[$item.Result]++}
    $summary.Text=if($batch.Items.Count){'{0} items  |  {1} Pass  |  {2} Fail  |  {3} Review  |  {4} Error' -f $batch.Items.Count,[int]$counts.Pass,[int]$counts.Fail,[int]$counts.Review,[int]$counts.Error}else{'No items selected'}
}
function Invalidate-BatchPreview {
    if($batch.Locked){return}
    $batch.Items=@();$batch.Cursor=0;$grid.Rows.Clear();$details.Clear();Clear-BatchCredential
    $status.Text='Choose inputs, then click 1. Preview list to enable Capture before.';Update-BatchControls
}
function Update-BatchCriteria {
    if(-not $batch.Locked){Invalidate-BatchPreview;return}
    if($null -ne $batch.Task -or $batch.Items.Count -ne 1){return}
    $item=$batch.Items[0];$item.Target.ExpectedVersion=$expectedBox.Text
    if(-not ($item.Target.PSObject.Properties.Name -contains 'ApplicationName')){$item.Target.VersionField=[string]$versionChoice.SelectedItem;$item.Target.ExpectedState=[string]$stateChoice.SelectedItem}
    $batch.Saved=$false
    if($item.Before -and $item.After){
        try{$item.Report=Compare-PatchSnapshot $item.Before $item.After -ExpectedVersion $item.Target.ExpectedVersion -VersionField $item.Target.VersionField -ExpectedState $item.Target.ExpectedState -RequireSignedBaseline:$batch.Security.RequireSignedEvidence -RequireValidSignature:$batch.Security.RequireValidSignature -ExpectedPublisher $batch.Security.ExpectedPublisher;$item.Result=$item.Report.Verdict;$item.Detail=$item.Report.Summary}
        catch{$item.Report=$null;$item.Result='Review';$item.Detail=Get-PatchErrorMessage $_}
    }
    Update-BatchGrid
}
function Get-BatchTargetName($Target) {
    if ($Target.PSObject.Properties.Name -contains 'ApplicationName') { return $Target.ApplicationName }
    return $Target.ServiceName
}
function Test-BatchApplication($Snapshot) { return $Snapshot.PSObject.Properties.Name -contains 'SnapshotType' -and $Snapshot.SnapshotType -eq 'Application' }
function Get-BatchVersion($Snapshot,$Target) {
    if (Test-BatchApplication $Snapshot) { return $Snapshot.DisplayVersion }
    if ($Target.VersionField -eq 'FileVersion' -or -not $Snapshot.ProductVersion) { return $Snapshot.FileVersion }
    return $Snapshot.ProductVersion
}
function Clear-BatchCredential {
    if ($null -ne $batch.Credential) { $batch.Credential.Password.Dispose() };$batch.Credential=$null;$identityLabel.Text='Current Windows identity'
}
function Update-BatchGrid {
    $selected=if ($null -ne $grid.CurrentRow) { $grid.CurrentRow.Index } else { 0 }
    $grid.Rows.Clear()
    foreach ($item in $batch.Items) {
        $bState='';$bVersion='';$aState='';$aVersion=''
        if ($item.Before) { $bState=$item.Before.State; $bVersion=Get-BatchVersion $item.Before $item.Target }
        if ($item.After) { $aState=$item.After.State; $aVersion=Get-BatchVersion $item.After $item.Target }
        $rowIndex=$grid.Rows.Add($item.Target.ComputerName,(Get-BatchTargetName $item.Target),$item.Target.ExpectedVersion,$bState,$bVersion,$aState,$aVersion,$item.Result)
        $palette=switch($item.Result){'Pass'{@('#DCF3E4','#175A32')};'Fail'{@('#FCE1E1','#9F2020')};'Error'{@('#FCE1E1','#9F2020')};'Review'{@('#FFF0C2','#704D00')};default{@('#E7EFFB','#234C80')}}
        $cell=$grid.Rows[$rowIndex].Cells[7];$cell.Style.BackColor=[Drawing.ColorTranslator]::FromHtml($palette[0]);$cell.Style.ForeColor=[Drawing.ColorTranslator]::FromHtml($palette[1])
        $cell.Style.SelectionBackColor=$cell.Style.BackColor;$cell.Style.SelectionForeColor=$cell.Style.ForeColor
        $cell.ToolTipText=$item.Detail
    }
    if ($grid.Rows.Count -gt 0) { $grid.CurrentCell=$grid.Rows[[Math]::Min($selected,$grid.Rows.Count-1)].Cells[0] }
    Update-BatchControls
}
function Get-BatchCertificate {
    if ($batch.Security.SigningCertificateThumbprint) { Get-PatchSigningCertificate $batch.Security.SigningCertificateThumbprint }
}
function Set-BatchPlan($Targets) {
    $batch.Cursor=0
    $batch.Items=@($Targets | ForEach-Object { [pscustomobject]@{Target=$_;Before=$null;After=$null;Report=$null;Result='Pending';Detail='Ready for before capture.'} })
    Update-BatchGrid
    $status.Text=('{0} combinations. Authentication: {1}. Each selected item will be checked on every listed host.' -f $batch.Items.Count,$batch.Security.Authentication)
}
function Select-BatchCsv($Destination) {
    $dialog=New-Object Windows.Forms.OpenFileDialog;$dialog.Filter='CSV files (*.csv)|*.csv';$dialog.CheckFileExists=$true
    try { if ($dialog.ShowDialog($window) -eq 'OK') { $Destination.Text=$dialog.FileName } } finally { $dialog.Dispose() }
}
$hostBrowse.Add_Click({ Select-BatchCsv $hostFile });$serviceBrowse.Add_Click({ Select-BatchCsv $serviceFile })
$hostClear.Add_Click({ $hostFile.Clear() });$serviceClear.Add_Click({ $serviceFile.Clear() })
$hostSource.Add_SelectedIndexChanged({if(-not $batch.Locked){if($hostSource.SelectedIndex -eq 0){$hostFile.Clear()};Invalidate-BatchPreview}})
$itemSource.Add_SelectedIndexChanged({if(-not $batch.Locked){if($itemSource.SelectedIndex -eq 0){$serviceFile.Clear()};Invalidate-BatchPreview}})
$hostFile.Add_TextChanged({if(-not $batch.Locked){$hostSource.SelectedIndex=if($hostFile.Text){1}else{0}}})
$serviceFile.Add_TextChanged({if(-not $batch.Locked){$itemSource.SelectedIndex=if($serviceFile.Text){1}else{0}}})
$mode.Add_SelectedIndexChanged({
    $isApp=$mode.SelectedIndex -eq 1
    $targetLabel.Text=if ($isApp) { 'Single application' } else { 'Single service' }
    $settingsLabel.Text='Compare against'
    $componentBox.Visible=-not $isApp;$componentLabel.Visible=-not $isApp
    foreach($control in @($versionLabel,$versionChoice,$stateLabel,$stateChoice)){$control.Visible=-not $isApp}
    $inputs.RowStyles[3].Height=if($isApp){0}else{42};$layout.RowStyles[2].Height=if($isApp){126}else{168}
    $coverage.Text=if ($isApp) { 'Machine-wide Programs and Features (32/64-bit). Excludes per-user, Store and portable apps.' } else { 'Services: installed component version and observed service state.' }
    if (-not $batch.Locked) {
        $serviceBox.Clear();$serviceFile.Clear();$expectedBox.Clear();$componentBox.Clear();$itemSource.SelectedIndex=0;$versionChoice.SelectedIndex=0;$stateChoice.SelectedIndex=0
        $batch.Items=@();$grid.Rows.Clear();$details.Clear();Clear-BatchCredential
        $status.Text='Mode changed. Enter one exact display name or choose a names-only CSV, then Preview list.'
    }
    Update-BatchControls
})
foreach ($box in @($hostBox,$hostFile,$serviceBox,$serviceFile,$componentBox)) {
    $box.Add_TextChanged({ Invalidate-BatchPreview })
}
$expectedBox.Add_TextChanged({if(-not $batch.Syncing){Update-BatchCriteria}})
$versionChoice.Add_SelectedIndexChanged({if(-not $batch.Syncing){Update-BatchCriteria}})
$stateChoice.Add_SelectedIndexChanged({if(-not $batch.Syncing){Update-BatchCriteria}})
function Get-BatchInputPlan {
        if($hostSource.SelectedIndex -eq 1 -and -not $hostFile.Text){throw 'Choose a hosts CSV or select Single computer.'}
        if($itemSource.SelectedIndex -eq 1 -and -not $serviceFile.Text){throw 'Choose a names CSV or select Single item.'}
        $hosts=if ($hostFile.Text) { @(Import-PatchHostCsv $hostFile.Text) } else { @($hostBox.Text) }
        if ($mode.SelectedIndex -eq 1) {
            $apps=if ($serviceFile.Text) { @(Import-PatchApplicationCsv $serviceFile.Text) } else { @([pscustomobject]@{ApplicationName=$serviceBox.Text;ExpectedVersion=$expectedBox.Text}) }
            New-PatchApplicationPlan -Hosts $hosts -Applications $apps
        } else {
            $services=if ($serviceFile.Text) { @(Import-PatchServiceCsv $serviceFile.Text) } else { @([pscustomobject]@{ServiceName=$serviceBox.Text;ExpectedVersion=$expectedBox.Text;VersionFile=$componentBox.Text;VersionField=[string]$versionChoice.SelectedItem;ExpectedState=[string]$stateChoice.SelectedItem}) }
            New-PatchBatchPlan -Hosts $hosts -Services $services
        }
}
$preview.Add_Click({ try { Set-BatchPlan @(Get-BatchInputPlan) } catch { Show-BatchProblem $_.Exception.Message } })
$credentialButton.Add_Click({
    $entered=$null
    try { $entered=Show-PatchCredentialDialog -Owner $window; if ($null -ne $entered) { Clear-BatchCredential;$batch.Credential=$entered;$identityLabel.Text='Using: '+$entered.UserName };Update-BatchControls }
    catch { Show-BatchProblem (Get-PatchErrorMessage $_) } finally { $entered=$null }
})
$clearCredential.Add_Click({ Clear-BatchCredential;Update-BatchControls })
$securityButton.Add_Click({
    try { $settings=Show-PatchSecurityDialog -Owner $window -Settings $batch.Security; if ($settings) { $batch.Security=$settings };$status.Text='Authentication: '+$batch.Security.Authentication }
    catch { Show-BatchProblem (Get-PatchErrorMessage $_) }
})
$grid.Add_SelectionChanged({
    if ($null -eq $grid.CurrentRow -or $grid.CurrentRow.Index -ge $batch.Items.Count) { return }
    $item=$batch.Items[$grid.CurrentRow.Index]
    $lines=@(($item.Target.ComputerName+' / '+(Get-BatchTargetName $item.Target)),$item.Detail,('Expected version: '+$item.Target.ExpectedVersion))
    if(-not ($item.Target.PSObject.Properties.Name -contains 'ApplicationName')){$lines+=('Version field: '+$item.Target.VersionField+'; expected state: '+$item.Target.ExpectedState)}
    foreach ($stage in @('Before','After')) {
        $snapshot=$item.$stage
        if ($snapshot) {
            if (Test-BatchApplication $snapshot) {
                $lines+=($stage+' registration: '+$snapshot.RegistrationId)
                $lines+=('Registered publisher (not a verified signer): '+$snapshot.Publisher)
                $lines+=('Scope: '+$snapshot.InventoryScope+'; matches: '+$snapshot.MatchCount)
            } else {
                $lines+=($stage+' component: '+$snapshot.VersionPath)
                $lines+=('Product version: '+$snapshot.ProductVersion+'; file version: '+$snapshot.FileVersion+'; state: '+$snapshot.State+'; startup: '+$snapshot.StartMode)
                $lines+=('SHA-256: '+$snapshot.FileSha256+'; process started: '+$snapshot.ProcessStartedAtUtc)
            }
            $lines+=@($snapshot.Notes)
        }
    }
    if ($item.Before -and $item.Before.PSObject.Properties.Name -contains 'EvidenceVerification') { $lines+=('Baseline integrity: '+$item.Before.EvidenceVerification) }
    if ($item.Report) { $lines+=@($item.Report.Checks | ForEach-Object { $_.Result+' - '+$_.Check+': '+$_.Detail }) }
    $details.Text=$lines -join [Environment]::NewLine
})
function Start-NextBatchItem {
    while ($batch.Cursor -lt $batch.Items.Count -and -not $batch.Stop) {
        $item=$batch.Items[$batch.Cursor]
        if ($batch.Stage -eq 'After' -and $null -eq $item.Before) { $item.Result='Review';$item.Detail='No successful before capture. Start a new batch before patching to establish a baseline.';$batch.Cursor++;continue }
        $worker=[PowerShell]::Create()
        $connection=@{Authentication=$batch.Security.Authentication;UseSSL=$ssl.Checked;CheckAuthenticode=$batch.Security.CheckAuthenticode;ConfigurationName=$batch.Security.ConfigurationName}
        if ($batch.Credential) { $connection.Credential=$batch.Credential }
        [void]$worker.AddScript($captureScript).AddArgument($moduleFile).AddArgument($item.Target).AddArgument($connection)
        try {
            $handle=$worker.BeginInvoke();$batch.Task=@{Worker=$worker;Handle=$handle;Started=[DateTime]::UtcNow;Stopping=$false;TimedOut=$false}
            $item.Result='Capturing';$status.Text=('{0}: {1}/{2} - {3} / {4}' -f $batch.Stage,($batch.Cursor+1),$batch.Items.Count,$item.Target.ComputerName,(Get-BatchTargetName $item.Target))
            Update-BatchGrid;return
        } catch { $worker.Dispose();$item.Result='Error';$item.Detail=Get-PatchErrorMessage $_;$batch.Cursor++ }
    }
    if ($batch.Stop) {
        for ($i=$batch.Cursor;$i -lt $batch.Items.Count;$i++) { $batch.Items[$i].Result='Review';$batch.Items[$i].Detail='Not captured: batch stopped.' }
    }
    $batch.Task=$null;Update-BatchGrid
    $status.Text=if ($batch.Stop) { 'Batch stopped. Completed results are retained; uncaptured items require Review.' } else { 'Batch finished. Select a row for details; save the baseline or export the report.' }
}
function Start-BatchStage([string]$Stage) {
    if ($null -ne $batch.Task -or $batch.Items.Count -eq 0) { return }
    $batch.Locked=$true;$batch.Stage=$Stage;$batch.Cursor=0;$batch.Stop=$false
    if ($Stage -eq 'Before') { $batch.Saved=$false }
    foreach ($item in $batch.Items) { $item.After=$null;$item.Report=$null;$item.Result='Pending';$item.Detail='Waiting for capture.' }
    Start-NextBatchItem
}
$before.Add_Click({ Start-BatchStage 'Before' });$after.Add_Click({ Start-BatchStage 'After' })
$cancel.Add_Click({ $batch.Stop=$true;$status.Text='Stopping the current read-only capture; remaining items will not run.';Update-BatchControls })
$timer=New-Object Windows.Forms.Timer;$timer.Interval=150
$onBatchTick={
    if ($null -eq $batch.Task) { return }
    $task=$batch.Task
    if (-not $task.Handle.IsCompleted) {
        if (-not $task.Stopping -and ($batch.Stop -or ([DateTime]::UtcNow-$task.Started).TotalSeconds -gt 60)) {
            $task.TimedOut=-not $batch.Stop;$task.Stopping=$true
            try { [void]$task.Worker.BeginStop($null,$null) } catch { $batch.Stop=$true }
        };return
    }
    $item=$batch.Items[$batch.Cursor];$batch.Task=$null
    try {
        $output=@($task.Worker.EndInvoke($task.Handle))
        if ($task.Stopping -or $task.Worker.HadErrors -or $output.Count -ne 1) { throw 'The pipeline was stopped or the capture did not complete.' }
        if ($null -eq $output[0].Snapshot) { $item.Result='Error';$item.Detail=$output[0].Error }
        elseif ($batch.Stage -eq 'Before') {
            $item.Before=$output[0].Snapshot;$item.Result='Captured';$item.Detail='Before captured. Save the baseline before patching.'
            if (Test-BatchApplication $item.Before) {
                if (-not $item.Before.SelectionReliable) { $item.Result='Review';$item.Detail='Application baseline needs review. Check the registration state and capture notes before patching.' }
            }
        }
        else {
            $item.After=$output[0].Snapshot
            $item.Report=Compare-PatchSnapshot $item.Before $item.After -ExpectedVersion $item.Target.ExpectedVersion -VersionField $item.Target.VersionField -ExpectedState $item.Target.ExpectedState -RequireSignedBaseline:$batch.Security.RequireSignedEvidence -RequireValidSignature:$batch.Security.RequireValidSignature -ExpectedPublisher $batch.Security.ExpectedPublisher
            $item.Result=$item.Report.Verdict;$item.Detail=$item.Report.Summary
        }
    } catch { Write-PatchDiagnostic -Event CaptureFailed -Level Error -Stage $batch.Stage -Item ($batch.Cursor+1) -Failure $_; $item.Report=$null;$item.Result='Review';$item.Detail=if ($task.TimedOut) { 'Capture timed out; no completed result was accepted.' } else { Get-PatchErrorMessage $_ } }
    finally { $task.Worker.Dispose() }
    Write-PatchDiagnostic -Event ItemCompleted -Stage $batch.Stage -Item ($batch.Cursor+1) -Result $item.Result -DurationMs ([long]([DateTime]::UtcNow-$task.Started).TotalMilliseconds)
    $batch.Cursor++;Start-NextBatchItem
}
$timer.Add_Tick($onBatchTick)
$save.Add_Click({
    $dialog=New-Object Windows.Forms.SaveFileDialog;$dialog.Filter='Batch baseline (*.json)|*.json';$dialog.FileName='batch-baseline.json'
    try {
        if ($dialog.ShowDialog($window) -eq 'OK') {
            Save-PatchBatchBaseline -Items $batch.Items -Path $dialog.FileName -SigningCertificate (Get-BatchCertificate) -RequireSignature:$batch.Security.RequireSignedEvidence
            $loaded=@(Read-PatchBatchBaseline $dialog.FileName -TrustedSignerThumbprint $batch.Security.TrustedSignerThumbprint -RequireSignature:$batch.Security.RequireSignedEvidence)
            for ($i=0;$i -lt $batch.Items.Count;$i++) { $batch.Items[$i].Before=$loaded[$i].Before;$batch.Items[$i].After=$null;$batch.Items[$i].Report=$null;$batch.Items[$i].Result='Review';$batch.Items[$i].Detail='Baseline saved and reloaded. Capture after to compare.' }
            $batch.Saved=$true;Update-BatchGrid;$status.Text='Baseline saved and verification status applied.'
        }
    } catch { Show-BatchProblem (Get-PatchErrorMessage $_) } finally { $dialog.Dispose() }
})
function Confirm-BatchDiscard {
    if ($batch.Saved -or -not $batch.Locked) { return $true }
    return [Windows.Forms.MessageBox]::Show($window,'Discard the unsaved batch baseline?','Unsaved baseline','YesNo','Question') -eq 'Yes'
}
function Set-BatchLoadedItems($Items){
    $batch.Items=@($Items);$batch.Locked=$true;$batch.Saved=$true;$batch.Cursor=0;$batch.Syncing=$true
    try{
        $target=$batch.Items[0].Target
        $mode.SelectedIndex=if($target.PSObject.Properties.Name -contains 'ApplicationName'){1}else{0}
        $hostSource.SelectedIndex=0;$itemSource.SelectedIndex=0;$hostFile.Clear();$serviceFile.Clear()
        $hostBox.Text=if($batch.Items.Count -eq 1){$target.ComputerName}else{'Loaded targets - see results'}
        $serviceBox.Text=if($batch.Items.Count -eq 1){Get-BatchTargetName $target}else{'Loaded targets - see results'}
        $expectedBox.Text=$target.ExpectedVersion;$componentBox.Text=$target.VersionFile
        if($mode.SelectedIndex -eq 0){$versionChoice.SelectedItem=$target.VersionField;$stateChoice.SelectedItem=$target.ExpectedState}
    }finally{$batch.Syncing=$false}
    Clear-BatchCredential;Update-BatchGrid
}
$load.Add_Click({
    if (-not (Confirm-BatchDiscard)) { return }
    $dialog=New-Object Windows.Forms.OpenFileDialog;$dialog.Filter='Patch Validator baseline (*.json)|*.json'
    try {
        if ($dialog.ShowDialog($window) -eq 'OK') {
            $items=@(Read-PatchBatchBaseline $dialog.FileName -TrustedSignerThumbprint $batch.Security.TrustedSignerThumbprint -RequireSignature:$batch.Security.RequireSignedEvidence -AllowSingleSnapshot)
            Set-BatchLoadedItems $items;$status.Text='Baseline loaded. Verify the targets, set credentials if needed, then Capture after.'
        }
    } catch { Show-BatchProblem (Get-PatchErrorMessage $_) } finally { $dialog.Dispose() }
})
$export.Add_Click({
    $dialog=New-Object Windows.Forms.SaveFileDialog;$dialog.Filter='Batch report (*.json)|*.json';$dialog.FileName='batch-report.json'
    try {
        if ($dialog.ShowDialog($window) -eq 'OK') {
            Save-PatchBatchReport $batch.Items $dialog.FileName -RequireSignedBaseline:$batch.Security.RequireSignedEvidence -RequireValidSignature:$batch.Security.RequireValidSignature -ExpectedPublisher $batch.Security.ExpectedPublisher -SigningCertificate (Get-BatchCertificate) -RequireSignature:$batch.Security.RequireSignedEvidence
            $status.Text='Batch report exported. Missing or failed captures are included as Review.'
        }
    } catch { Show-BatchProblem (Get-PatchErrorMessage $_) } finally { $dialog.Dispose() }
})
$reset.Add_Click({ if (Confirm-BatchDiscard) { $batch.Items=@();$batch.Locked=$false;$batch.Saved=$true;Clear-BatchCredential;Update-BatchGrid;$details.Clear();$status.Text='Choose inputs and preview a new batch.' } })
$window.Add_FormClosing({param($sender,$eventArgs)
    if ($null -ne $batch.Task) { $eventArgs.Cancel=$true;$batch.Stop=$true;$status.Text='Stopping capture. Close again after the batch stops.' }
    elseif (-not (Confirm-BatchDiscard)) { $eventArgs.Cancel=$true }
})
$status.Text='Choose Services or Installed applications above, then click 1. Preview list. No computers are contacted during preview.'
Update-BatchControls
try {
    if ($SmokeTest) {
        $hostSource.SelectedIndex=1
        $rejected=$false;try{Get-BatchInputPlan | Out-Null}catch{$rejected=$true}
        if(-not $rejected -or $hostBox.Enabled){throw 'CSV selection without a file fell back to a typed computer.'}
        $hostSource.SelectedIndex=0
        $serviceBox.Text='EventLog';$versionChoice.SelectedItem='FileVersion';$stateChoice.SelectedItem='Running'
        $testPlan=@(Get-BatchInputPlan)
        if($testPlan[0].VersionField -ne 'FileVersion' -or $testPlan[0].ExpectedState -ne 'Running'){throw 'Service comparison settings were lost in the unified window.'}
        $versionChoice.SelectedIndex=0;$stateChoice.SelectedIndex=0
        Set-BatchPlan @(New-PatchBatchPlan @('host1.example.com','host2.example.com') @('Svc1','Svc2'))
        if ($grid.Rows.Count -ne 4 -or -not $before.Enabled -or $after.Enabled) { throw 'Batch preview controls failed.' }
        $batch.Task=@{SmokeTest=$true};Update-BatchControls
        if ($inputs.Enabled -or $securityButton.Enabled -or $credentialButton.Enabled -or -not $cancel.Enabled) { throw 'Batch controls are not locked during capture.' }
        $batch.Task=$null
        $batch.Credential=New-Object Management.Automation.PSCredential('EXAMPLE\test',(ConvertTo-SecureString 'Dummy test password' -AsPlainText -Force))
        $hostBox.Text='changed.example.com'
        if ($null -ne $batch.Credential -or $batch.Items.Count -ne 0) { throw 'Changed targets retained credentials or stale preview.' }
        # Exercise the real asynchronous queue without contacting any host.
        $captureScript={
            param($Module,$Target,$Connection)
            if ($Target.ComputerName -eq 'failed.example.com') { return [pscustomobject]@{Snapshot=$null;Error='Simulated connection failure.'} }
            $snapshot=[pscustomobject]@{SchemaVersion=1;CapturedAtUtc='2026-01-01T10:00:00Z';ComputerName='FIXTURE';ComputerIdentity='11111111-1111-1111-1111-111111111111';ServiceName=$Target.ServiceName;DisplayName='Fixture';State='Running';StartMode='Auto';ProcessId=10;ProcessStartedAtUtc='2026-01-01T09:00:00Z';ExecutablePath='C:\App\svc.exe';VersionPath='C:\App\svc.exe';VersionSource='Service executable';ProductName='Fixture';CompanyName='Fixture';ProductVersion='1.0';FileVersion='1.0';FileSha256=('A'*64);FileModifiedAtUtc='2026-01-01T08:00:00Z';SelectionReliable=$true;Notes=@()}
            [pscustomobject]@{Snapshot=$snapshot;Error=$null}
        }
        Set-BatchPlan @(New-PatchBatchPlan @('ok.example.com','failed.example.com','later.example.com') @('Svc1'))
        Start-BatchStage 'Before'
        $deadline=[DateTime]::UtcNow.AddSeconds(15)
        while ($null -ne $batch.Task -and [DateTime]::UtcNow -lt $deadline) { & $onBatchTick;[Threading.Thread]::Sleep(10) }
        if ($null -ne $batch.Task -or -not $batch.Items[0].Before -or $batch.Items[1].Before -or -not $batch.Items[2].Before) { throw 'Batch did not continue after a failed capture.' }
        $captureScript=[scriptblock]::Create($captureScript.ToString().Replace("CapturedAtUtc='2026-01-01T10:00:00Z'","CapturedAtUtc='2026-01-01T11:00:00Z'"))
        Start-BatchStage 'After'
        $deadline=[DateTime]::UtcNow.AddSeconds(15)
        while ($null -ne $batch.Task -and [DateTime]::UtcNow -lt $deadline) { & $onBatchTick;[Threading.Thread]::Sleep(10) }
        if ($null -ne $batch.Task -or -not $batch.Items[0].Report -or $batch.Items[1].Result -ne 'Review' -or -not $batch.Items[2].Report) { throw 'Batch comparison did not preserve per-item results.' }
        Start-BatchStage 'After';$batch.Stop=$true
        $deadline=[DateTime]::UtcNow.AddSeconds(15)
        while ($null -ne $batch.Task -and [DateTime]::UtcNow -lt $deadline) { & $onBatchTick;[Threading.Thread]::Sleep(10) }
        if ($null -ne $batch.Task -or $null -ne $batch.Items[2].After -or $batch.Items[2].Result -ne 'Review') { throw 'Stopped batch retained stale results or continued scanning.' }
        $batch.Locked=$false;$batch.Saved=$true;$batch.Stop=$false
        $mode.SelectedIndex=1
        if ($batch.Items.Count -ne 0 -or $componentBox.Visible -or $targetLabel.Text -ne 'Single application') { throw 'Application mode retained a service plan or service-only settings.' }
        $hostBox.Text='apphost.example.com';$serviceBox.Text='Example Editor';$expectedBox.Text='2.0'
        Set-BatchPlan @(Get-BatchInputPlan)
        if ($batch.Items.Count -ne 1 -or $batch.Items[0].Target.ApplicationName -ne 'Example Editor' -or -not $before.Enabled) { throw 'Single application preview failed.' }
        $serviceFile.Text=Join-Path $PSScriptRoot 'examples\applications.csv'
        Set-BatchPlan @(Get-BatchInputPlan)
        if ($batch.Items.Count -ne 2 -or $serviceBox.Enabled -or $serviceSettings.Enabled) { throw 'Application CSV preview failed.' }
        $serviceFile.Clear();Set-BatchPlan @(Get-BatchInputPlan)
        $captureScript={
            param($Module,$Target,$Connection)
            $snapshot=[pscustomobject]@{SnapshotType='Application';SchemaVersion=1;CapturedAtUtc='2026-01-01T10:00:00Z';ComputerName='FIXTURE';ComputerIdentity='11111111-1111-1111-1111-111111111111';DisplayName=$Target.ApplicationName;State='Installed';DisplayVersion='1.0';Publisher='Example';InstallLocation='C:\Example';RegistrationId='HKLM|Registry64|Example';InventoryScope='Machine';MatchCount=1;SelectionReliable=$true;Notes=@()}
            [pscustomobject]@{Snapshot=$snapshot;Error=$null}
        }
        Start-BatchStage 'Before'
        $deadline=[DateTime]::UtcNow.AddSeconds(15)
        while ($null -ne $batch.Task -and [DateTime]::UtcNow -lt $deadline) { & $onBatchTick;[Threading.Thread]::Sleep(10) }
        if ($null -ne $batch.Task -or -not $batch.Items[0].Before -or $mode.Enabled -or $grid.Rows[0].Cells[4].Value -ne '1.0') { throw 'Application before capture or mode locking failed.' }
        $captureScript=[scriptblock]::Create($captureScript.ToString().Replace("CapturedAtUtc='2026-01-01T10:00:00Z'","CapturedAtUtc='2026-01-01T11:00:00Z'").Replace("DisplayVersion='1.0'","DisplayVersion='2.0'"))
        Start-BatchStage 'After'
        $deadline=[DateTime]::UtcNow.AddSeconds(15)
        while ($null -ne $batch.Task -and [DateTime]::UtcNow -lt $deadline) { & $onBatchTick;[Threading.Thread]::Sleep(10) }
        if ($null -ne $batch.Task -or $batch.Items[0].Result -ne 'Pass' -or $grid.Rows[0].Cells[6].Value -ne '2.0') { throw 'Application after capture did not compare and display registered versions.' }
        $expectedBox.Text='3.0'
        if($batch.Items[0].Result -ne 'Fail' -or $batch.Items[0].Target.ExpectedVersion -ne '3.0'){throw 'Single-item comparison settings did not recalculate results.'}
        $expectedBox.Text='2.0'
        if($batch.Items[0].Result -ne 'Pass'){throw 'Expected-version adjustment did not restore the correct comparison.'}
        $loadedItem=[pscustomobject]@{Target=$batch.Items[0].Target;Before=$batch.Items[0].Before;After=$batch.Items[0].After;Report=$batch.Items[0].Report;Result=$batch.Items[0].Result;Detail=$batch.Items[0].Detail}
        Set-BatchLoadedItems @($loadedItem)
        if($expectedBox.Text -ne '2.0' -or $mode.SelectedIndex -ne 1 -or $hostBox.Enabled -or -not $after.Enabled -or -not $batch.Saved){throw 'Loaded application baseline controls or comparison settings were not restored.'}
        if ($PreviewPath) {
            $layout.Font=$window.Font;$layout.Parent=$null;$layout.Size=$window.ClientSize;$layout.CreateControl();$layout.PerformLayout()
            $bitmap=New-Object Drawing.Bitmap($layout.Width,$layout.Height)
            try { $layout.DrawToBitmap($bitmap,(New-Object Drawing.Rectangle(0,0,$layout.Width,$layout.Height)));$bitmap.Save([IO.Path]::GetFullPath($PreviewPath)) } finally { $bitmap.Dispose();$layout.Dispose() }
        }
        'Batch GUI smoke test passed.'
    } else { $timer.Start(); if ($Owner) { [void]$window.ShowDialog($Owner) } else { [void]$window.ShowDialog() } }
} finally { Write-PatchDiagnostic -Event GuiClosed; $timer.Stop();$timer.Dispose();Clear-BatchCredential;$tips.Dispose();$window.Dispose() }
