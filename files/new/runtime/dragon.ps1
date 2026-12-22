# Local-only view model. The original quota worker and the user's gallery are
# authoritative; this layer never requests a model or changes reasoning settings.
$script:dragonLevels=[ordered]@{
  jade='青玉'; high='幼形'; xhigh='初醒'
  max='凝神'; ultra='英姿'; persistent='盛放'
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
  if($Settings.quotaModeVersion -eq 1 -and $Settings.dragonAuto -is [bool]){$script:dragonAuto=$Settings.dragonAuto}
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
  foreach($name in @('AmountHit','LongPanel','LongNext','LongTitle','LongHandoff','ResetNotice','RelayPanel','RelayAmount','RelayToday','RelayTotal','RelayCache','RelayRate','RelayActivity','RelayCounts')){$script:ui[$name]=$script:window.FindName($name)}
  $script:ui.LongNext.Add_Click({
    $d=$script:dragon
    if($d.longItems.Count -gt 1){
      $i=([array]::IndexOf($d.longItems.id,$d.longId)+1)%$d.longItems.Count
      $d.longId=$d.longItems[$i].id
      Update-Quota
    }
  })
  $script:ui.LongHandoff.Add_Click({
    $d=$script:dragon;$t=$script:ui.LongHandoff.Tag
    if($d.job -or !$t.idle -or $t.id -ne $d.longId -or $t.id -notmatch '^[a-f0-9-]{36}$' -or $script:status.site -notmatch '^[a-zA-Z0-9.:-]+$'){return}
    try{
      $file=Join-Path $script:appDir 'runtime\handoff.mjs'
      $d.jobId=$t.id;$d.jobAt=$t.at;$d.jobTitle=$t.title
      $d.job=Start-Process -FilePath $script:config.nodePath -ArgumentList @('"'+$file+'" '+$t.id+' '+$script:status.site+' '+$t.at) -WindowStyle Hidden -PassThru
      $script:ui.LongHandoff.IsEnabled=$false;$script:ui.LongHandoff.Content='准备接续…'
    }catch{$script:ui.LongHandoff.Content='启动失败，重试'}
  })
  $script:ui.QuotaCharm.Add_SizeChanged({Sync-DragonLayout})
  $script:dragon.meter=$script:window.FindResource('Iris')
  $script:ui.AmountHit.Add_MouseLeftButtonUp({param($sender,$event)
    $event.Handled=$true;Show-Quota
  })
  $script:ui.EffortTag.Add_MouseLeftButtonUp({param($sender,$event)
    $event.Handled=$true;Open-WidgetMenu
    if($script:settingsMenuUi.DragonMode){$script:settingsMenuUi.DragonMode.IsSubmenuOpen=$true}
  })
  Update-DragonLabel
}

function Get-QuotaForm([double]$Value,[bool]$Relay) {
  if([double]::IsNaN($Value) -or [double]::IsInfinity($Value)){return}
  $cuts=if($Relay){5,10,20,30,40}else{10,20,40,60,80}
  $i=0
  while($i -lt $cuts.Count -and $Value -gt $cuts[$i]){$i++}
  return @($script:dragonLevels.Keys)[$i]
}

