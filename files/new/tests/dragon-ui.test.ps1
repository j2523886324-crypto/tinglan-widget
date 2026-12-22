param([string]$TestRoot=$PSScriptRoot,[string]$PreviewDirectory,[switch]$AvailableOnly)
# Run from Windows PowerShell in STA. Redirect configuration and every write
# into a fresh fixture. Stop before the native host, audio and worker startup.
$ErrorActionPreference='Stop'
$widgetBase=Split-Path $TestRoot -Parent
$dir=Join-Path ([IO.Path]::GetTempPath()) ('dragon-panel-test-'+[guid]::NewGuid().ToString('N'))
$null=[IO.Directory]::CreateDirectory($dir)
$cfgPath=Join-Path $dir 'installation.json'
$script:checks=0
function Require-Panel($Condition,[string]$Message) {
  if(!$Condition){throw $Message}
  $script:checks++
}
function Test-RenderLayout([string]$Name,[double]$Zoom=1){
  $stage=$script:window.FindName('AnimationStage')
  $stage.Measure([Windows.Size]::new(378,378))
  $stage.Arrange([Windows.Rect]::new(0,0,378,378))
  $stage.UpdateLayout()
  if(!$Name -or !$PreviewDirectory){return}
  $null=[IO.Directory]::CreateDirectory($PreviewDirectory)
  $px=[int][Math]::Ceiling(378*$Zoom)
  $render=[Windows.Media.Imaging.RenderTargetBitmap]::new($px,$px,(96*$Zoom),(96*$Zoom),[Windows.Media.PixelFormats]::Pbgra32)
  $render.Render($stage)
  $enc=[Windows.Media.Imaging.PngBitmapEncoder]::new()
  $enc.Frames.Add([Windows.Media.Imaging.BitmapFrame]::Create($render))
  $f=[IO.File]::Create((Join-Path $PreviewDirectory ($Name+'.png')))
  try{$enc.Save($f)}finally{$f.Dispose()}
}
function Set-DemoStatus($Data){
  Write-WidgetJson (Join-Path $script:dataDir 'status.json') $Data
  $script:statusStamp=0;Update-Quota
}
function Test-PanelClick($Item) {
  $Item.RaiseEvent([Windows.RoutedEventArgs]::new([Windows.Controls.MenuItem]::ClickEvent))
}
function Test-DemoPose([string]$Key) {
  $script:dragonAuto=$true
  $script:dragon.sample=''
  Set-DragonReading ('official|'+$Key)
  Require-Panel ($script:characterId -eq ('tinglan-'+$Key)) ('Missing pose '+$Key+' / '+$script:dragon.note)
}
try{
  $utf8=[Text.UTF8Encoding]::new($false)
  [IO.File]::WriteAllText($cfgPath,(@{appDir=$widgetBase;dataDir=$dir;version='1.3.6'}|ConvertTo-Json),$utf8)
  [IO.File]::WriteAllText((Join-Path $dir 'settings.json'),'{"layoutVersion":2,"side":"right","right":-12,"bottom":-14,"soundVolume":0.37,"characterId":"gpt-dragon"}',$utf8)
  $code=[IO.File]::ReadAllText((Join-Path $widgetBase 'widget.ps1'),[Text.Encoding]::UTF8)
  $cut=$code.IndexOf('if($CheckOnly){$hostWindow=')
  if($cut -lt 0){throw 'Test prefix was not found'}
  $code=$code.Substring(0,$cut)
  $hook='$script:configPath=Join-Path $script:appDir ''installation.json'''
  if(!$code.Contains($hook)){throw 'Could not isolate the test configuration'}
  $code=$code.Replace($hook,'$script:configPath=$cfgPath')
  . ([scriptblock]::Create($code)) -AppDir $widgetBase
  Require-Panel ($script:dataDir -eq $dir) 'Fixture did not isolate the state'
  Require-Panel ($script:dragonAuto -and $script:dragonCharm) 'Unexpected defaults'
  Initialize-WidgetUpdater
  Initialize-WidgetSettingsMenu
  $u=$script:ui
  $m=$script:settingsMenuUi
  $time=[DateTimeOffset]::UtcNow.ToUnixTimeMilliseconds()
  $secs=[long][math]::Floor($time/1000)
  $single=@{minutes=10080;remaining=78;used=22;resetsAt=($secs+536400)}
  $hour=@{minutes=300;remaining=32;used=68;resetsAt=($secs+7720)}
  $demo=@{ok=$true;queryOk=$true;planLabel='Pro';observedAt=$time;windows=@($single)}
  Set-DemoStatus $demo
  Require-Panel ($u.QuotaCharm.Visibility -eq 'Visible' -and $u.CharmNumber.Text -eq '78%' -and $u.CharmLabel.Text -eq '周') 'Collapsed week badge'
  $script:collapsed=$false;Set-BubbleState;Apply-Scene
  Require-Panel ($u.QuotaCharm.Visibility -eq 'Collapsed') 'Badge must hide for an expanded scene'
  Require-Panel ($u.Dual.Visibility -eq 'Collapsed' -and $u.Solo.Visibility -eq 'Visible') 'Single view choice'
  Require-Panel ($u.SoloNumber.Text -eq '78' -and $u.SoloDate.Text -match '\d\d:\d\d' -and $u.SoloCountdown.Text -match '后重置') 'Both reset times are visible'
  $present=@()
  foreach($key in $script:dragonLevels.Keys){
    $id='tinglan-'+$key
    if($AvailableOnly -and (Get-WidgetCharacter $script:appDir $script:dataDir $id).id -ne $id){continue}
    Test-DemoPose $key
    $present+=$key
    Require-Panel ($u.Girl.Source.PixelWidth -ge 512 -and $u.Girl.Source.PixelHeight -ge 512) ('Low resolution '+$key)
    Require-Panel ($u.EffortText.Text -eq $script:dragonLevels[$key]) ('Wrong effort label '+$key)
    Require-Panel ($script:ui.Girl.Source -eq $script:widgetColors.halo.OpacityMask.ImageSource) 'Mask out of sync'
    $script:collapsed=$false;Set-BubbleState;Apply-Scene
    Test-RenderLayout ('open-'+$key) 2
    Require-Panel (Test-GirlAlpha ([Windows.Point]::new(246,246))) ('No central hit target '+$key)
    $script:collapsed=$true;Set-BubbleState
    Test-RenderLayout ('closed-'+$key) 2
    $script:collapsed=$false;Set-BubbleState
  }
  if(!$AvailableOnly){Require-Panel ($present.Count -eq 6) 'Expected six quota forms'}
  Require-Panel ($m.DragonChoices.Count -eq $present.Count+1) 'Missing manual selection'
  Require-Panel ($m.DragonFollow.IsChecked -and $m.DragonCharm.IsChecked) 'Menu defaults'
  $last=$script:characterId;Set-DragonReading 'official|typo'
  Require-Panel ($script:characterId -eq $last) 'Unknown effort must not change pose'
  $script:drag=@{moved=$true};Set-DragonReading ('official|'+$present[0])
  Require-Panel ($script:characterId -eq $last) 'Mid-drag pose change'
  $script:drag=$null
  Test-PanelClick $m.DragonChoices[0]
  Require-Panel (!$script:dragonAuto -and $m.DragonChoices[0].IsChecked) 'Manual mode did not stick'
  $kept=$script:characterId;Set-DragonReading 'relay|persistent'
  Require-Panel ($script:characterId -eq $kept -and $u.EffortText.Text -eq '固定') 'Fixed form changed'
  $saved=Get-Content -LiteralPath $settingsFile -Raw -Encoding UTF8 | ConvertFrom-Json
  Require-Panel ($saved.characterId -eq $kept -and $saved.dragonAuto -eq $false -and $saved.soundVolume -eq 0.37 -and $saved.right -eq -12) 'Preference persistence'
  Test-PanelClick $m.DragonChoices[-1]
  Require-Panel ($script:characterId -eq 'gpt-dragon') 'Original gallery selection'
  $script:dragon.quotaForm='official|'+$last.Substring(8)
  Test-PanelClick $m.DragonFollow
  Require-Panel ($script:dragonAuto -and $script:characterId -eq $last) ('Automatic mode restore '+$last+' / '+$script:characterId)
  $u.EffortText.Text=$script:dragonLevels[$script:dragon.level]
  $script:collapsed=$true;Set-BubbleState
  $m.DragonCharm.IsChecked=$false;Test-PanelClick $m.DragonCharm
  Require-Panel ($u.QuotaCharm.Visibility -eq 'Collapsed') 'Hide badge toggle'
  $m.DragonCharm.IsChecked=$true;Test-PanelClick $m.DragonCharm
  Require-Panel ($u.QuotaCharm.Visibility -eq 'Visible') 'Restore badge toggle'
  $demo.windows=@($hour,$single)
  Set-DemoStatus $demo
  Require-Panel ($u.CharmLabel.Text -eq '5h' -and $u.CharmNumber.Text -eq '32%') 'Most constrained window selection'
  $script:collapsed=$false;Set-BubbleState;Apply-Scene;Set-ResetTimeMode 'fixed' $time
  Require-Panel ($u.Dual.Visibility -eq 'Visible' -and $u.Solo.Visibility -eq 'Collapsed') 'Dual window selection'
  Test-RenderLayout 'dual' 2
  $script:side='left';Set-Facing;Test-RenderLayout 'dual-left' 2
  Require-Panel ($u.CharmFacing.ScaleX -eq -1 -and $u.TextFacingScale.ScaleX -eq -1) 'Text mirror compensation'
  $script:collapsed=$true;Set-BubbleState;Test-RenderLayout 'closed-left' 2
  $script:side='right';Set-Facing
  $script:collapsed=$false;Set-BubbleState
  $demo.windows=@($single)
  foreach($value in @(0,0.1,6,25,79,99.9,100)){
    $single.remaining=$value;$single.used=100-$value;Set-DemoStatus $demo
    Require-Panel ($u.SoloNumber.Text -eq $value.ToString('0.#')) ('Bad percentage '+$value)
    Require-Panel (($null -ne $u.RingArc.Data) -eq ($value -gt 0)) 'Empty/full ring'
    Test-RenderLayout ('solo-'+$value) 1
  }
  $single.resetsAt=$secs-15;Set-DemoStatus $demo
  Require-Panel ($u.SoloNumber.Text -eq '—' -and !$script:dragon.charmReady) 'Expired quota shown as current'
  Test-RenderLayout 'expired' 1
  $single.resetsAt=$null;$single.remaining=69;$single.used=31
  Set-DemoStatus $demo
  Require-Panel ($u.SoloDateRow.Visibility -eq 'Collapsed' -and $u.SoloCountdown.Text -eq '未提供重置时间') 'Invented a reset'
  $demo.observedAt=$time-185000;Set-DemoStatus $demo
  Require-Panel ($u.Header.Text -eq '上次剩余额度' -and !$script:dragon.charmReady) 'Stale badge'
  $demo.observedAt=$time;$demo.accountVerified=$false;Set-DemoStatus $demo
  Require-Panel (!$script:dragon.charmReady -and $u.PlanName.Text -eq '待确认') 'Unverified reading'
  Set-DemoStatus @{ok=$false;queryOk=$false;windows=@();error='请重新登录'}
  Require-Panel ($u.NoData.Visibility -eq 'Visible' -and $u.EmptyHint.Text -eq '请重新登录' -and !$script:dragon.charmReady) 'Error panel'
  Test-RenderLayout 'unavailable' 1
  $relay=@{source='relay';site='api.relaycore.cn';planLabel='RelayCore';observedAt=$time;ok=$true;queryOk=$true;windows=@();balance=@{kind='wallet';unit='USD';remaining=128.36;today=0.65;total=42.18}}
  Set-DemoStatus $relay
  Require-Panel ($u.RelayPanel.Visibility -eq 'Visible' -and $u.NoData.Visibility -eq 'Collapsed' -and $u.RelayAmount.Text -eq '$128.36') 'Wallet panel'
  Require-Panel ($u.RelayToday.Text -eq '今日 $0.65' -and $u.RelayTotal.Text -eq '累计 $42.18' -and $script:bubbleTooltipText.Text.Contains('当前密钥消费')) 'Key costs'
  Test-RenderLayout 'relay-wallet' 2
  Require-Panel ($u.RelayCache.Visibility -eq 'Collapsed') 'No stats available'
  $relay.balance.stats=@{daily=@{requests=3488;tokens=691963627;hitRate=93.5;read=625000000;write=0;input=43449198;output=23514429};lifetime=@{requests=4230;hitRate=91.3}}
  Set-DemoStatus $relay
  Require-Panel ($u.RelayRate.Text -eq '93.5%' -and $u.RelayCounts.Text.Contains('3,488') -and $u.RelayCounts.Text.Contains('691.96M')) 'Daily cache and traffic'
  Require-Panel ($script:bubbleTooltipText.Text.Contains('625,000,000') -and $script:bubbleTooltipText.Text.Contains('91.3%')) 'Exact cache breakdown'
  Test-RenderLayout 'relay-stats' 2
  $relay.balance.stats.daily.hitRate=0;Set-DemoStatus $relay
  Require-Panel ($u.RelayRate.Text -eq '0.0%') 'No hits'
  $relay.balance.stats.daily.hitRate=$null;Set-DemoStatus $relay
  Require-Panel ($u.RelayRate.Text -eq '—') 'No valid denominator'
  $script:collapsed=$true;Set-BubbleState
  Require-Panel ($u.CharmNumber.Text -eq '$128.36' -and $u.QuotaCharm.Visibility -eq 'Visible' -and $u.CharmBar.Parent.Visibility -eq 'Collapsed') 'Wallet badge'
  Test-RenderLayout 'relay-badge' 2
  $script:collapsed=$false;Set-BubbleState
  $relay.balance.remaining=0;$relay.balance.total=$null;Set-DemoStatus $relay
  Require-Panel ($u.RelayAmount.Text -eq '$0.00' -and $u.RelayTotal.Text -eq '累计 —') 'Zero vs missing'
  $relay.queryOk=$false;$relay.error='刷新失败';Set-DemoStatus $relay
  Require-Panel (!$script:dragon.charmReady -and $u.Header.Text -eq '上次余额') 'Stale wallet'
  Set-DemoStatus @{source='relay';ok=$false;queryOk=$false;windows=@();error='连接失败'}
  Require-Panel ($u.RelayPanel.Visibility -eq 'Collapsed' -and $u.EmptyHint.Text -eq '连接失败') 'Failed wallet'
  Set-DemoStatus $demo
  Require-Panel ($u.RelayPanel.Visibility -eq 'Collapsed' -and $u.CharmBar.Parent.Visibility -eq 'Visible' -and $u.Solo.Visibility -eq 'Visible') 'Back to subscription'
  $script:bubbleMode='quote';$u.QuoteText.Text='先歇一下，我来想办法。'
  Fit-QuoteText;Apply-Scene;Test-RenderLayout 'quote' 2
  Require-Panel ($u.QuoteText.Visibility -eq 'Visible' -and $u.QuotaText.Visibility -eq 'Collapsed') 'Quote mode'
  $script:bubbleMode='quota';Apply-Scene
  $demo.accountVerified=$true;$single.resetsAt=$secs+515321;$single.remaining=78;$single.used=22
  Set-DemoStatus $demo
  foreach($cs in @(0.6,1.0,1.4,2.5)){
    foreach($bs in @(0.6,1.0,1.4,2.5)){
      foreach($dirFacing in @('left','right')){
        $script:side=$dirFacing;$script:scale=$cs;$script:bubbleScale=$bs
        Set-Appearance
        $script:collapsed=$false;Set-BubbleState;Test-RenderLayout ''
        $point=$u.SoloDateRow.TranslatePoint([Windows.Point]::new(0,$u.SoloDateRow.ActualHeight),$u.Root)
        Require-Panel ($point.Y -lt [Windows.Controls.Canvas]::GetTop($u.Girl)) 'Date overlaps the character'
        $rel=$u.Refresh.TranslatePoint([Windows.Point]::new(13,13),$u.Bubble)
        Require-Panel ($u.BubbleShape.Data.FillContains($rel)) 'Refresh escaped the card'
        $script:collapsed=$true;Set-BubbleState;Test-RenderLayout ''
        $p=$u.QuotaCharm.TranslatePoint([Windows.Point]::new(0,0),$u.Root)
        $end=$u.QuotaCharm.TranslatePoint([Windows.Point]::new($u.QuotaCharm.ActualWidth,$u.QuotaCharm.ActualHeight),$u.Root)
        Require-Panel ([Math]::Min($p.X,$end.X) -ge 0 -and [Math]::Max($p.X,$end.X) -le 350 -and $p.Y -gt 0 -and $end.Y -lt 350) "Badge escaped the canvas $cs/$bs $dirFacing $p $end visible=$($u.QuotaCharm.Visibility) size=$($u.QuotaCharm.ActualWidth)x$($u.QuotaCharm.ActualHeight) real=$($u.QuotaCharm.LayoutTransform.ScaleX)"
      }
    }
  }
  'PASS: '+$script:checks+' application checks, '+($present -join ', ')+', fixed / auto, click areas, thresholds, stable metadata and 32 layouts'
}finally{
  if($script:window){$script:window.Close()}
  $testPath=[IO.Path]::GetFullPath($dir)
  $testBase=[IO.Path]::GetFullPath([IO.Path]::GetTempPath()).TrimEnd('\')+'\'
  if($testPath.StartsWith($testBase,[StringComparison]::OrdinalIgnoreCase) -and [IO.Path]::GetFileName($testPath) -match '^dragon-panel-test-[a-f0-9]{32}$'){
    Remove-Item -LiteralPath $testPath -Recurse -Force
  }
}
