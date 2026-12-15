# Local-only view model. The original quota worker and the user's gallery are
# authoritative; this layer never requests a model or changes reasoning settings.
$script:dragonLevels=[ordered]@{
  low        = '低'
  medium     = '中'
  high       = '高'
  xhigh      = '超高'
  max        = 'Max'
  ultra      = 'Ultra'
  persistent = '持续'
}

function Get-DragonBrush([string]$Hex) {
  if(!$script:dragon.brushes.ContainsKey($Hex)){
    $b=[Windows.Media.BrushConverter]::new().ConvertFromString($Hex)
    $b.Freeze()
    $script:dragon.brushes[$Hex]=$b
  }
  return $script:dragon.brushes[$Hex]
}
function Initialize-DragonView($Settings) {
  $script:dragon=@{level='';source='';sample='';nextCheck=0L;reader=$null;lastAttempt=0L;charmReady=$false;brushes=@{};arcKey='';meter=$null;note='';failed=''}
  $script:dragonAuto=($script:characterId -eq 'gpt-dragon' -or $script:characterId -like 'tinglan-*')
  if($Settings.dragonAuto -is [bool]){$script:dragonAuto=$Settings.dragonAuto}
  $script:dragonCharm=$true
  if($Settings.dragonCharm -is [bool]){$script:dragonCharm=$Settings.dragonCharm}
  $script:dragonMotion=$true
  if($Settings.dragonMotion -is [bool]){$script:dragonMotion=$Settings.dragonMotion}
  $script:dragonTone='jade'
  if($Settings.dragonTone -in @('jade','water','classic')){$script:dragonTone=[string]$Settings.dragonTone}
  $script:tinglan=$null;$script:dragonLive=$false;$script:motionError=''
  foreach($name in @('PreviousGirl','PlanName','EffortTag','EffortText','RefreshIcon','Solo','SoloLabel','SoloUsed','SoloCountdown','SoloDateRow','SoloDate','SoloPercent','SoloNumber','RingArc','RingEnd','Dual','NoData','EmptyTitle','EmptyHint','QuotaCharm','CharmFacing','CharmLabel','CharmNumber','CharmBar')){
    $script:ui[$name]=$script:window.FindName($name)
    if(!$script:ui[$name]){throw ('缺少龙娘界面控件 '+$name)}
  }
  $script:dragon.meter=$script:window.FindResource('Iris')
  $script:ui.QuotaCharm.Add_MouseLeftButtonUp({param($sender,$event)
    $event.Handled=$true;Show-Quota
  })
  $script:ui.EffortTag.Add_MouseLeftButtonUp({param($sender,$event)
    $event.Handled=$true;Open-WidgetMenu
    if($script:settingsMenuUi.DragonMode){$script:settingsMenuUi.DragonMode.IsSubmenuOpen=$true}
  })
  Update-DragonLabel
}

function Start-DragonReader {
  if(!$script:dragonAuto -or $script:dragon.reader){return}
  try{
    if(!('DragonEffortReader' -as [type])){
      Add-Type -TypeDefinition ([IO.File]::ReadAllText((Join-Path $script:appDir 'runtime\dragon-effort.cs'),[Text.Encoding]::UTF8))
    }
    $base=if($env:CODEX_HOME){$env:CODEX_HOME}else{Join-Path $env:USERPROFILE '.codex'}
    $script:dragon.reader=[DragonEffortReader]::new($base)
    $script:dragon.reader.Request()
  }catch{
    $script:dragon.note='暂时无法读取推理强度，可在右键菜单里选择形象。'
    Update-DragonLabel
  }
}

