#requires -Version 5.1
# Fixed outbound operations share the controller's queue and appear on its dashboard.
function Invoke-RecoveryAPI([string]$Provision,[string]$Route,$Body){
    . $Provision
    $ErrorActionPreference='Stop'
    $configPath=Join-Path $env:ProgramData 'FortressBackup\agent.json'
    if(!(Test-Path -LiteralPath $configPath)){throw 'Save and connect in Configuration first.'}
    $config=Get-Content -LiteralPath $configPath -Raw | ConvertFrom-Json
    $uri=$null
    if(![uri]::TryCreate([string]$config.controllerUrl,[UriKind]::Absolute,[ref]$uri) -or $uri.Scheme -ne 'https' -or $uri.UserInfo -or $uri.AbsolutePath -ne '/' -or $uri.Query -or $uri.Fragment){throw 'Configure a trusted HTTPS controller first.'}
    $secret=Read-FortressToken $config
    [Net.ServicePointManager]::SecurityProtocol=[Net.SecurityProtocolType]::Tls12
    try {
        $result=Invoke-RestMethod -Uri ($config.controllerUrl.TrimEnd('/')+'/api/managed-agents/'+$Route) -Method Post -ContentType 'application/json' -Headers @{'Authorization'='Bearer '+$secret;'X-Fortress-Agent-Id'=[string]$config.agentId} -Body ($Body | ConvertTo-Json -Depth 8 -Compress) -TimeoutSec 30 -MaximumRedirection 0
    }catch{
        $detail='Controller request failed. Check the HTTPS connection and Managed Clients.'
        # Show actionable controller conflicts (old runtime / active job), never credentials.
        if($_.Exception.Response -and [int]$_.Exception.Response.StatusCode -eq 409){
            try{$errorBody=$_.ErrorDetails.Message | ConvertFrom-Json;if($errorBody.error){$detail=([string]$errorBody.error -replace '[\x00-\x1f\x7f]',' ').Substring(0,[Math]::Min(400,([string]$errorBody.error).Length))}}catch{}
        }
        throw $detail
    }
    if($Route -eq 'request'){
        # A queued request remains visible even if the task is temporarily unavailable.
        try {Start-ScheduledTask -TaskName 'FortressBackup-Windows' -ErrorAction Stop}catch{}
    }
    return ($result | ConvertTo-Json -Depth 12 -Compress)
}

function Format-FortressBytes([long]$Bytes){
    if($Bytes -lt 1024){return "$Bytes B"}
    $units=@('KiB','MiB','GiB','TiB','PiB')
    $value=$Bytes / 1KB
    $index=0
    while($value -ge 1024 -and $index -lt $units.Length-1){$value/=1024;$index++}
    return '{0:0.#} {1}' -f $value,$units[$index]
}

function Get-FortressRecoverySize([string]$JobId){
    if(!$JobId){return}
    $file=Join-Path $env:ProgramData 'FortressBackup\recovery-size.json'
    try{
        $data=[IO.File]::ReadAllText($file) | ConvertFrom-Json
        if($data.jobId -eq $JobId){return $data}
    }catch{
        # Older agents do not write local measurements. Never reuse a previous job.
        return
    }
}

