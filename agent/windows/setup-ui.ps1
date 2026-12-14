#requires -Version 5.1
Add-Type -AssemblyName System.Windows.Forms
Add-Type -AssemblyName System.Drawing
if(!('FortressWindowsShell' -as [type])){
    Add-Type -TypeDefinition @'
using System.Runtime.InteropServices;
public static class FortressWindowsShell {
    [DllImport("shell32.dll", CharSet=CharSet.Unicode)]
    public static extern int SetCurrentProcessExplicitAppUserModelID(string appId);
}
'@
}
[void][FortressWindowsShell]::SetCurrentProcessExplicitAppUserModelID('InSelfControll.FortressBackup')

# Network and SYSTEM verification run away from the UI thread. Secrets stay in
# memory and protected files, never command-line arguments or the status display.
function Start-SetupOperation($State,[scriptblock]$Work,[object[]]$Arguments){
    $worker=[PowerShell]::Create()
    try {
        [void]$worker.AddScript($Work.ToString())
        foreach($argument in $Arguments){[void]$worker.AddArgument($argument)}
        $State.Worker=$worker
        $State.Pending=$worker.BeginInvoke()
    }catch{$worker.Dispose();$State.Worker=$null;throw}
}

. (Join-Path $PSScriptRoot 'recovery-ui.ps1')

# Native layout and styles are shared by settings and recovery. No extra runtime.
function New-FortressControl($Parent,[string]$Type,[string]$Name,[string]$Text=''){
    $c=New-Object ('Windows.Forms.'+$Type)
    $c.Name=$Name;$c.Text=$Text;$c.Dock='Top'
    $c.Margin=New-Object Windows.Forms.Padding(0,0,0,8)
    $c.ForeColor=[Drawing.ColorTranslator]::FromHtml('#1E293B')
    if($c -is [Windows.Forms.Label]){$c.AutoSize=$true;$c.UseCompatibleTextRendering=$false;$c.UseMnemonic=$false}
    if($c -is [Windows.Forms.TextBox]){$c.BorderStyle='FixedSingle';$c.BackColor=[Drawing.Color]::White;$c.MinimumSize=New-Object Drawing.Size(0,30)}
    if($Parent){[void]$Parent.Controls.Add($c)}
    return $c
}
function New-FortressTable($Parent,[string]$Name,[int]$Columns=1){
    $table=New-FortressControl $Parent TableLayoutPanel $Name
    $table.AutoSize=$true;$table.AutoSizeMode='GrowAndShrink';$table.ColumnCount=$Columns
    $table.Margin=New-Object Windows.Forms.Padding(0)
    for($i=0;$i -lt $Columns;$i++){[void]$table.ColumnStyles.Add((New-Object Windows.Forms.ColumnStyle([Windows.Forms.SizeType]::Percent,(100/$Columns))))}
    return $table
}
# Windows supplies these symbols. Keep the text label on every action.
function Set-FortressSymbol($Button,[int]$Code){
    $font=New-Object Drawing.Font('Segoe MDL2 Assets',16,[Drawing.GraphicsUnit]::Pixel)
    if($font.Name -ne 'Segoe MDL2 Assets'){$font.Dispose();return}
    $icon=New-Object Drawing.Bitmap(24,20)
    $g=[Drawing.Graphics]::FromImage($icon)
    try{
        $g.TextRenderingHint='AntiAliasGridFit'
        $brush=if($Button.ForeColor.ToArgb() -eq [Drawing.Color]::White.ToArgb()){[Drawing.Brushes]::White}else{[Drawing.Brushes]::SlateBlue}
        $g.DrawString([string][char]$Code,$font,$brush,0,1)
    }finally{$g.Dispose();$font.Dispose()}
    $Button.Image=$icon;$Button.TextImageRelation='ImageBeforeText'
    $Button.Add_Disposed({$icon.Dispose()}.GetNewClosure())
}
function New-FortressButton($Parent,[string]$Name,[string]$Text,[string]$Role='secondary'){
    $b=New-FortressControl $Parent Button $Name $Text
    $b.UseMnemonic=$false;$b.AutoSize=$true;$b.AutoSizeMode='GrowAndShrink';$b.Dock='None'
    $b.MinimumSize=New-Object Drawing.Size(0,36)
    $b.Padding=New-Object Windows.Forms.Padding(12,4,12,4)
    $b.Margin=New-Object Windows.Forms.Padding(0,0,8,0)
    $b.FlatStyle='Flat';$b.FlatAppearance.BorderSize=1;$b.UseVisualStyleBackColor=$false;$b.Cursor='Hand'
    if($Role -eq 'nav'){
        $b.MinimumSize=New-Object Drawing.Size(0,44);$b.ImageAlign='MiddleLeft'
        $b.Dock='Fill';$b.TextAlign='MiddleLeft';$b.Margin=New-Object Windows.Forms.Padding(0,0,0,6)
        $b.FlatAppearance.BorderSize=0;$b.ForeColor=[Drawing.Color]::White
        $b.BackColor=[Drawing.ColorTranslator]::FromHtml('#101A32')
        $b.FlatAppearance.MouseOverBackColor=[Drawing.ColorTranslator]::FromHtml('#344366')
        return $b
    }
    $b.Tag=$Role
    $apply={
        $primary=$b.Tag -eq 'primary'
        $background=if(!$b.Enabled){'#E9EDF4'}elseif($primary){'#4F46E5'}else{'#FFFFFF'}
        $b.BackColor=[Drawing.ColorTranslator]::FromHtml($background)
        $b.ForeColor=[Drawing.ColorTranslator]::FromHtml($(if($primary){'#FFFFFF'}else{'#334155'}))
        $b.FlatAppearance.BorderColor=[Drawing.ColorTranslator]::FromHtml($(if($primary){$background}else{'#CBD5E1'}))
        $b.FlatAppearance.MouseOverBackColor=[Drawing.ColorTranslator]::FromHtml($(if($primary){'#4338CA'}else{'#EEF2FF'}))
    }.GetNewClosure()
    & $apply;$b.Add_EnabledChanged($apply);$b.Add_TextChanged($apply)
    return $b
}
function New-FortressFlow($Parent,[string]$Name){
    $flow=New-FortressControl $Parent FlowLayoutPanel $Name
    $flow.AutoSize=$true;$flow.AutoSizeMode='GrowAndShrink';$flow.WrapContents=$false
    $flow.Margin=New-Object Windows.Forms.Padding(0,0,0,12)
    return $flow
}
function New-FortressCard($Parent,[string]$Name){
    $card=New-FortressTable $Parent $Name
    $card.BackColor=[Drawing.Color]::White;$card.Padding=New-Object Windows.Forms.Padding(20,16,20,16)
    $card.Margin=New-Object Windows.Forms.Padding(0,0,0,16)
    return $card
}
function Get-FortressErrorMessage($Record){
    $errorDetail=$Record.Exception
    while($errorDetail.InnerException){$errorDetail=$errorDetail.InnerException}
    $message=([string]$errorDetail.Message -replace '[\x00-\x08\x0b\x0c\x0e-\x1f\x7f]',' ').Trim()
    if(!$message){return 'The operation could not finish. Check your connection and try again.'}
    return $message.Substring(0,[Math]::Min(1600,$message.Length))
}