function Initialize-TinglanType {
  if('Tinglan.Player' -as [type]){return}
  Add-Type -AssemblyName System.Xaml
  $refs=@('System.dll','System.Core.dll','System.Xaml.dll',[Windows.Window].Assembly.Location,[Windows.Point].Assembly.Location,[Windows.Media.Brush].Assembly.Location)
  $params=[CodeDom.Compiler.CompilerParameters]::new()
  $params.GenerateInMemory=$true
  $params.CompilerOptions='/optimize+'
  $params.ReferencedAssemblies.AddRange([string[]]$refs)
  $source=[IO.File]::ReadAllText((Join-Path $script:appDir 'runtime\tinglan-rig.cs'),[Text.Encoding]::UTF8)
  Add-Type -TypeDefinition $source -CompilerParameters $params
}
function Sync-TinglanPlayer {
  if(!$script:dragonLive -or $script:runtimeClosed){return}
  try{
    # Do not run facial motion on imported pictures or on the legacy mascot.
    if($script:characterId -notmatch '^tinglan-(low|medium|high|xhigh|max|ultra|persistent)$'){
      if($script:tinglan){$script:tinglan.Clear()}
      return
    }
    $key=$Matches[1]
    if(!$script:dragonMotion -or ($script:widgetMusic -and $script:widgetMusic.Enabled)){
      if($script:tinglan -and $script:tinglan.Enabled){$script:tinglan.Play($false)}
      return
    }
    if($script:motionError){return}
    if(!$script:tinglan){
      Initialize-TinglanType
      $script:tinglan=[Tinglan.Player]::new($script:window,$script:ui.Girl)
    }
    if($script:tinglan.Error){throw $script:tinglan.Error}
    $dpi=Get-WidgetPlacementDpi
    $px=[int][Math]::Max(224.0,[Math]::Min(548.0,[Math]::Round(208.0*$script:scale*$dpi*1.55)))
    $script:tinglan.Select($key,$script:bitmap,$px)
    if(!$script:tinglan.Enabled){$script:tinglan.Play($true)}
  }catch{
    $script:motionError=$_.Exception.Message
    try{if($script:tinglan){$script:tinglan.Dispose()}}catch{}
    $script:tinglan=$null;$script:ui.Girl.Source=$script:bitmap
  }
}
function Get-TinglanStatus {
  return @{enabled=[bool]$script:dragonMotion;running=[bool]($script:tinglan -and $script:tinglan.Running);frames=[int]$script:tinglan.Frames;renderMs=[double]$script:tinglan.AverageRenderMs;error=[string]$script:motionError}
}

function Select-TinglanTone([ValidateSet('jade','water','classic')][string]$Tone) {
  $previous=$script:dragonTone
  try{
    $script:dragonTone=$Tone
    Set-WidgetAudioMode 'builtin'
    Save-Settings
  }catch{
    $script:dragonTone=$previous
    try{Initialize-WidgetAudio -AppDir $script:appDir -DataDir $script:dataDir}catch{}
    Show-WidgetAudioError '音效暂未切换，请稍后重试。'
  }
  Update-WidgetSettingsMenu
}

function Update-DragonLabel {
  $d=$script:dragon
  if(!$d){return}
  $name=$script:activeCharacter.name
  if($script:dragonAuto){
    $label=if($d.level){$script:dragonLevels[$d.level]}else{'自动'}
    $hint=switch($d.source){
      'chat'   {'最近发起的 Codex 对话'}
      'config' {'Codex 本机设置'}
      'saved'  {'上次读取的档位'}
      default  {'等待读取本机档位'}
    }
    if($d.note){$hint=$d.note}
    $text=if($d.level){'推理强度 · '+$label+'  /  '+$hint}else{$hint}
    $script:ui.EffortText.Text=$label
  }else{
    $text='已固定形象 · '+$name
    $script:ui.EffortText.Text='固定'
  }
  $script:ui.EffortTag.ToolTip=$text+[Environment]::NewLine+'点此设置形象联动'
  $script:ui.Girl.ToolTip=$text+[Environment]::NewLine+'单击看额度，拖动调整位置，右键打开设置。'
  if($script:settingsMenuUi -and $script:settingsMenuUi.DragonMode){Sync-DragonMenu}
}

function Show-DragonForm([string]$Id,[switch]$Manual) {
  if($Id -ne $script:characterId){
    $candidate=Get-WidgetCharacter $script:appDir $script:dataDir $Id
    if($candidate.id -ne $Id){throw '找不到对应的龙娘形象。'}
    $before=$script:ui.Girl.Source
    $null=Set-WidgetCharacter $Id -NoSave:(!$Manual)
    if($script:dragonMotion -and $before -and $script:window.IsVisible -and [Windows.SystemParameters]::ClientAreaAnimation){
      $old=$script:ui.PreviousGirl
      $old.Source=$before
      Set-AnimatedValue $old ([Windows.UIElement]::OpacityProperty) 1
      Animate-Value $old ([Windows.UIElement]::OpacityProperty) 0 165
      Set-AnimatedValue $script:ui.Girl ([Windows.UIElement]::OpacityProperty) 0
      Animate-Value $script:ui.Girl ([Windows.UIElement]::OpacityProperty) 1 175
    }
  }elseif($Manual){
    $previous=$script:dragonAuto
    try{$script:dragonAuto=$false;Save-Settings}
    catch{$script:dragonAuto=$previous;throw}
  }
  if($Manual){
    $script:dragon.sample='';$script:dragon.reader=$null
  }
  Update-DragonLabel
}