function Add-RecoveryPanel($Form,$SetupState,$Content,$BackupButton){
    $formatBytes=${function:Format-FortressBytes}
    $readSize=${function:Get-FortressRecoverySize}
    $provisionPath=Join-Path $PSScriptRoot 'provision.ps1'
    $invokeAPI=${function:Invoke-RecoveryAPI}
    $errorMessage=${function:Get-FortressErrorMessage}
    $panel=New-FortressControl $Content Panel recovery
    $panel.Dock='Fill';$panel.Visible=$false;$panel.Margin=New-Object Windows.Forms.Padding(0)
    $r=@{Worker=$null;Pending=$null;Job=$null;Operation='';Request=$null;Offset=0;More=$false;Directory='/';Snapshot='';AllDevices=$true;SnapshotBytes=$null;SelectedBytes=$null;Selected=(New-Object 'Collections.Generic.Dictionary[string,object]' ([StringComparer]::Ordinal));NextPoll=[datetime]::MinValue;RestorePath=''}
    $panel.Tag=$r
    $scroll=New-FortressControl $panel Panel recoveryScroll
    $scroll.Dock='Fill';$scroll.AutoScroll=$true
    $layout=New-FortressTable $scroll recoveryLayout
    $fitViewport={ $layout.MinimumSize=New-Object Drawing.Size(0,$scroll.ClientSize.Height) }.GetNewClosure()
    $scroll.Add_SizeChanged($fitViewport)
    [void]$layout.RowStyles.Add((New-Object Windows.Forms.RowStyle([Windows.Forms.SizeType]::AutoSize)))
    [void]$layout.RowStyles.Add((New-Object Windows.Forms.RowStyle([Windows.Forms.SizeType]::Percent,100)))
    [void]$layout.RowStyles.Add((New-Object Windows.Forms.RowStyle([Windows.Forms.SizeType]::AutoSize)))
    $snapshotRow=New-FortressTable $null snapshotRow 2
    $snapshotRow.ColumnStyles[1].SizeType='AutoSize';$snapshotRow.BackColor=[Drawing.Color]::White
    $snapshotRow.Padding=New-Object Windows.Forms.Padding(16,12,16,12);$snapshotRow.Margin=New-Object Windows.Forms.Padding(0,0,0,12)
    $layout.Controls.Add($snapshotRow,0,0)
    $snapshotLabel=New-FortressControl $null Label snapshotLabel 'Saved version'
    $snapshotLabel.Font=New-Object Drawing.Font('Segoe UI',12,[Drawing.FontStyle]::Bold)
    $snapshotRow.Controls.Add($snapshotLabel,0,0)
    $scope=New-FortressControl $null CheckBox scope 'Include other devices'
    $scope.AutoSize=$true;$scope.Anchor='Right';$scope.Checked=$true;$snapshotRow.Controls.Add($scope,1,0)
    $load=New-FortressButton $null load 'Refresh snapshots'
    $load.Margin=New-Object Windows.Forms.Padding(12,0,0,0);$load.Anchor='Right';$snapshotRow.Controls.Add($load,1,1)
    $versions=New-FortressControl $null ComboBox snapshots
    $versions.DropDownStyle='DropDownList';$versions.DisplayMember='Label';$versions.AccessibleName='Saved backup version'
    $versions.DrawMode='OwnerDrawFixed';$versions.ItemHeight=28
    $versions.Add_DrawItem({param($sender,$event)
        $event.DrawBackground()
        $text=if($event.Index -ge 0){[string]$sender.Items[$event.Index].Label}else{'Choose a saved version...'}
        $color=if($event.Index -ge 0){$event.ForeColor}else{[Drawing.ColorTranslator]::FromHtml('#64748B')}
        [Windows.Forms.TextRenderer]::DrawText($event.Graphics,$text,$event.Font,$event.Bounds,$color,([Windows.Forms.TextFormatFlags]::VerticalCenter -bor [Windows.Forms.TextFormatFlags]::EndEllipsis))
        $event.DrawFocusRectangle()
    }.GetNewClosure())
    $versions.Anchor='Left,Right';$versions.Margin=New-Object Windows.Forms.Padding(0);$snapshotRow.Controls.Add($versions,0,1)
    $browser=New-FortressTable $null fileBrowser
    $browser.Dock='Fill';$browser.AutoSize=$false;$browser.BackColor=[Drawing.Color]::White;$browser.Padding=New-Object Windows.Forms.Padding(16)
    $browser.MinimumSize=New-Object Drawing.Size(0,156);$browser.Margin=New-Object Windows.Forms.Padding(0,0,0,8);$layout.Controls.Add($browser,0,1)
    [void]$browser.RowStyles.Add((New-Object Windows.Forms.RowStyle([Windows.Forms.SizeType]::AutoSize)))
    [void]$browser.RowStyles.Add((New-Object Windows.Forms.RowStyle([Windows.Forms.SizeType]::Percent,100)))
    $browserToolbar=New-FortressTable $null browserToolbar 2
    $browserToolbar.ColumnStyles[1].SizeType='AutoSize';$browserToolbar.Margin=New-Object Windows.Forms.Padding(0,0,0,12);$browser.Controls.Add($browserToolbar,0,0)
    $directory=New-FortressControl $null Label directory 'Folder: /'
    $directory.AutoSize=$false;$directory.AutoEllipsis=$true;$directory.Dock='Fill';$directory.TextAlign='MiddleLeft';$directory.Margin=New-Object Windows.Forms.Padding(0,0,12,0);$browserToolbar.Controls.Add($directory,0,0)
    $browseActions=New-FortressFlow $null browseActions;$browseActions.Margin=New-Object Windows.Forms.Padding(0);$browserToolbar.Controls.Add($browseActions,1,0)
    $up=New-FortressButton $browseActions up 'Up one folder'
    $enter=New-FortressButton $browseActions enter 'Open folder';$enter.Margin=New-Object Windows.Forms.Padding(0)
    $fileArea=New-FortressControl $null Panel fileArea;$fileArea.Dock='Fill';$fileArea.Margin=New-Object Windows.Forms.Padding(0);$browser.Controls.Add($fileArea,0,1)
    $entries=New-FortressControl $fileArea ListView entries
    $entries.Dock='Fill';$entries.View='Details';$entries.CheckBoxes=$true;$entries.FullRowSelect=$true
    $entries.MultiSelect=$false;$entries.HideSelection=$false;$entries.HeaderStyle='Nonclickable'
    $entries.BorderStyle='None';$entries.AccessibleName='Files and folders in saved backup'
    [void]$entries.Columns.Add('Name')
    [void]$entries.Columns.Add('Type',96)
    [void]$entries.Columns.Add('Size',104,[Windows.Forms.HorizontalAlignment]::Right)
    $fitColumns={
        $width=$entries.ClientSize.Width-$entries.Columns[1].Width-$entries.Columns[2].Width
        $entries.Columns[0].Width=[Math]::Max(120,$width-2)
    }.GetNewClosure()
    $entries.Add_ClientSizeChanged($fitColumns)
    $empty=New-FortressControl $fileArea Label emptyFiles "Choose a saved version`n`nFiles and folders will appear here."
    $empty.AutoSize=$false;$empty.Dock='Fill';$empty.TextAlign='MiddleCenter';$empty.ForeColor=[Drawing.ColorTranslator]::FromHtml('#64748B');$empty.BackColor=[Drawing.Color]::White;$empty.BringToFront()
    $selection=New-FortressTable $null selection 2;$selection.ColumnStyles[1].SizeType='AutoSize';$selection.Margin=New-Object Windows.Forms.Padding(0,8,0,8);$layout.Controls.Add($selection,0,2)
    $selected=New-FortressControl $null Label selected '0 selected'
    $selected.ForeColor=[Drawing.ColorTranslator]::FromHtml('#4338CA');$selected.Anchor='Left,Right';$selection.Controls.Add($selected,0,0)
    $selectionActions=New-FortressFlow $null selectionActions;$selectionActions.Margin=New-Object Windows.Forms.Padding(0);$selection.Controls.Add($selectionActions,1,0)
    $more=New-FortressButton $selectionActions more 'Load more'
    $clear=New-FortressButton $selectionActions clear 'Clear selection'
    $clear.Margin=New-Object Windows.Forms.Padding(0);$clear.MinimumSize=New-Object Drawing.Size(0,28);$clear.Padding=New-Object Windows.Forms.Padding(10,2,10,2)
    $restoreActions=New-FortressFlow $null restoreActions;$restoreActions.Margin=New-Object Windows.Forms.Padding(0,8,0,0);$selection.Controls.Add($restoreActions,0,1);$selection.SetColumnSpan($restoreActions,2)
    $restore=New-FortressButton $restoreActions restore 'Restore selected' primary
    $all=New-FortressButton $restoreActions restoreAll 'Restore entire backup'
    $operation=New-FortressCard $panel operation
    $operation.Dock='Bottom';$operation.Padding=New-Object Windows.Forms.Padding(16,12,16,12)
    $activity=New-FortressControl $null Label activity 'Ready'
    $activity.Font=New-Object Drawing.Font('Segoe UI',12,[Drawing.FontStyle]::Bold);$operation.Controls.Add($activity,0,0)
    $status=New-FortressControl $null TextBox status 'Choose a saved version to browse files.'
    $status.Multiline=$true;$status.ReadOnly=$true;$status.AccessibleName='Restore status';$status.BorderStyle='None';$status.BackColor=[Drawing.Color]::White;$status.Height=44;$status.Margin=New-Object Windows.Forms.Padding(0);$status.TabStop=$false;$operation.Controls.Add($status,0,1)
    $backupProgress=New-FortressControl $null ProgressBar backupProgress
    $backupProgress.Height=10;$backupProgress.Maximum=1000;$backupProgress.Visible=$false;$backupProgress.AccessibleName='Backup progress';$operation.Controls.Add($backupProgress,0,2)
    $progressText=New-FortressControl $null Label progressText
    $progressText.Visible=$false;$progressText.ForeColor=[Drawing.ColorTranslator]::FromHtml('#4338CA');$progressText.AccessibleName='Backup progress details';$operation.Controls.Add($progressText,0,3)
    $operationActions=New-FortressFlow $null operationActions;$operationActions.Margin=New-Object Windows.Forms.Padding(0);$operation.Controls.Add($operationActions,0,4)
    $cancel=New-FortressButton $operationActions cancel 'Cancel operation'
    $open=New-FortressButton $operationActions open 'Open restored folder'
    $backup=$BackupButton
    $setEnabled={param([bool]$enabled)
        $enabled=$enabled -and !$r.Worker -and (!$r.Job -or $r.Job.state -notin @('pending','running'))
        $configured=Test-Path -LiteralPath (Join-Path $env:ProgramData 'FortressBackup\agent.json')
        $load.Enabled=$enabled -and $configured;$scope.Enabled=$load.Enabled
        $backup.Visible=$configured
        $backup.Enabled=$enabled -and $configured -and !$SetupState.Worker -and !$SetupState.FoldersChanged -and !$SetupState.ConnectionChanged
        $versions.Enabled=$enabled -and $versions.Items.Count -gt 0
        $up.Enabled=$enabled -and $r.Snapshot -and $r.Directory -ne '/'
        $more.Enabled=$enabled -and $r.More
        $entries.Enabled=$enabled;$clear.Enabled=$enabled -and $r.Selected.Count -gt 0
        $enter.Enabled=$enabled -and $entries.SelectedItems.Count -eq 1 -and $entries.SelectedItems[0].Tag.type -eq 'dir'
        $restore.Enabled=$enabled -and $r.Snapshot -and $r.Selected.Count -gt 0 -and $r.Selected.Count -le 100
        $all.Enabled=$enabled -and !!$r.Snapshot
        $cancel.Enabled=!!$r.Job -and $r.Job.state -in @('pending','running') -and !$r.Worker
        $open.Enabled=$enabled -and !!$r.RestorePath
        $open.Visible=!!$r.RestorePath;$cancel.Visible=$cancel.Enabled
        $more.Visible=$r.More
        $browserToolbar.Visible=!!$r.Snapshot
        $selection.Visible=!!$r.Snapshot -or $r.More
        $restoreActions.Visible=!!$r.Snapshot
        $clear.Visible=$r.Selected.Count -gt 0;$selected.Visible=!!$r.Snapshot
        $r.SelectedBytes=$null
        if($r.Selected.Count -gt 100){
            $selected.Text='Select up to 100 items'
        }elseif($r.Selected.Count){
            $r.SelectedBytes=[long]0
            foreach($entry in $r.Selected.Values){
                if($entry.type -ne 'file' -or $null -eq $entry.size){$r.SelectedBytes=$null;break}
                $r.SelectedBytes+=[long]$entry.size
            }
            $estimate=if($null -ne $r.SelectedBytes){& $formatBytes $r.SelectedBytes}else{'Size pending'}
            $selected.Text="$($r.Selected.Count) selected  |  $estimate"
        }else{
            $selected.Text=if($null -ne $r.SnapshotBytes){'Entire backup  |  '+(& $formatBytes $r.SnapshotBytes)}else{'Size calculated during restore'}
        }
        $empty.Visible=$entries.Items.Count -eq 0
        $entries.Visible=$entries.Items.Count -gt 0
        if($empty.Visible){$empty.BringToFront()}
        if(!$configured){$empty.Text="Connect this device first`n`nOpen Device settings, choose folders, then Save and connect."}
    }.GetNewClosure()
    $SetupState.RecoveryRefresh=$setEnabled
    $start={param([string]$operation,$request)
        if($SetupState.Worker -or $r.Worker -or ($r.Job -and $r.Job.state -in @('pending','running'))){return}
        if($operation -in @('snapshots','files','restore')){$request.allDevices=$r.AllDevices}
        $r.Operation=$operation;$r.Request=$request;$r.Job=$null;$r.RestorePath=''
        $progressText.Visible=$false;$backupProgress.Visible=$false
        $activity.Text=switch($operation){'snapshots'{'Loading backups'} 'files'{'Loading files'} 'backup'{'Backing up this device'} 'restore'{'Restoring files'}}
        $status.ScrollBars='None';$status.ForeColor=[Drawing.ColorTranslator]::FromHtml('#334155')
        if($operation -in @('snapshots','files')){$empty.Text=$activity.Text+'...'}
        $status.Text='Contacting the controller...'; & $setEnabled $false
        $r.Worker=[PowerShell]::Create()
        [void]$r.Worker.AddScript($invokeAPI.ToString()).AddArgument($provisionPath).AddArgument('request').AddArgument(@{operation=$operation;request=$request})
        $r.Pending=$r.Worker.BeginInvoke();$SetupState.RecoveryWorker=$true
    }.GetNewClosure()
    $browse={param([string]$path)
        $r.Directory=$path;$directory.Text='Folder: '+$path;$r.Offset=0;$r.More=$false;$entries.Items.Clear()
        & $start 'files' @{snapshotId=$r.Snapshot;directory=$path;offset=0}
    }.GetNewClosure()
    $resetSnapshots={
        $r.Snapshot='';$r.SnapshotBytes=$null;$r.Selected.Clear();$r.Offset=0;$r.More=$false
        $versions.Items.Clear();$entries.Items.Clear()
    }.GetNewClosure()
    $SetupState.ResetSnapshots=$resetSnapshots
    $scope.Add_CheckedChanged({
        $r.AllDevices=$scope.Checked
        & $resetSnapshots
        $empty.Text='Click Refresh snapshots to load backups for these devices.'
        $activity.Text='Device filter changed';$status.Text=$empty.Text
        $status.ForeColor=[Drawing.ColorTranslator]::FromHtml('#334155');$status.ScrollBars='None'
        & $setEnabled $true
    }.GetNewClosure())
    $load.Add_Click({
        & $resetSnapshots
        & $start 'snapshots' @{offset=0}
    }.GetNewClosure())
    $backup.Add_Click({ & $start 'backup' @{} }.GetNewClosure())
    $versions.Add_SelectionChangeCommitted({
        if($versions.SelectedItem){$r.Snapshot=$versions.SelectedItem.Id;$r.SnapshotBytes=$versions.SelectedItem.Bytes;$r.Selected.Clear(); & $browse '/'}
    }.GetNewClosure())
    $entries.Add_ItemChecked({param($sender,$event)
        $item=$event.Item
        if(!$item.Tag){return}
        if($item.Checked){$r.Selected[[string]$item.Tag.path]=$item.Tag}else{[void]$r.Selected.Remove($item.Tag.path)}
        & $setEnabled (!$r.Worker)
    }.GetNewClosure())
    $entries.Add_SelectedIndexChanged({ & $setEnabled (!$r.Worker) }.GetNewClosure())
    $enter.Add_Click({
        if($entries.SelectedItems.Count -eq 1 -and $entries.SelectedItems[0].Tag.type -eq 'dir'){
            & $browse $entries.SelectedItems[0].Tag.path
        }
    }.GetNewClosure())
    $entries.Add_KeyDown({param($sender,$event)
        if($event.KeyCode -eq 'Enter' -and $enter.Enabled){$event.SuppressKeyPress=$true;$enter.PerformClick()}
        if($event.KeyCode -eq 'Back' -and $up.Enabled){$event.SuppressKeyPress=$true;$up.PerformClick()}
    }.GetNewClosure())
    $up.Add_Click({$path=$r.Directory.Substring(0,$r.Directory.LastIndexOf('/'));if(!$path){$path='/'}; & $browse $path}.GetNewClosure())
    $more.Add_Click({
        if($r.Snapshot){ & $start 'files' @{snapshotId=$r.Snapshot;directory=$r.Directory;offset=$r.Offset}}
        else{ & $start 'snapshots' @{offset=$r.Offset}}
    }.GetNewClosure())
    $clear.Add_Click({$r.Selected.Clear();foreach($item in $entries.Items){$item.Checked=$false}; & $setEnabled $true}.GetNewClosure())
    $restore.Add_Click({if($r.Selected.Count -gt 0 -and $r.Selected.Count -le 100){ & $start 'restore' @{snapshotId=$r.Snapshot;paths=@($r.Selected.Keys)}}}.GetNewClosure())
    $all.Add_Click({
        if(!$r.Snapshot){return}
        $message="Restore all files from $($versions.SelectedItem.Label)?`n`nThis includes unchecked files and folders. The copy will use space on this device. Original files stay in place."
        if([Windows.Forms.MessageBox]::Show($Form,$message,'Restore entire backup','YesNo','Question','Button2') -eq 'Yes'){
            & $start 'restore' @{snapshotId=$r.Snapshot}
        }
    }.GetNewClosure())
    $open.Add_Click({
        $base=[IO.Path]::GetFullPath((Join-Path $env:ProgramData 'FortressBackup\restores'))+'\'
        $target=[IO.Path]::GetFullPath($r.RestorePath)
        if($target.StartsWith($base,[StringComparison]::OrdinalIgnoreCase) -and (Test-Path -LiteralPath $target -PathType Container)){Start-Process explorer.exe -ArgumentList ('"'+$target+'"')}
    }.GetNewClosure())
    $cancel.Add_Click({if(!$r.Worker -and $r.Job -and $r.Job.state -in @('pending','running')){$r.Worker=[PowerShell]::Create();[void]$r.Worker.AddScript($invokeAPI.ToString()).AddArgument($provisionPath).AddArgument('cancel').AddArgument(@{id=$r.Job.id});$r.Pending=$r.Worker.BeginInvoke();$SetupState.RecoveryWorker=$true}}.GetNewClosure())
    $timer=New-Object Windows.Forms.Timer;$timer.Interval=200
    $timer.Add_Tick({
        if($r.Worker -and $r.Pending.IsCompleted){
            try{
                $output=$r.Worker.EndInvoke($r.Pending)
                if($r.Worker.Streams.Error.Count -gt 0){throw $r.Worker.Streams.Error[0].Exception}
                $r.Job=([string]$output[0] | ConvertFrom-Json)
                $status.ScrollBars='None';$status.ForeColor=[Drawing.ColorTranslator]::FromHtml('#334155')
                $SetupState.ConnectionLabel.Text='Connected';$SetupState.ConnectionLabel.ForeColor=[Drawing.ColorTranslator]::FromHtml('#86EFAC')
                $activity.Text=if($r.Job.state -eq 'pending'){'Waiting for the device'}elseif($r.Job.state -eq 'running'){switch($r.Operation){'backup'{'Backup in progress'} 'restore'{'Restoring files'} default{'Loading saved backups'}}}else{'Ready'}
                $isRestore=$r.Operation -eq 'restore'
                $showProgress=$r.Operation -in @('backup','restore') -and $r.Job.state -in @('pending','running')
                $backupProgress.Visible=$showProgress;$progressText.Visible=$showProgress
                if($isRestore){
                    $size=& $readSize $r.Job.id
                    $total=if($null -ne $size){$size.total}elseif($r.Request.paths){$r.SelectedBytes}else{$r.SnapshotBytes}
                    $backupProgress.AccessibleName='Restore progress'
                    $progressText.AccessibleName='Restore size'
                    if($showProgress){
                        if($size -and $size.total -gt 0){
                            $backupProgress.Style='Blocks'
                            $backupProgress.Value=[Math]::Min(1000,[int](1000.0*$size.restored/$size.total))
                            $progressText.Text=(& $formatBytes $size.restored)+' of '+(& $formatBytes $size.total)+' restored'
                            if($size.restored -eq $size.total){$progressText.Text+='  |  Verifying...'}
                        }else{
                            $backupProgress.Style='Marquee'
                            $progressText.Text=if($null -ne $total){'Restore size: '+(& $formatBytes $total)}else{'Calculating restore size...'}
                        }
                    }elseif($r.Job.state -eq 'success' -and $null -ne $total){
                        $progressText.Text=if($size -and $size.restored -eq $size.total){'Restored: '+(& $formatBytes $size.restored)}else{'Restore size: '+(& $formatBytes $total)}
                        $progressText.Visible=$true
                    }
                }elseif($showProgress){
                    $backupProgress.AccessibleName='Backup progress'
                    $progressText.AccessibleName='Backup progress details'
                    $p=$r.Job.progress
                    if($p -and $p.totalBytes -gt 0){
                        $backupProgress.Style='Blocks';$backupProgress.Value=[Math]::Min(999,[int]($p.percentDone*1000))
                        $progressText.Text=if($p.percentDone -ge 1){'Finalizing backup...'}else{'{0:P1}   |   {1} of {2}   |   {3:N0} files' -f ([Math]::Min(0.999,[double]$p.percentDone)),(& $formatBytes $p.bytesDone),(& $formatBytes $p.totalBytes),$p.filesDone}
                        if(([datetime]::UtcNow-([datetime]$p.updatedAt).ToUniversalTime()).TotalSeconds -gt 20){$progressText.Text+=' - progress updates delayed'}elseif($p.secondsRemaining -gt 0){
                            $remaining=if($p.secondsRemaining -lt 60){"$($p.secondsRemaining) sec"}else{"$([Math]::Ceiling($p.secondsRemaining / 60)) min"}
                            $progressText.Text+="   |   About $remaining left"
                        }
                    }else{$backupProgress.Style='Marquee';$progressText.Text='Waiting for measured progress. No percentage has been reported.'}
                }
                $status.Text=if($r.Job.state -eq 'pending'){'The request is queued. Check Managed Clients for activity.'}
                    elseif($r.Operation -eq 'backup'){'Keep this device on until the backup finishes.'}
                    elseif($r.Operation -eq 'restore'){'Restoring to a new folder. Your original files are unchanged.'}
                    else{'Retrieving the saved data from your repository...'}
                if($r.Job.cancelRequested){$status.Text='Cancellation requested; waiting for the agent to stop.'}
                if($r.Job.state -eq 'canceled'){
                    $status.Text='Operation canceled. Original files are preserved.'
                    $empty.Text='Refresh snapshots to browse saved files.'
                }
                if($r.Job.state -eq 'failed'){
                    if($isRestore){
                        $log=Join-Path $env:ProgramData 'FortressBackup\last-restore-error.log'
                        if($r.Job.message -match '^Files copied, verification skipped\. (Windows could not set creation times for [1-9][0-9]* items?\.)$'){
                            $activity.Text='Files copied, verification skipped'
                            $status.ForeColor=[Drawing.ColorTranslator]::FromHtml('#92400E');$status.ScrollBars='Vertical'
                            $status.Text=$Matches[1]+" Check files before using them. See $log"
                            if($size -and $size.total -gt 0 -and $size.restored -eq $size.total){
                                $progressText.Text='Copied: '+(& $formatBytes $size.restored)+' (unverified)'
                                $progressText.Visible=$true
                            }
                            $jobId=[guid]::Empty
                            if([guid]::TryParseExact([string]$r.Job.id,'D',[ref]$jobId)){
                                $target=Join-Path $env:ProgramData ('FortressBackup\restores\'+$jobId)
                                if(Test-Path -LiteralPath $target -PathType Container){$r.RestorePath=$target}
                            }
                            return
                        }
                        if((Get-Content -LiteralPath $log -TotalCount 1 -ErrorAction SilentlyContinue) -eq ('Restore job '+$r.Job.id)){
                            throw "Restore failed. Files may be incomplete. See $log for details."
                        }
                    }
                    throw [string]$r.Job.message
                }
                if($r.Job.state -eq 'success'){
                    $activity.Text='Ready';$data=$r.Job.result
                    if($r.Operation -eq 'snapshots'){
                        if(!$data -or !$data.PSObject.Properties['snapshots']){throw 'Update the app, then Save and connect to enable browsing.'}
                        $sizes=& $readSize $r.Job.id
                        foreach($s in @($data.snapshots)){
                            $bytes=$null
                            if($sizes -and $sizes.snapshots){$bytes=$sizes.snapshots.($s.id)}
                            $label=([datetime]$s.time).ToLocalTime().ToString('f')+'   |   '+$s.hostname+'   |   '+$s.id.Substring(0,8)
                            if($null -ne $bytes){$label=(& $formatBytes $bytes)+'   |   '+$label}
                            [void]$versions.Items.Add([pscustomobject]@{Id=$s.id;Label=$label;Bytes=$bytes})
                        }
                        $r.Offset=$versions.Items.Count;$r.More=[bool]$data.hasMore
                        $empty.Text=if(!$versions.Items.Count){"No saved backups yet`n`nUse Backup now to create your first saved version."}else{"Choose a saved version`n`nThen browse folders or restore the entire backup."}
                        $status.Text=if(!$versions.Items.Count){'No snapshots found in the selected scope. Use Backup now to create the first saved version.'}else{[string]$versions.Items.Count+' snapshots loaded. Choose a saved version to browse files.'}
                    }elseif($r.Operation -eq 'files'){
                        $entries.BeginUpdate()
                        try{
                            foreach($entry in @($data.entries)){
                                $item=New-Object Windows.Forms.ListViewItem
                                $item.Text=[string]$entry.name;$item.Tag=$entry
                                $kind=switch($entry.type){'dir'{'Folder'} 'symlink'{'Link'} default{'File'}}
                                $size=if($entry.type -eq 'file' -and $null -ne $entry.size){& $formatBytes $entry.size}else{''}
                                [void]$item.SubItems.Add($kind)
                                [void]$item.SubItems.Add($size)
                                $item.Checked=$r.Selected.ContainsKey([string]$entry.path)
                                [void]$entries.Items.Add($item)
                            }
                        }finally{$entries.EndUpdate()}
                        $r.Offset=$entries.Items.Count;$r.More=[bool]$data.hasMore
                        $empty.Text="This folder is empty`n`nUse Up one folder to keep browsing."
                        $activity.Text='Browse files'
                        $status.Text='Enter opens a folder. Backspace goes up. Checking a folder includes its contents.'
                    }elseif($r.Operation -eq 'restore'){
                        $r.RestorePath=[string]$data.restorePath
                        $activity.Text='Restore finished'
                        $status.ScrollBars='Vertical';$status.Text='Restored to: '+$r.RestorePath
                    }elseif($r.Operation -eq 'backup'){
                        $activity.Text='Backup saved'
                        $empty.Text='Refresh snapshots to view the new saved version.'
                        $status.Text='Backup saved. Refresh snapshots to view the new saved version.'
                    }
                }
            }catch{
                $backupProgress.Visible=$false;$progressText.Visible=$false
                $activity.Text='Could not finish';$status.ScrollBars='Vertical';$status.ForeColor=[Drawing.ColorTranslator]::FromHtml('#B42318')
                $status.Text=(& $errorMessage $_)
                $empty.Text="No files loaded`n`nCheck the message below, then refresh snapshots."
            }
            finally{
                $r.Worker.Dispose();$r.Worker=$null;$r.Pending=$null;$SetupState.RecoveryWorker=$false
                $r.NextPoll=[datetime]::UtcNow.AddSeconds(2)
                & $setEnabled (!$r.Job -or $r.Job.state -notin @('pending','running'))
                if($r.Job -and $r.Operation -in @('snapshots','files') -and $r.Job.state -eq 'success'){$scroll.AutoScrollPosition=[Drawing.Point]::Empty}
            }
        }
        if(!$r.Worker -and $r.Job -and $r.Job.state -in @('pending','running') -and [datetime]::UtcNow -ge $r.NextPoll){
            $r.Worker=[PowerShell]::Create()
            [void]$r.Worker.AddScript($invokeAPI.ToString()).AddArgument($provisionPath).AddArgument('result').AddArgument(@{id=$r.Job.id})
            $r.Pending=$r.Worker.BeginInvoke();$SetupState.RecoveryWorker=$true
        }
    }.GetNewClosure())
    $Form.Add_FormClosed({$timer.Stop();$timer.Dispose();if($r.Worker){$r.Worker.Dispose()}}.GetNewClosure())
    & $setEnabled $true
    $timer.Start()
    return $panel
}