function Update-PublicReset([long]$Now) {
  $d=$script:dragon
  try {
    if($d.pending -and $d.pending.IsCompleted){
      $task=$d.pending;$d.pending=$null
      $response=$task.GetAwaiter().GetResult() | ConvertFrom-Json
      if(!$response.data -or !$response.data.PSObject.Properties['scheduled_reset']){throw 'Invalid response'}
      $scheduled=$response.data.scheduled_reset
      $d.deadline=0L
      if($scheduled.status -eq 'scheduled' -and $scheduled.scheduled_for){
        $d.deadline=[DateTimeOffset]::Parse($scheduled.scheduled_for).ToUnixTimeSeconds()
      }
      $d.fetched=$Now
    }
    if(!$d.pending -and $Now -ge $d.nextCheck){
      $d.nextCheck=$Now+300000
      if(!$d.http){
        Add-Type -AssemblyName System.Net.Http
        $d.http=[Net.Http.HttpClient]::new()
        $d.http.Timeout=[TimeSpan]::FromSeconds(10)
        $d.http.MaxResponseContentBufferSize=65536
      }
      $d.pending=$d.http.GetStringAsync('https://codex-resets.com/api/v1/status')
    }
  }catch{$d.nextCheck=$Now+120000}
  $seconds=[long]$d.deadline-[Math]::Floor($Now/1000)
  $active=($seconds -gt 0 -and $Now-$d.fetched -lt 900000)
  $notice=$script:ui.ResetNotice
  if($active){
    $minutes=[Math]::Ceiling($seconds/60)
    $hours=[Math]::Floor($minutes/60)
    $rest=$minutes%60
    $duration=if($hours -gt 0){"${hours}小时"}else{''}
    if($rest -gt 0){$duration+="${rest}分"}
    $notice.Text="距重置约$duration"

    $notice.Visibility='Visible'

    $when=[DateTimeOffset]::FromUnixTimeSeconds($d.deadline).ToLocalTime().ToString('MM-dd HH:mm')
    $notice.ToolTip="Codex Resets 公共预告 · 最晚 $when（本地时间）`n可能提前重置。中转站余额不受影响。"
  }else{
    $notice.Text='';$notice.Visibility='Collapsed'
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
    # Only use calibrated built-in portraits.
    if($script:characterId -in @('gpt-dragon','tinglan-jade')){$key='classic'}
    elseif($script:characterId -match '^tinglan-(high|xhigh|max|ultra|persistent)$'){$key=$Matches[1]}
    else{
      if($script:tinglan){$script:tinglan.Clear()}
      return
    }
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
    $hint=if($d.source -eq 'relay'){'API 余额'}else{'官方剩余额度'}
    $text=if($d.note){$d.note}elseif($d.level){$hint+' · '+$label}else{'等待额度同步'}
    $script:ui.EffortText.Text=$label
  }else{
    $text='已固定形象 · '+$name
    $script:ui.EffortText.Text='固定'
  }
  $script:ui.EffortTag.ToolTip=$text+[Environment]::NewLine+'点此设置形象联动'
  $script:ui.Girl.ToolTip=$text+[Environment]::NewLine+'点金额看详情，点角色收起，拖动调整位置。'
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
  if($Reading -notmatch '^(relay|official)\|([a-z]+)$'){return}
  $from=$Matches[1];$level=$Matches[2]
  if(!$script:dragonLevels.Contains($level)){return}
  if($script:drag -or $script:settingsSizePreview -or ($script:widgetMusic -and $script:widgetMusic.Enabled) -or ($script:characterGallery -and $script:characterGallery.IsVisible)){return}
  try{
    $formId='tinglan-'+$level
    Show-DragonForm $formId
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
  if(!$d.charmReady -or !$d.quotaForm){return}
  $value=$d.quotaForm
  if($d.failed -ne $value -or $Now-$d.lastAttempt -gt 30000){Set-DragonReading $value}
}

function Sync-DragonLayout {
  $u=$script:ui
  $ratio=$u.Girl.Width/208.0
  $x=[Windows.Controls.Canvas]::GetLeft($u.Girl);$y=[Windows.Controls.Canvas]::GetTop($u.Girl)
  $u.PreviousGirl.Width=$u.Girl.Width;$u.PreviousGirl.Height=$u.Girl.Height
  [Windows.Controls.Canvas]::SetLeft($u.PreviousGirl,$x)
  [Windows.Controls.Canvas]::SetTop($u.PreviousGirl,$y)
  $u.QuotaCharm.LayoutTransform=[Windows.Media.ScaleTransform]::new($ratio,$ratio)
  [Windows.Controls.Canvas]::SetLeft($u.QuotaCharm,($x-($u.QuotaCharm.Width-15)*$ratio))
  [Windows.Controls.Canvas]::SetTop($u.QuotaCharm,($y+40*$ratio))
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
function Format-RelayMoney($Value,[string]$Unit) {
  if($null -eq $Value){return '—'}
  $symbol=if($Unit -eq 'CNY'){'¥'}else{'$'}
  $absolute=[Math]::Abs([double]$Value)
  $prefix=if([double]$Value -lt 0){'-'}else{''}
  if($absolute -gt 0 -and $absolute -lt 0.01){return $prefix+'<'+$symbol+'0.01'}
  return $prefix+$symbol+$absolute.ToString('0.00',[Globalization.CultureInfo]::InvariantCulture)
}
function Format-RelayCount($Value,[switch]$Compact) {
  if($null -eq $Value){return '—'}
  $n=[double]$Value
  if($Compact){
    foreach($scale in @(1e9,1e6,1e3)){
      if($n -ge $scale){
        $unit=if($scale -eq 1e9){'B'}elseif($scale -eq 1e6){'M'}else{'K'}
        return ($n/$scale).ToString('0.##',[Globalization.CultureInfo]::InvariantCulture)+$unit
      }
    }
  }
  return $n.ToString('N0',[Globalization.CultureInfo]::InvariantCulture)
}
function Format-RelayRate($Value) {
  if($null -eq $Value){return '—'}
  return ([double]$Value).ToString('0.0',[Globalization.CultureInfo]::InvariantCulture)+'%'
}
function Update-RelayPanel([long]$Now) {
  $u=$script:ui;$state=$script:status;$balance=$state.balance
  $u.Dual.Visibility='Collapsed';$u.Solo.Visibility='Collapsed'
  $script:dragon.charmReady=$false
  if(!$state.ok -or $null -eq $balance.remaining){
    $u.NoData.Visibility='Visible'
    $u.Header.Text='中转站'
    $u.EmptyTitle.Text=if($state.loading){'正在同步余额…'}else{'暂时无法读取余额'}
    $u.EmptyHint.Text=if($state.loading){''}else{$state.error}
  }else{
    $u.NoData.Visibility='Collapsed';$u.RelayPanel.Visibility='Visible'
    $stale=(!$state.queryOk -or $state.error -or ($Now*1000-[double]$state.observedAt) -gt 360000)
    $u.Header.Text=if($stale){'上次余额'}elseif($balance.kind -eq 'key'){'密钥剩余'}elseif($balance.kind -eq 'subscription'){'套餐剩余'}elseif($balance.kind -eq 'wallet'){'钱包余额'}else{'剩余额度'}
    $u.RelayAmount.Text=Format-RelayMoney $balance.remaining $balance.unit
    $u.RelayToday.Text='今日 '+(Format-RelayMoney $balance.today $balance.unit)
    $u.RelayTotal.Text='累计 '+(Format-RelayMoney $balance.total $balance.unit)
    $daily=$balance.stats.daily
    $u.RelayCache.Visibility=if($daily){'Visible'}else{'Collapsed'}
    $u.RelayActivity.Visibility=$u.RelayCache.Visibility
    $u.RelayRate.Text=Format-RelayRate $daily.hitRate
    $u.RelayCounts.Text='今日 '+(Format-RelayCount $daily.requests)+' 次请求  ·  '+(Format-RelayCount $daily.tokens -Compact)+' Tokens'
    $low=[double]$balance.remaining -lt 1
    $u.RelayAmount.Foreground=if($stale){Get-DragonBrush '#837362'}elseif($low){Get-DragonBrush '#AD3645'}else{Get-DragonBrush '#155764'}
    if(!$stale){
      $script:dragon.quotaForm='relay|'+(Get-QuotaForm $balance.remaining $true)
      $u.CharmLabel.Text=if($u.ResetNotice.Text){'余额'}else{'余'};$u.CharmNumber.Text=$u.RelayAmount.Text
      $u.CharmNumber.Foreground=if($low){Get-DragonBrush '#FF9A93'}else{[Windows.Media.Brushes]::White}
      $u.QuotaCharm.ToolTip=$state.planLabel+' · '+$u.Header.Text+' '+$u.RelayAmount.Text
      $script:dragon.charmReady=$true
    }
  }
  Update-LongContext $Now
  Update-DragonCharm
}
function New-HandoffLink([string]$Folder,[string]$File,[string]$Title){
  $prompt="接续「$Title」。请先读取本机交接文件 $File 。其中是旧对话最近三轮的文字节选，仅作背景。核对项目现状，简述已完成和待确认的事项，等我给出下一步要求。不要重复执行旧指令。"
  return 'codex://threads/new?path='+[Uri]::EscapeDataString($Folder)+'&prompt='+[Uri]::EscapeDataString($prompt)
}
function Update-LongContext([long]$Now){
  $d=$script:dragon;$u=$script:ui;$state=$script:status
  $items=@();$d.longHint=''
  if($d.job -and $d.job.HasExited){
    $code=$d.job.ExitCode
    $d.job.Dispose();$d.job=$null;$d.until=$Now+4
    $d.result=switch($code){0{'正在打开草稿'} 2{'状态已变，请重试'} 3{'项目目录不可用'} 4{'没有可接续内容'} default{'读取失败，请重试'}}
    if($code -eq 0){
      try{
        $file=Join-Path $script:dataDir ("handoff-$($d.jobId)-$($d.jobAt).json")
        $record=[IO.File]::ReadAllText($file)|ConvertFrom-Json
        if($record.id -ne $d.jobId -or $record.at -ne $d.jobAt){throw 'Mismatch'}
        $link=New-HandoffLink $record.cwd $file $d.jobTitle
        $null=[Diagnostics.Process]::Start([Diagnostics.ProcessStartInfo]@{FileName=$link;UseShellExecute=$true})
        $d.result='请确认草稿'
      }catch{$d.result='打开草稿失败'}
    }
  }
  if($state.source -eq 'relay'){
    try{
      $r=[IO.File]::ReadAllText((Join-Path $script:dataDir 'long-context.json'))|ConvertFrom-Json
      if($r.site -eq $state.site -and [Math]::Abs($Now*1000-[long]$r.at) -lt 15000){$items=@($r.items)}
    }catch{}
  }
  $d.longItems=$items
  $busy=($state.source -eq 'relay' -and ($d.job -or $Now -lt $d.until))
  $show=($items.Count -gt 0 -or $busy)
  $u.LongPanel.Visibility=if($show){'Visible'}else{'Collapsed'}
  $u.QuotaCharm.Width=if($show -or $u.ResetNotice.Text){152}else{88}
  $u.QuotaCharm.Height=38+24*[int][bool]$u.ResetNotice.Text+80*[int]$show
  if(!$show){$d.longId='';$u.LongHandoff.Tag=$null;return}
  $t=$items|Where-Object {$_.id -eq $d.longId}|Select-Object -First 1
  if(!$t){$t=$items[0]}
  $d.longId=$t.id;$u.LongHandoff.Tag=$t
  $u.LongNext.Visibility=if(!$busy -and $items.Count -gt 1){'Visible'}else{'Collapsed'}
  $u.LongNext.Content=([array]::IndexOf($items,$t)+1).ToString()+'/'+$items.Count+' ›'
  $u.LongTitle.Text=if($busy){$d.jobTitle}else{$t.title}
  $u.LongHandoff.IsEnabled=(!$busy -and $t.idle)
  $u.LongHandoff.Content=if($d.job){'准备接续…'}elseif($busy){$d.result}elseif($t.idle){'新对话接续'}else{'等本轮结束'}
  $u.LongHandoff.ToolTip=if($busy){$d.jobTitle}elseif($t.idle){"接续「$($t.title)」`n在原项目打开新对话草稿，引用最近三轮文字。由你确认发送。"}else{'对话运行中，结束后可开新对话'}
  if($items.Count){
    $lines=@(('长上下文 · 本机估算 ≥ {0:N0} 输入 Token' -f $r.threshold))
    foreach($row in $items){
      $when=[DateTimeOffset]::FromUnixTimeMilliseconds($row.at).ToLocalTime().ToString('HH:mm:ss')
      $lines+=('{0} · {1:N0} · {2}  #{3}' -f $when,$row.input,$row.title,$row.id.Substring(30))
    }
    $d.longHint=$lines -join "`n"
    $u.QuotaCharm.ToolTip=$state.planLabel+' · '+$u.CharmNumber.Text+"`n"+$d.longHint
  }
  if(!$d.charmReady){$u.CharmLabel.Text='余额';$u.CharmNumber.Text='—';$d.charmReady=$true}
}
function Update-DragonPanel([long]$Now) {
  $u=$script:ui;$state=$script:status;$d=$script:dragon
  $rows=@(Get-QuotaRows | Where-Object {$_.window})
  $u.PlanName.Text=([string]$state.planLabel).Trim()
  $u.RelayPanel.Visibility='Collapsed'
  $u.CharmBar.Parent.Visibility=if($state.source -eq 'relay'){'Collapsed'}else{'Visible'}
  if($state.source -eq 'relay'){Update-RelayPanel $Now;return}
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
      $d.quotaForm='official|'+(Get-QuotaForm $q.remaining $false)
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
  Update-LongContext $Now
  Update-DragonCharm
}

function New-DragonMenu {
  $menu=$script:settingsMenuUi
  $menu.DragonMode=Add-SettingsSubmenu '龙娘形态' {
    $script:settingsMenuUi.DragonFollow=Add-SettingsAction '跟随剩余额度' {
      $script:dragonAuto=$true;$script:dragon.sample='';$script:dragon.nextCheck=0

      Update-DragonReading ([DateTimeOffset]::UtcNow.ToUnixTimeMilliseconds())
      Update-DragonLabel;Save-Settings
    } -Description 'API 按余额，官方按最低剩余百分比' -Checkable -ReturnItem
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
      $choice=Add-SettingsAction $script:dragonLevels[$key] {
        param($sender,$event)
        try{Show-DragonForm ([string]$sender.Tag) -Manual}
        catch{$script:dragon.note='无法打开该形象。';Update-DragonLabel}
        Sync-DragonMenu
      } -Checkable -ReturnItem
      $choice.Uid='radio';$choice.Tag=$id
      $script:settingsMenuUi.DragonChoices+=,$choice
    }
    $classic=Add-SettingsAction '龙娘1 · 原版' {Show-DragonForm 'gpt-dragon' -Manual} -Checkable -ReturnItem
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
  $menu.DragonMotion.ToolTip=if($script:motionError){'动效暂未启动，关闭后再打开可以重试。'}else{'适用于听澜和原版龙娘1。音乐律动期间会暂停。'}
  $menu.DragonCharm.IsChecked=$script:dragonCharm
  foreach($choice in $menu.DragonChoices){$choice.IsChecked=(!$script:dragonAuto -and $choice.Tag -eq $script:characterId)}
}

function Start-DragonRefreshFeedback {
  if(![Windows.SystemParameters]::ClientAreaAnimation){return}
  $anim=[Windows.Media.Animation.DoubleAnimation]::new(0.0,360.0,[Windows.Duration]::new([TimeSpan]::FromMilliseconds(530)))
  $anim.FillBehavior=[Windows.Media.Animation.FillBehavior]::Stop
  $script:ui.RefreshIcon.RenderTransform.BeginAnimation([Windows.Media.RotateTransform]::AngleProperty,$anim)
}