function Set-DragonReading([string]$Reading) {
  $d=$script:dragon
  if(!$script:dragonAuto -or !$Reading -or $Reading -eq $d.sample){return}
  if($Reading -notmatch '^(chat|config|saved)\|([a-z]+)$'){return}
  $from=$Matches[1];$level=$Matches[2]
  if(!$script:dragonLevels.Contains($level)){return}
  if($script:drag -or $script:settingsSizePreview -or ($script:widgetMusic -and $script:widgetMusic.Enabled) -or ($script:characterGallery -and $script:characterGallery.IsVisible)){return}
  try{
    Show-DragonForm ('tinglan-'+$level)
    $d.note='';$d.failed='';$d.level=$level;$d.source=$from;$d.sample=$Reading
  }catch{
    $d.note='形象暂时不可用，保留原来的立绘。';$d.failed=$Reading
    $d.lastAttempt=[DateTimeOffset]::UtcNow.ToUnixTimeMilliseconds()
  }
  Update-DragonLabel
}
function Update-DragonReading([long]$Now) {
  if(!$script:dragonAuto){return}
  $d=$script:dragon
  if(!$d.reader -and $Now -ge $d.nextCheck){
    $d.nextCheck=$Now+30000
    Start-DragonReader
    if($d.reader){$d.nextCheck=$Now+1800}
  }
  if(!$d.reader){return}
  $value=$d.reader.Result
  if($value -and ($d.failed -ne $value -or $Now-$d.lastAttempt -gt 30000)){Set-DragonReading $value}
  if($Now -ge $d.nextCheck){
    $d.nextCheck=$Now+1800
    $d.reader.Request()
  }
}

function Sync-DragonLayout {
  $u=$script:ui
  $ratio=$u.Girl.Width/208.0
  $x=[Windows.Controls.Canvas]::GetLeft($u.Girl);$y=[Windows.Controls.Canvas]::GetTop($u.Girl)
  $u.PreviousGirl.Width=$u.Girl.Width;$u.PreviousGirl.Height=$u.Girl.Height
  [Windows.Controls.Canvas]::SetLeft($u.PreviousGirl,$x)
  [Windows.Controls.Canvas]::SetTop($u.PreviousGirl,$y)
  $u.QuotaCharm.LayoutTransform=[Windows.Media.ScaleTransform]::new($ratio,$ratio)
  [Windows.Controls.Canvas]::SetLeft($u.QuotaCharm,($x-65*$ratio))
  [Windows.Controls.Canvas]::SetTop($u.QuotaCharm,($y+51*$ratio))
}
function Update-DragonCharm {
  $show=($script:dragonCharm -and $script:dragon.charmReady -and $script:collapsed -and !$script:settingsBubblePreview -and !($script:widgetMusic -and $script:widgetMusic.Enabled))
  $script:ui.QuotaCharm.Visibility=if($show){[Windows.Visibility]::Visible}else{[Windows.Visibility]::Collapsed}
}
function Get-DragonTint([double]$Remaining) {
  if($Remaining -le 10){return @('#AD3645','#D95860','#FF9A93')}
  if($Remaining -le 25){return @('#965113','#DB8930','#FFD487')}
  return @('#153F50','#E7AC4E','#76E7C6')
}
function Set-DragonRing([double]$Remaining) {
  $u=$script:ui;$d=$script:dragon
  $frac=[Math]::Min(1.0,[Math]::Max(0.0,$Remaining/100.0))
  $key=$Remaining.ToString('R',[Globalization.CultureInfo]::InvariantCulture)
  if($d.arcKey -eq $key){return}
  $d.arcKey=$key
  $colors=Get-DragonTint $Remaining
  $u.SoloNumber.Foreground=if($Remaining -lt 0){Get-DragonBrush '#72838D'}else{Get-DragonBrush $colors[0]}
  $u.RingArc.Stroke=if($Remaining -gt 25){$d.meter}else{Get-DragonBrush $colors[1]}
  $u.RingEnd.Fill=Get-DragonBrush $colors[1]
  $u.RingEnd.Visibility=if($frac -gt 0){[Windows.Visibility]::Visible}else{[Windows.Visibility]::Collapsed}
  if($frac -le 0){$u.RingArc.Data=$null;return}
  $r=37.5;$angle=2*[Math]::PI*$frac
  $target=[Windows.Point]::new((45+$r*[Math]::Sin($angle)),(45-$r*[Math]::Cos($angle)))
  [Windows.Controls.Canvas]::SetLeft($u.RingEnd,($target.X-5))
  [Windows.Controls.Canvas]::SetTop($u.RingEnd,($target.Y-5))
  if($frac -ge 1){
    $path=[Windows.Media.EllipseGeometry]::new([Windows.Point]::new(45,45),$r,$r)
  }else{
    $path=[Windows.Media.StreamGeometry]::new();$ctx=$path.Open()
    try{
      $ctx.BeginFigure([Windows.Point]::new(45,(45-$r)),$false,$false)
      $ctx.ArcTo($target,[Windows.Size]::new($r,$r),0,($frac -gt 0.5),[Windows.Media.SweepDirection]::Clockwise,$true,$false)
    }finally{$ctx.Close()}
  }
  $path.Freeze();$u.RingArc.Data=$path
}