function Get-FortressVersion([string]$Path){
    try{
        $version=[Diagnostics.FileVersionInfo]::GetVersionInfo($Path).ProductVersion
        if($version){return "v$version"}
    }catch [IO.FileNotFoundException]{return 'not installed'}
    catch{}
    return 'unknown'
}

function New-SetupWindow([string]$SetupRoot,[bool]$AutoConnect=$true){
    # PS 5.1 event closures do not retain script-scoped function lookup.
    $startOperation=${function:Start-SetupOperation}
    [Windows.Forms.Application]::EnableVisualStyles()
    $form=New-Object Windows.Forms.Form
    $iconPath=Join-Path $SetupRoot 'fortress.ico'
    if(!(Test-Path -LiteralPath $iconPath)){$iconPath=Join-Path $SetupRoot 'assets\fortress.ico'}
    $form.Icon=New-Object Drawing.Icon($iconPath)
    $form.Text='Fortress Backup'
    $form.ClientSize=New-Object Drawing.Size(1120,800)
    $form.MinimumSize=New-Object Drawing.Size(860,620)
    $form.StartPosition='CenterScreen';$form.FormBorderStyle='Sizable';$form.MaximizeBox=$true
    $form.AutoScaleMode='Dpi';$form.AutoScaleDimensions=New-Object Drawing.SizeF(96,96)
    $form.Font=New-Object Drawing.Font('Segoe UI',10)
    $form.BackColor=[Drawing.ColorTranslator]::FromHtml('#F3F5FA')
    $state=@{Worker=$null;Pending=$null;Stage='';Profile=$null;Controller='';Id='';Token=''}
    $form.Tag=$state
    $errorMessage=${function:Get-FortressErrorMessage}
    $shell=New-FortressTable $form shell 2
    $shell.Dock='Fill';$shell.AutoSize=$false
    $shell.ColumnStyles[0].SizeType='Absolute';$shell.ColumnStyles[0].Width=224
    $shell.ColumnStyles[1].SizeType='Percent';$shell.ColumnStyles[1].Width=100
    [void]$shell.RowStyles.Add((New-Object Windows.Forms.RowStyle([Windows.Forms.SizeType]::Percent,100)))
    $sidebar=New-FortressTable $null sidebar
    $sidebar.Dock='Fill';$sidebar.AutoSize=$false;$sidebar.Padding=New-Object Windows.Forms.Padding(16,24,16,16)
    $sidebar.BackColor=[Drawing.ColorTranslator]::FromHtml('#101A32')
    $shell.Controls.Add($sidebar,0,0)
    foreach($style in @('AutoSize','AutoSize','AutoSize','Percent','AutoSize','AutoSize','AutoSize')){
        [void]$sidebar.RowStyles.Add((New-Object Windows.Forms.RowStyle([Windows.Forms.SizeType]$style,100)))
    }
    $brand=New-FortressTable $null brand 2
    $brand.ColumnStyles[0].SizeType='AutoSize';$brand.Margin=New-Object Windows.Forms.Padding(0,0,0,32)
    $sidebar.Controls.Add($brand,0,0)
    $shield=New-FortressControl $null PictureBox shield
    $shield.Dock='None';$shield.Size=New-Object Drawing.Size(34,34);$shield.SizeMode='Zoom'
    # Use the Windows-decoded icon. .NET Framework can misread PNG frames in an ICO.
    $logo=[Drawing.Icon]::FromHandle($form.Icon.Handle).ToBitmap()
    $shield.Image=$logo;$shield.Margin=New-Object Windows.Forms.Padding(0,0,8,0)
    $shield.Add_Disposed({$logo.Dispose()}.GetNewClosure())
    $brand.Controls.Add($shield,0,0)
    $title=New-FortressControl $null Label brandTitle 'Fortress Backup'
    $title.ForeColor=[Drawing.Color]::White;$title.Font=New-Object Drawing.Font('Segoe UI',13,[Drawing.FontStyle]::Bold)
    $title.Anchor='Left';$title.Margin=New-Object Windows.Forms.Padding(0);$brand.Controls.Add($title,1,0)
    $settingsButton=New-FortressButton $null deviceSettings 'Device settings' nav
    Set-FortressSymbol $settingsButton 0xE713
    $sidebar.Controls.Add($settingsButton,0,1)
    $recoveryButton=New-FortressButton $null backups 'Snapshots' nav
    Set-FortressSymbol $recoveryButton 0xE81C
    $sidebar.Controls.Add($recoveryButton,0,2)
    $device=New-FortressTable $null device
    $device.BackColor=[Drawing.ColorTranslator]::FromHtml('#1E2C49');$device.Padding=New-Object Windows.Forms.Padding(12)
    $sidebar.Controls.Add($device,0,4)
    $machine=New-FortressControl $null Label machine ([Environment]::MachineName)
    $machine.ForeColor=[Drawing.Color]::White;$machine.Font=New-Object Drawing.Font('Segoe UI',10,[Drawing.FontStyle]::Bold)
    $device.Controls.Add($machine,0,0)
    $connectionState=New-FortressControl $null Label connectionState 'Not connected'
    $connectionState.ForeColor=[Drawing.ColorTranslator]::FromHtml('#C7D2FE');$connectionState.Margin=New-Object Windows.Forms.Padding(0)
    $device.Controls.Add($connectionState,0,1);$state.ConnectionLabel=$connectionState
    # The scheduled task uses the protected ProgramData copy, which can lag behind the app.
    $appVersion=New-FortressControl $null Label appVersion ('App '+(Get-FortressVersion (Join-Path $SetupRoot 'FortressBackup.exe')))
    $agentVersion=New-FortressControl $null Label agentVersion
    $getVersion=${function:Get-FortressVersion}
    $refreshAgentVersion={
        $agentVersion.Text='Agent '+(& $getVersion (Join-Path $env:ProgramData 'FortressBackup\fortress-agent.exe'))
    }.GetNewClosure()
    & $refreshAgentVersion
    foreach($label in @($appVersion,$agentVersion)){
        $label.Font=New-Object Drawing.Font('Segoe UI',9)
        $label.ForeColor=[Drawing.ColorTranslator]::FromHtml('#C7D2FE')
        $label.Margin=New-Object Windows.Forms.Padding(0,4,0,0)
    }
    $device.Controls.Add($appVersion,0,2)
    $device.Controls.Add($agentVersion,0,3)
    $hint=New-FortressControl $null Label backgroundHint 'Closing this window keeps scheduled backups running.'
    $hint.ForeColor=[Drawing.ColorTranslator]::FromHtml('#B8C5DE');$hint.Margin=New-Object Windows.Forms.Padding(4,16,4,16);$sidebar.Controls.Add($hint,0,5)
    $close=New-FortressButton $null close 'Close app' nav
    Set-FortressSymbol $close 0xE8BB
    $sidebar.Controls.Add($close,0,6)
    $main=New-FortressTable $null main
    $main.Dock='Fill';$main.AutoSize=$false;$main.Padding=New-Object Windows.Forms.Padding(28,24,28,24);$shell.Controls.Add($main,1,0)
    [void]$main.RowStyles.Add((New-Object Windows.Forms.RowStyle([Windows.Forms.SizeType]::AutoSize)))
    [void]$main.RowStyles.Add((New-Object Windows.Forms.RowStyle([Windows.Forms.SizeType]::Percent,100)))
    $header=New-FortressTable $null pageHeader 2
    $header.ColumnStyles[1].SizeType='AutoSize';$header.Margin=New-Object Windows.Forms.Padding(0,0,0,12)
    $main.Controls.Add($header,0,0)
    $titles=New-FortressTable $null pageTitles
    $heading=New-FortressControl $null Label heading
    $heading.Font=New-Object Drawing.Font('Segoe UI',22,[Drawing.FontStyle]::Bold);$heading.Margin=New-Object Windows.Forms.Padding(0,0,0,6)
    $titles.Controls.Add($heading,0,0)
    $intro=New-FortressControl $null Label intro
    $intro.ForeColor=[Drawing.ColorTranslator]::FromHtml('#526481');$titles.Controls.Add($intro,0,1);$header.Controls.Add($titles,0,0)
    $backupButton=New-FortressButton $null backupNow 'Backup now' primary
    Set-FortressSymbol $backupButton 0xE898
    $backupButton.Anchor='Top,Right';$backupButton.Margin=New-Object Windows.Forms.Padding(16,4,0,0);$header.Controls.Add($backupButton,1,0)
    $content=New-FortressControl $null Panel content
    $content.Dock='Fill';$content.Margin=New-Object Windows.Forms.Padding(0);$main.Controls.Add($content,0,1)
    $settings=New-FortressControl $content Panel settings
    $settings.Dock='Fill';$settings.Margin=New-Object Windows.Forms.Padding(0)
    $settingsScroll=New-FortressControl $settings Panel settingsScroll
    $settingsScroll.Dock='Fill';$settingsScroll.AutoScroll=$true;$settingsScroll.Margin=New-Object Windows.Forms.Padding(0)
    $settingsLayout=New-FortressTable $settingsScroll settingsLayout
    $connectionCard=New-FortressCard $null connectionCard
    $connectionCard.BackColor=[Drawing.ColorTranslator]::FromHtml('#E9EDFF')
    $settingsLayout.Controls.Add($connectionCard,0,0)
    $connectionHeader=New-FortressTable $null connectionHeader 2
    $connectionHeader.ColumnStyles[1].SizeType='AutoSize';$connectionCard.Controls.Add($connectionHeader,0,0)
    $connectionTitle=New-FortressControl $null Label connectionTitle 'Backup destination'
    $connectionTitle.ForeColor=[Drawing.ColorTranslator]::FromHtml('#3730A3');$connectionTitle.Font=New-Object Drawing.Font('Segoe UI',12,[Drawing.FontStyle]::Bold);$connectionHeader.Controls.Add($connectionTitle,0,0)
    $editConnection=New-FortressControl $null LinkLabel editConnection 'Edit connection'
    $editConnection.AutoSize=$true;$editConnection.Dock='None';$editConnection.LinkColor=[Drawing.ColorTranslator]::FromHtml('#4F46E5');$editConnection.Visible=$false;$connectionHeader.Controls.Add($editConnection,1,0)
    $connectionHelp=New-FortressControl $null Label connectionHelp 'Enter the details from Managed Clients to load your backup destination.'
    $connectionHelp.ForeColor=[Drawing.ColorTranslator]::FromHtml('#526481');$connectionHelp.Margin=New-Object Windows.Forms.Padding(0,0,0,16);$connectionCard.Controls.Add($connectionHelp,0,1)
    $controllerLabel=New-FortressControl $null Label controllerLabel 'Controller HTTPS address';$connectionCard.Controls.Add($controllerLabel,0,2)
    $controller=New-FortressControl $null TextBox controller;$controller.AccessibleName='Controller HTTPS address';$connectionCard.Controls.Add($controller,0,3)
    $credentials=New-FortressTable $null credentials 2
    $credentials.Margin=New-Object Windows.Forms.Padding(0,4,0,8);$connectionCard.Controls.Add($credentials,0,4)
    $idLabel=New-FortressControl $null Label idLabel 'Enrollment client ID';$credentials.Controls.Add($idLabel,0,0)
    $tokenLabel=New-FortressControl $null Label tokenLabel 'Enrollment token';$credentials.Controls.Add($tokenLabel,1,0)
    $id=New-FortressControl $null TextBox clientId;$id.AccessibleName='Enrollment client ID';$id.Margin=New-Object Windows.Forms.Padding(0,0,12,0);$credentials.Controls.Add($id,0,1)
    $token=New-FortressControl $null TextBox token;$token.AccessibleName='Enrollment token';$token.UseSystemPasswordChar=$true;$credentials.Controls.Add($token,1,1)
    $connectionActions=New-FortressTable $null connectionActions 2
    $connectionActions.ColumnStyles[1].SizeType='AutoSize';$connectionActions.Margin=New-Object Windows.Forms.Padding(0,8,0,0)
    $repository=New-FortressControl $null Label repository 'Your controller assigns the storage location.'
    $repository.ForeColor=[Drawing.ColorTranslator]::FromHtml('#334155');$repository.Anchor='Left,Right';$repository.Margin=New-Object Windows.Forms.Padding(0,0,12,0);$connectionActions.Controls.Add($repository,0,0)
    $connect=New-FortressButton $null connect 'Connect' primary;$connect.Margin=New-Object Windows.Forms.Padding(0);$connectionActions.Controls.Add($connect,1,0);$connectionCard.Controls.Add($connectionActions,0,5)
    $folderCard=New-FortressCard $null folderCard;$settingsLayout.Controls.Add($folderCard,0,1)
    $folderHeader=New-FortressTable $null folderHeader 2;$folderHeader.ColumnStyles[1].SizeType='AutoSize'
    $folderLabel=New-FortressControl $null Label folderLabel 'Backup folders';$folderLabel.Font=New-Object Drawing.Font('Segoe UI',12,[Drawing.FontStyle]::Bold);$folderLabel.Anchor='Left,Right';$folderHeader.Controls.Add($folderLabel,0,0)
    $folderActions=New-FortressFlow $null folderActions;$folderActions.Margin=New-Object Windows.Forms.Padding(0);$folderHeader.Controls.Add($folderActions,1,0)
    $add=New-FortressButton $folderActions addFolder 'Add folder'
    Set-FortressSymbol $add 0xE710
    $remove=New-FortressButton $folderActions removeFolder 'Remove';$remove.Margin=New-Object Windows.Forms.Padding(0)
    $folderCard.Controls.Add($folderHeader,0,0)
    $folderHint=New-FortressControl $null Label folderHint
    $folderHint.ForeColor=[Drawing.ColorTranslator]::FromHtml('#475569');$folderHint.Margin=New-Object Windows.Forms.Padding(0,8,0,0)
    $folderCard.Controls.Add($folderHint,0,1)
    $folders=New-FortressControl $null ListBox folders
    $folders.Height=144;$folders.IntegralHeight=$false;$folders.HorizontalScrollbar=$true;$folders.BorderStyle='None'
    $folders.BackColor=[Drawing.ColorTranslator]::FromHtml('#F5F7FC');$folders.AccessibleName='Backup folders'
    $folders.DrawMode='OwnerDrawFixed';$folders.ItemHeight=36
    $folderFont=New-Object Drawing.Font('Segoe MDL2 Assets',12)
    $folders.Add_Disposed({$folderFont.Dispose()}.GetNewClosure())
    $folders.Add_DrawItem({param($sender,$event)
        if($event.Index -lt 0){return}
        $event.DrawBackground()
        $bounds=$event.Bounds
        $flags=[Windows.Forms.TextFormatFlags]::VerticalCenter -bor [Windows.Forms.TextFormatFlags]::SingleLine -bor [Windows.Forms.TextFormatFlags]::NoPrefix
        if($folderFont.Name -eq 'Segoe MDL2 Assets'){
            $iconBounds=New-Object Drawing.Rectangle(($bounds.X+8),$bounds.Y,30,$bounds.Height)
            $color=if($event.State -band [Windows.Forms.DrawItemState]::Selected){$event.ForeColor}else{[Drawing.Color]::SlateBlue}
            [Windows.Forms.TextRenderer]::DrawText($event.Graphics,[string][char]0xE8B7,$folderFont,$iconBounds,$color,$flags)
        }
        $bounds.X+=38;$bounds.Width=[Math]::Max($bounds.Width,$sender.HorizontalExtent)
        [Windows.Forms.TextRenderer]::DrawText($event.Graphics,[string]$sender.Items[$event.Index],$event.Font,$bounds,$event.ForeColor,$flags)
        $event.DrawFocusRectangle()
    }.GetNewClosure())
    $folders.Margin=New-Object Windows.Forms.Padding(0,12,0,0);$folderCard.Controls.Add($folders,0,2)
    $undo=New-FortressButton $null undoFolders 'Undo folder changes'
    Set-FortressSymbol $undo 0xE7A7
    $undo.Margin=New-Object Windows.Forms.Padding(0,10,0,0);$folderCard.Controls.Add($undo,0,3)
    $setupFooter=New-FortressCard $settings setupFooter;$setupFooter.Dock='Bottom';$setupFooter.Padding=New-Object Windows.Forms.Padding(16)
    $progress=New-FortressControl $null ProgressBar progress;$progress.Height=6;$progress.Visible=$false;$setupFooter.Controls.Add($progress,0,0)
    $status=New-FortressControl $null TextBox status 'Connect first, then add at least one folder and save your settings.'
    $status.Multiline=$true;$status.ReadOnly=$true;$status.BorderStyle='None';$status.BackColor=[Drawing.Color]::White;$status.Height=48;$status.TabStop=$false;$status.AccessibleName='Setup status'
    $saveActions=New-FortressTable $null saveActions 2;$saveActions.ColumnStyles[1].SizeType='AutoSize';$setupFooter.Controls.Add($saveActions,0,1)
    $status.Anchor='Left,Right';$status.Margin=New-Object Windows.Forms.Padding(0);$saveActions.Controls.Add($status,0,0)
    $install=New-FortressButton $null install 'Save and connect' primary;$install.Anchor='Right';$install.Margin=New-Object Windows.Forms.Padding(12,0,0,0);$saveActions.Controls.Add($install,1,0)
    $install.Enabled=$false;$add.Enabled=$false;$remove.Enabled=$false
    $updateFolders={param([bool]$edited=$false)
        $count=$folders.Items.Count
        $extent=0
        foreach($path in $folders.Items){
            $extent=[Math]::Max($extent,[Windows.Forms.TextRenderer]::MeasureText([string]$path,$folders.Font).Width+52)
        }
        $folders.HorizontalExtent=$extent
        $state.FoldersChanged=($folders.Items -join [char]0) -cne ($state.SavedFolders -join [char]0)
        $undo.Visible=$state.FoldersChanged;$undo.Enabled=!$state.Worker
        $folders.Visible=$count -gt 0
        $folderLabel.Text=if($count){"Backup folders ($count)"}else{'Backup folders'}
        $folderHint.Text=if($count){'Removing a folder from this list leaves its files on this device.'}
            elseif($state.Profile){'No folders selected. Click Add folder to choose your first folder.'}
            else{'Connect to your controller to start adding folders.'}
        $install.Enabled=!!$state.Profile -and $count -gt 0 -and !$state.Worker
        if($edited -and $state.RecoveryRefresh){ & $state.RecoveryRefresh $true }
        if($edited -and $state.Profile){
            $status.ForeColor=[Drawing.ColorTranslator]::FromHtml('#334155');$status.ScrollBars='None'
            $status.Text=if(!$count){'Choose a folder before saving.'}
                elseif($state.FoldersChanged){'Save your folder changes before starting a backup.'}
                elseif($state.ConnectionChanged){'Save your connection changes before starting a backup.'}
                else{'Your saved folder list is restored.'}
        }
    }.GetNewClosure()
    $undo.Add_Click({
        if($state.Worker){return}
        $folders.Items.Clear()
        foreach($path in $state.SavedFolders){[void]$folders.Items.Add($path)}
        & $updateFolders $true
    }.GetNewClosure())
    $form.AcceptButton=$connect;$form.CancelButton=$close
    $connectionFields=@($connectionHelp,$controllerLabel,$controller,$credentials)
    $setConnectionEditing={param([bool]$editing)
        foreach($field in $connectionFields){$field.Visible=$editing}
        $editConnection.Text=if($editing){'Hide details'}else{'Edit connection'}
    }.GetNewClosure()
    $editConnection.Add_Click({ & $setConnectionEditing (!$controller.Visible) }.GetNewClosure())
    $existingPath=Join-Path $env:ProgramData 'FortressBackup\agent.json'
    $saved=@{Config=$null}
    $changed={
        if($state.Worker){return}
        $state.ConnectionChanged=$true
        $backupButton.Enabled=$false
        if($state.Profile -and !$state.Worker){
            $state.Profile=$null;$state.Token='';$connect.Tag='primary';$connect.Text='Connect';$connectionState.Text='Connection changed'
            & $updateFolders;$add.Enabled=$false
            $connectionState.ForeColor=[Drawing.ColorTranslator]::FromHtml('#FCD34D')
            $form.AcceptButton=$connect
            & $setConnectionEditing $true
            $repository.Text='Click Connect to check the new details.'
            $status.Text='Connection details changed. Reconnect before saving.'
        }
    }.GetNewClosure()
    $close.Add_Click({$form.Close()}.GetNewClosure())
    $form.Add_FormClosing({param($sender,$event) if($state.Worker -or $state.RecoveryWorker){$event.Cancel=$true}}.GetNewClosure())
    $connect.Add_Click({
        $address=$controller.Text.Trim().TrimEnd('/')
        $uri=$null;$parsedId=[guid]::Empty
        $status.ForeColor=[Drawing.ColorTranslator]::FromHtml('#B42318')
        if(![uri]::TryCreate($address,[UriKind]::Absolute,[ref]$uri) -or $uri.Scheme -ne 'https' -or $uri.UserInfo -or $uri.AbsolutePath -ne '/' -or $uri.Query -or $uri.Fragment){$status.Text='Enter a trusted HTTPS controller address.';$controller.Select();return}
        if(![guid]::TryParse($id.Text.Trim(),[ref]$parsedId)){$status.Text='Enter the enrollment client ID from Managed Clients.';$id.Select();return}
        $secret=$token.Text
        if(!$secret -and $saved.Config -and $address -ceq $saved.Config.controllerUrl.TrimEnd('/') -and $id.Text.Trim() -ceq $saved.Config.agentId){
            try{. (Join-Path $SetupRoot 'provision.ps1');$secret=Read-FortressToken $saved.Config}catch{$status.Text='Cannot unlock the saved token. Enter a new enrollment token.';return}
        }
        if($secret -notmatch '^[A-Za-z0-9_-]{32,256}$'){$status.Text='Enter the enrollment token from Managed Clients.';$token.Select();return}
        $state.Controller=$address;$state.Id=$id.Text.Trim();$state.Token=$secret
        $state.Stage='connect';$state.Profile=$null
        $install.Enabled=$false;$connect.Enabled=$false;$controller.Enabled=$false;$id.Enabled=$false;$token.Enabled=$false
        $add.Enabled=$false;$remove.Enabled=$false;$undo.Enabled=$false;$close.Enabled=$false;$backupButton.Enabled=$false;$recoveryButton.Enabled=$false
        $connectionState.Text='Connecting...';$connectionState.ForeColor=[Drawing.ColorTranslator]::FromHtml('#FCD34D')
        $repository.Text='Loading your backup destination...'
        $status.Text='Connecting securely and retrieving your saved repository...'
        $status.ScrollBars='None';$status.ForeColor=[Drawing.ColorTranslator]::FromHtml('#334155')
        $progress.Visible=$true;$progress.Style='Marquee'
        & $startOperation $state {
            param($root,$address,$clientId,$secret)
            $ErrorActionPreference='Stop'
            . (Join-Path $root 'provision.ps1')
            $profile=Get-ManagedRepository -Controller $address -Id $clientId -Token $secret
            $updated=Update-ManagedRuntime -SetupRoot $root -Profile $profile -Controller $address -Id $clientId -Token $secret
            $profile | Add-Member -NotePropertyName runtimeUpdated -NotePropertyValue $updated -Force
            return $profile
        } @($SetupRoot,$state.Controller,$state.Id,$state.Token)
    }.GetNewClosure())
    $add.Add_Click({
        $picker=New-Object Windows.Forms.FolderBrowserDialog
        try {
            $picker.Description='Choose a backup folder'
            $picker.ShowNewFolderButton=$false
            if($picker.ShowDialog($form) -eq [Windows.Forms.DialogResult]::OK -and !$folders.Items.Contains($picker.SelectedPath)){
                [void]$folders.Items.Add($picker.SelectedPath)
                & $updateFolders $true
            }
        }finally{$picker.Dispose()}
    }.GetNewClosure())
    $folders.Add_SelectedIndexChanged({$remove.Enabled=$folders.SelectedIndex -ge 0 -and !$state.Worker}.GetNewClosure())
    $remove.Add_Click({
        if($folders.SelectedIndex -ge 0){$folders.Items.RemoveAt($folders.SelectedIndex)}
        & $updateFolders $true
    }.GetNewClosure())
    $install.Add_Click({
        if(!$state.Profile -or !$folders.Items.Count){return}
        $state.Stage='install'
        $install.Enabled=$false;$connect.Enabled=$false;$add.Enabled=$false;$remove.Enabled=$false;$undo.Enabled=$false;$close.Enabled=$false;$backupButton.Enabled=$false;$recoveryButton.Enabled=$false;$folders.Enabled=$false
        $controller.Enabled=$false;$id.Enabled=$false;$token.Enabled=$false
        $status.ScrollBars='None';$status.ForeColor=[Drawing.ColorTranslator]::FromHtml('#334155')
        $progress.Visible=$true;$progress.Style='Marquee'
        $status.Text='Saving your folders and verifying backup access. This may take a few minutes...'
        & $startOperation $state {
            param($root,$profile,$address,$clientId,$secret,$sources)
            $ErrorActionPreference='Stop'
            . (Join-Path $root 'provision.ps1')
            Install-ManagedSetup -SetupRoot $root -Profile $profile -Controller $address -Id $clientId -Token $secret -Sources $sources
        } @($SetupRoot,$state.Profile,$state.Controller,$state.Id,$state.Token,@($folders.Items))
    }.GetNewClosure())
    $timer=New-Object Windows.Forms.Timer
    $timer.Interval=100
    $timer.Add_Tick({
        if(!$state.Worker -or !$state.Pending.IsCompleted){return}
        try {
            $result=$state.Worker.EndInvoke($state.Pending)
            if($state.Worker.Streams.Error.Count -gt 0){throw $state.Worker.Streams.Error[0].Exception}
            if($state.Stage -eq 'connect'){
                $state.Profile=$result[0];$connect.Tag='secondary';$connect.Text='Refresh connection'
                $editConnection.Visible=$true; & $setConnectionEditing $false
                $connectionState.Text='Connected';$connectionState.ForeColor=[Drawing.ColorTranslator]::FromHtml('#86EFAC')
                $form.AcceptButton=$install
                $repository.Text=$state.Profile.storageName+' / '+$state.Profile.repositoryName
                $status.Text=if(!$folders.Items.Count){'Choose a folder before saving.'}
                    elseif($state.FoldersChanged -or $state.ConnectionChanged){'Save your changes before starting a backup.'}
                    elseif($state.Profile.runtimeUpdated){'Connected. Background agent updated and verified.'}
                    else{'Connected. Backup now uses the folders shown above.'}
            }else{
                if($state.ConnectionChanged){ & $state.ResetSnapshots }
                $state.SavedFolders=@($folders.Items);$state.ConnectionChanged=$false
                $status.Text='Settings saved. Use Backup now to create a snapshot.'
                $close.Text='Close app'
                $form.AcceptButton=$install
            }
            if($state.Profile -and ($state.Stage -eq 'install' -or $state.Profile.runtimeUpdated)){
                $saved.Config=Get-Content -LiteralPath $existingPath -Raw | ConvertFrom-Json
                $tokenLabel.Text='Enrollment token (saved)'
                $token.Clear()
            }
        }catch{
            $status.ScrollBars='Vertical';$status.ForeColor=[Drawing.ColorTranslator]::FromHtml('#B42318')
            if($state.Stage -eq 'connect'){
                $connectionState.Text='Connection needs attention';$connectionState.ForeColor=[Drawing.ColorTranslator]::FromHtml('#FCD34D')
                $repository.Text='Check your connection details and try again.'
                $status.Text='Connection failed: '+(& $errorMessage $_)+' Check HTTPS/DNS and Managed Clients. If a backup is running, retry after it finishes.'
            }else{
                $status.Text='Installation failed: '+(& $errorMessage $_)+' Check C:\ProgramData\FortressBackup\setup-check.log for verification details.'
            }
        }finally{
            $state.Worker.Dispose();$state.Worker=$null;$state.Pending=$null
            $progress.Visible=$false;$progress.Style='Blocks';$progress.Value=0;$close.Enabled=$true;$recoveryButton.Enabled=$true
            $connect.Enabled=$true;$controller.Enabled=$true;$id.Enabled=$true;$token.Enabled=$true;$folders.Enabled=$true
            $add.Enabled=!!$state.Profile;$remove.Enabled=$folders.SelectedIndex -ge 0
            & $updateFolders
            & $refreshAgentVersion
            if($state.RecoveryRefresh){ & $state.RecoveryRefresh $true }
        }
    }.GetNewClosure())
    $form.Add_FormClosed({$timer.Stop();$timer.Dispose();$state.Token='';$token.Clear();$state.Profile=$null}.GetNewClosure())
    if(Test-Path -LiteralPath $existingPath){
        try {
            $existing=Get-Content -LiteralPath $existingPath -Raw | ConvertFrom-Json
            $connectionState.Text='Saved connection'
            $controller.Text=[string]$existing.controllerUrl
            $id.Text=[string]$existing.agentId
            if($existing.agentTokenFile){$saved.Config=$existing;$tokenLabel.Text='Enrollment token (saved)'}
            foreach($source in $existing.sources){if($source -and !$folders.Items.Contains([string]$source)){[void]$folders.Items.Add([string]$source)}}
            $status.Text='Saved settings loaded. Connect to verify your destination.'
        }catch{$status.Text='Existing settings could not be loaded. Enter enrollment credentials to configure this laptop again.'}
    }
    $state.SavedFolders=@($folders.Items)
    $clearToken={$token.Clear();$tokenLabel.Text='Enrollment token'}.GetNewClosure()
    $controller.Add_TextChanged($clearToken);$id.Add_TextChanged($clearToken)
    $controller.Add_TextChanged($changed);$id.Add_TextChanged($changed);$token.Add_TextChanged($changed)
    & $updateFolders
    $recoveryPanel=Add-RecoveryPanel $form $state $content $backupButton
    $showSettings={
        $recoveryPanel.Visible=$false;$settings.Visible=$true;$settings.BringToFront()
        $heading.Text='Device settings';$intro.Text='Manage the destination and folders for this device.'
        $settingsButton.BackColor=[Drawing.ColorTranslator]::FromHtml('#4F46E5');$recoveryButton.BackColor=$sidebar.BackColor
        $form.AcceptButton=if($state.Profile){$install}else{$connect}
    }.GetNewClosure()
    $showBackups={
        $settings.Visible=$false;$recoveryPanel.Visible=$true;$recoveryPanel.BringToFront()
        $heading.Text='Snapshots';$intro.Text='Restore files to a new folder without replacing the originals.'
        $recoveryButton.BackColor=[Drawing.ColorTranslator]::FromHtml('#4F46E5');$settingsButton.BackColor=$sidebar.BackColor
        $form.AcceptButton=$null
    }.GetNewClosure()
    $settingsButton.Add_Click($showSettings)
    $recoveryButton.Add_Click({
        & $showBackups
        if(!$state.Worker -and !$recoveryPanel.Tag.Snapshot){$recoveryPanel.Controls.Find('load',$true)[0].PerformClick()}
    }.GetNewClosure())
    $backupButton.Add_Click($showBackups)
    & $showSettings
    $form.Add_Shown({
        $area=[Windows.Forms.Screen]::FromControl($form).WorkingArea
        $form.MinimumSize=New-Object Drawing.Size([Math]::Min($form.MinimumSize.Width,$area.Width-24),[Math]::Min($form.MinimumSize.Height,$area.Height-24))
        $form.Size=New-Object Drawing.Size([Math]::Min($form.Width,$area.Width-24),[Math]::Min($form.Height,$area.Height-24))
    }.GetNewClosure())
    if($AutoConnect -and $controller.Text -and $id.Text -and $saved.Config){$form.Add_Shown({if(!$state.Worker){$connect.PerformClick()}}.GetNewClosure())}
    $timer.Start()
    return $form
}