function Update-TinglanTracks {
  $u=$script:ui;$d=$script:dragon
  if($script:widgetColors.active){return}
  foreach($row in (Get-QuotaRows)){
    if($row.window -and $u[$row.prefix+'Left'].Text -ne '—' -and [double]$row.window.remaining -gt 25){
      $u[$row.prefix+'Left'].Foreground=Get-DragonBrush '#1D5362'
      $u[$row.prefix+'Bar'].Background=$d.meter
    }
  }
}
function Update-DragonPanel([long]$Now) {
  $u=$script:ui;$state=$script:status;$d=$script:dragon
  $rows=@(Get-QuotaRows | Where-Object {$_.window})
  $u.PlanName.Text=([string]$state.planLabel).Trim()
  Update-TinglanTracks
  $u.Solo.Visibility=if($rows.Count -eq 1){'Visible'}else{'Collapsed'}
  $u.Dual.Visibility=if($rows.Count -ge 2){'Visible'}else{'Collapsed'}
  $u.NoData.Visibility=if($rows.Count -eq 0){'Visible'}else{'Collapsed'}
  $stale=($state.error -or ($state.observedAt -and ($Now*1000-[double]$state.observedAt) -gt 180000) -or $state.queryOk -eq $false)
  if($state.accountVerified -eq $false){$u.PlanName.Text='待确认'}
  if(!$rows.Count){
    $u.EmptyTitle.Text=if(!$state){'正在同步…'}elseif(!$state.ok){'本次未能读取额度'}else{'暂无可用额度数据'}
    $u.EmptyHint.Text=if(!$state){'稍后会自动更新'}elseif($state.error){[string]$state.error}else{'可点右上角重新刷新'}
  }elseif($rows.Count -eq 1){
    $row=$rows[0];$q=$row.window
    $hasTime=($null -ne $q.resetsAt -and [long]$q.resetsAt -gt 0)
    $expired=($hasTime -and [long]$q.resetsAt -le $Now)
    $left=if($expired -or $null -eq $q.remaining){-1.0}else{[Math]::Min(100.0,[Math]::Max(0.0,[double]$q.remaining))}
    $u.SoloPercent.Visibility=if($left -lt 0){'Collapsed'}else{'Visible'}
    $u.SoloNumber.Text=if($left -ge 0){$left.ToString('0.#')}else{'—'}
    $u.SoloLabel.Text=$row.label
    $u.SoloUsed.Text=if($expired){''}else{$u[$row.prefix+'Used'].Text}
    $u.SoloCountdown.Text=if($expired){'重置已到，等待更新'}elseif(!$hasTime){'未提供重置时间'}else{Reset-Label ([long]$q.resetsAt-$Now)}
    $u.SoloDateRow.Visibility=if($hasTime -and !$expired){'Visible'}else{'Collapsed'}
    if($hasTime -and !$expired){
      $u.SoloDate.Text=(Format-ResetTime ([long]$q.resetsAt) $Now) -replace ' 重置$',''
    }
    Set-DragonRing $left
  }
  # A secondary time window may be in the hover details (business limits).
  # Do not portray stale or reset data as a live reading on the desktop.
  $d.charmReady=$false
  if($state.ok -and $state.accountVerified -ne $false -and !$stale){
    $q=@($state.windows | Where-Object {
      $null -ne $_ -and $null -ne $_.remaining -and [double]$_.remaining -ge 0 -and [double]$_.remaining -le 100 -and
      (!$_.resetsAt -or [long]$_.resetsAt -gt $Now)
    } | Sort-Object @{Expression={[double]$_.remaining}},minutes)[0]
    if($q){
      $left=[double]$q.remaining
      $period=Get-QuotaWindowLabel $q ''
      $tag=if($q.kind -eq 'individual'){'个人'}elseif($period -eq '每周'){'周'}else{$period -replace ' 小时','h' -replace ' 分钟','m' -replace ' 天','天'}
      $u.CharmLabel.Text=$tag
      $u.CharmNumber.Text=$left.ToString('0.#')+'%'
      $u.CharmBar.Width=50.0*$left/100.0
      $tint=Get-DragonTint $left
      $u.CharmBar.Background=Get-DragonBrush $tint[2]
      $u.CharmNumber.Foreground=if($left -le 25){Get-DragonBrush $tint[2]}else{[Windows.Media.Brushes]::White}
      $desc=$period+'剩余 '+$u.CharmNumber.Text
      if($q.resetsAt){$desc+=' · '+(Format-ResetTime ([long]$q.resetsAt) $Now)}
      $u.QuotaCharm.ToolTip=$desc+[Environment]::NewLine+'点击查看详细额度'
      $d.charmReady=$true
    }
  }
  Update-DragonCharm
}

function New-DragonMenu {
  $menu=$script:settingsMenuUi
  $menu.DragonMode=Add-SettingsSubmenu '龙娘形态' {
    $script:settingsMenuUi.DragonFollow=Add-SettingsAction '跟随推理强度' {
      $script:dragonAuto=$true;$script:dragon.sample='';$script:dragon.nextCheck=0
      Start-DragonReader
      Update-DragonReading ([DateTimeOffset]::UtcNow.ToUnixTimeMilliseconds())
      Update-DragonLabel;Save-Settings
    } -Description '按最近发起的 Codex 对话切换' -Checkable -ReturnItem
    $script:settingsMenuUi.DragonFollow.Uid='radio'
    $script:settingsMenuUi.DragonMotion=Add-SettingsAction '2.5D 动效' {
      param($sender,$event)
      $script:dragonMotion=[bool]$sender.IsChecked;$script:motionError=''
      Sync-TinglanPlayer;Sync-DragonMenu;Save-Settings
    } -Description '听澜会呼吸、眨眼，视线跟随附近的鼠标' -Checkable -ReturnItem
    Add-SettingsSection '固定形象' -Divider
    $script:settingsMenuUi.DragonChoices=@()
    foreach($key in $script:dragonLevels.Keys){
      $id='tinglan-'+$key
      $entry=Get-WidgetCharacter $script:appDir $script:dataDir $id
      if($entry.id -ne $id){continue}
      $choice=Add-SettingsAction $entry.name {
        param($sender,$event)
        try{Show-DragonForm ([string]$sender.Tag) -Manual}
        catch{$script:dragon.note='无法打开该形象。';Update-DragonLabel}
        Sync-DragonMenu
      } -Checkable -ReturnItem
      $choice.Uid='radio';$choice.Tag=$id
      $script:settingsMenuUi.DragonChoices+=,$choice
    }
    $classic=Add-SettingsAction '原版龙娘' {Show-DragonForm 'gpt-dragon' -Manual} -Checkable -ReturnItem
    $classic.Uid='radio';$classic.Tag='gpt-dragon'
    $script:settingsMenuUi.DragonChoices+=,$classic
    Add-SettingsDivider
    $script:settingsMenuUi.DragonCharm=Add-SettingsAction '收起时显示剩余额度' {
      param($sender,$event)
      $script:dragonCharm=[bool]$sender.IsChecked;Update-DragonCharm;Save-Settings
    } -Description '有多项额度时，显示剩余比例最低的一项' -Checkable -ReturnItem
  } -ReturnItem
  Sync-DragonMenu
}

function Sync-DragonMenu {
  $menu=$script:settingsMenuUi
  if(!$menu -or !$menu.DragonMode){return}
  $menu.DragonMode.Header='龙娘形态  ·  '+$(if($script:dragonAuto){'自动'}else{'固定'})
  $menu.DragonFollow.IsChecked=$script:dragonAuto
  $menu.DragonMotion.IsChecked=$script:dragonMotion
  $menu.DragonMotion.ToolTip=if($script:motionError){'动效暂未启动，关闭后再打开可以重试。'}else{'适用于听澜的七种形态。音乐律动期间会暂停。'}
  $menu.DragonCharm.IsChecked=$script:dragonCharm
  foreach($choice in $menu.DragonChoices){$choice.IsChecked=(!$script:dragonAuto -and $choice.Tag -eq $script:characterId)}
}

function Start-DragonRefreshFeedback {
  if(![Windows.SystemParameters]::ClientAreaAnimation){return}
  $anim=[Windows.Media.Animation.DoubleAnimation]::new(0.0,360.0,[Windows.Duration]::new([TimeSpan]::FromMilliseconds(530)))
  $anim.FillBehavior=[Windows.Media.Animation.FillBehavior]::Stop
  $script:ui.RefreshIcon.RenderTransform.BeginAnimation([Windows.Media.RotateTransform]::AngleProperty,$anim)
}

