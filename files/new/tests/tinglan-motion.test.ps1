param([string]$TestRoot=$PSScriptRoot)
$ErrorActionPreference='Stop'
# No installed state, audio, quota or session access in this fixture.
$widgetBase=Split-Path $TestRoot -Parent
$fixture=Join-Path ([IO.Path]::GetTempPath()) ('tinglan-check-'+[guid]::NewGuid().ToString('N'))
$null=[IO.Directory]::CreateDirectory($fixture)
$cfgPath=Join-Path $fixture 'installation.json'
$script:checks=0
function Assert-Tinglan($Condition,[string]$Detail){
  if(!$Condition){throw $Detail}
  $script:checks++
}
function Invoke-Frames([int]$Millis){
  $dispatch=[Windows.Threading.DispatcherFrame]::new()
  $halt=[Windows.Threading.DispatcherTimer]::new()
  $halt.Interval=[TimeSpan]::FromMilliseconds($Millis)
  $halt.Tag=$dispatch
  $halt.Add_Tick({param($sender,$event)$sender.Stop();$sender.Tag.Continue=$false})
  $halt.Start()
  [Windows.Threading.Dispatcher]::PushFrame($dispatch)
}
function Read-FrameHash($Image){
  $buffer=New-Object byte[] ($Image.PixelWidth*$Image.PixelHeight*4)
  $Image.CopyPixels($buffer,$Image.PixelWidth*4,0)
  $sha=[Security.Cryptography.SHA256]::Create()
  try{return [BitConverter]::ToString($sha.ComputeHash($buffer))}finally{$sha.Dispose()}
}
try{
  $utf8=[Text.UTF8Encoding]::new($false)
  [IO.File]::WriteAllText($cfgPath,(@{appDir=$widgetBase;dataDir=$fixture;version='1.3.6'}|ConvertTo-Json),$utf8)
  [IO.File]::WriteAllText((Join-Path $fixture 'settings.json'),'{"layoutVersion":2,"scale":1,"bubbleScale":1,"characterId":"gpt-dragon"}',$utf8)
  $code=[IO.File]::ReadAllText((Join-Path $widgetBase 'widget.ps1'),[Text.Encoding]::UTF8)
  $cut=$code.IndexOf('if($CheckOnly){$hostWindow=')
  if($cut -lt 0){throw 'Test prefix was not found'}
  $code=$code.Substring(0,$cut)
  $hook='$script:configPath=Join-Path $script:appDir ''installation.json'''
  if(!$code.Contains($hook)){throw 'Could not isolate the test configuration'}
  $code=$code.Replace($hook,'$script:configPath=$cfgPath')
  . ([scriptblock]::Create($code)) -AppDir $widgetBase
  Assert-Tinglan ($script:dataDir -eq $fixture) 'Test isolation'
  Initialize-WidgetUpdater
  Initialize-WidgetSettingsMenu
  $win=$script:window
  $win.Opacity=0;$win.Left=-9100;$win.Top=-9000;$win.ShowActivated=$false
  $win.Show()
  $script:dragonLive=$true
  $u=$script:ui
  $avg=0
  foreach($level in $script:dragonLevels.Keys){
    $script:dragonAuto=$true;Set-DragonReading ('chat|'+$level)
    Sync-TinglanPlayer
    $win.UpdateLayout()
    Assert-Tinglan ($null -ne $script:tinglan -and $script:tinglan.Form -eq $level) ('Load '+$level+' '+$script:motionError)
    Assert-Tinglan ($script:tinglan.Running -and $u.Girl.Source -is [Windows.Media.Imaging.WriteableBitmap]) 'Live texture not bound'
    $first=Read-FrameHash $u.Girl.Source
    Invoke-Frames 315
    $second=Read-FrameHash $u.Girl.Source
    Assert-Tinglan (!$script:tinglan.Error -and $script:tinglan.Frames -gt 2 -and $first -ne $second) ('Motion stuck '+$level+' '+$script:tinglan.Error)
    $center=$u.Girl.TranslatePoint([Windows.Point]::new(($u.Girl.ActualWidth/2),($u.Girl.ActualHeight/2)),$u.Root)
    $air=$u.Girl.TranslatePoint([Windows.Point]::new(1,1),$u.Root)
    Assert-Tinglan ((Test-GirlAlpha $center) -and !(Test-GirlAlpha $air)) 'Animated alpha hit testing'
    $profile=[Tinglan.Portrait]::new($script:bitmap,$level,320)
    $profile.Advance(.05,-1,.5,$true,0)
    $profile.Advance(.13,-1,.5,$true,1)
    Assert-Tinglan ($profile.Yaw -lt 0 -and $profile.Hit(.5,.5) -and !$profile.Hit(.001,.001)) 'Left / transparent pixel'
    Assert-Tinglan (($level -eq 'low' -and $profile.Blink -eq 0) -or ($level -ne 'low' -and $profile.Blink -eq 1)) 'Lid limit'
    foreach($i in 1..20){$profile.Advance(.03,1,-.5,$true,0)}
    Assert-Tinglan ($profile.Yaw -gt 0 -and $profile.LookX -gt 0 -and [math]::Abs($profile.LockEnd) -lt 80) 'Pointer tracking / spring bound'
    $profile.Tap()
    $peak=0
    foreach($i in 1..15){$profile.Advance(.025,0,0,$false,-1);$peak=[Math]::Max([double]$peak,$profile.Blink)}
    Assert-Tinglan (($level -eq 'low' -and $peak -eq 0) -or ($level -ne 'low' -and $peak -gt .95)) 'Touch response'
    $avg+=$script:tinglan.AverageRenderMs
    'Stage '+$level+' / '+$script:tinglan.Frames+' real frames / '+$script:tinglan.AverageRenderMs+' ms last average'
  }
  $win.Hide()
  $paused=$script:tinglan.Frames
  Invoke-Frames 240
  Assert-Tinglan (!$script:tinglan.Running -and $script:tinglan.Frames -eq $paused) 'Hidden window continued rendering'
  $win.Show();Invoke-Frames 245
  Assert-Tinglan ($script:tinglan.Running -and $script:tinglan.Frames -gt $paused) 'Show did not resume'
  $toggle=$script:settingsMenuUi.DragonMotion
  $toggle.IsChecked=$false;$toggle.RaiseEvent([Windows.RoutedEventArgs]::new([Windows.Controls.MenuItem]::ClickEvent))
  Assert-Tinglan (!$script:tinglan.Running -and $u.Girl.Source -eq $script:bitmap) 'Pause did not restore the static illustration'
  $saved=[IO.File]::ReadAllText($settingsFile)|ConvertFrom-Json
  Assert-Tinglan ($saved.dragonMotion -eq $false -and $saved.dragonAuto -eq $true) 'Saved motion preference'
  $toggle.IsChecked=$true;$toggle.RaiseEvent([Windows.RoutedEventArgs]::new([Windows.Controls.MenuItem]::ClickEvent))
  Invoke-Frames 125
  Assert-Tinglan ($script:tinglan.Running) 'Manual resume failed'
  $script:widgetMusic=@{enabled=$true};Sync-TinglanPlayer
  Assert-Tinglan (!$script:tinglan.Running -and $u.Girl.Source -eq $script:bitmap) 'Music must have one owner'
  $script:widgetMusic=$null;Sync-TinglanPlayer
  Assert-Tinglan ($script:tinglan.Running) 'Music release did not resume'
  $script:scale=2;Set-Appearance;Sync-TinglanPlayer
  Assert-Tinglan ($u.Girl.Source.PixelWidth -ge 450) 'HiDPI resolution cap'
  $null=Set-WidgetCharacter 'gpt-dragon'
  Assert-Tinglan (!$script:tinglan.Enabled -and !$script:dragonAuto -and $u.Girl.Source -eq $script:bitmap) 'Legacy/custom image isolation'
  'PASS: '+$script:checks+' motion tests, seven rigs, native clock and cost, touch, manual override, alpha, hide/resume, music handoff and legacy isolation'
}finally{
  if($script:tinglan){$script:tinglan.Dispose()}
  if($script:window){$script:window.Close()}
  $path=[IO.Path]::GetFullPath($fixture)
  $temp=[IO.Path]::GetFullPath([IO.Path]::GetTempPath()).TrimEnd('\')+'\'
  if($path.StartsWith($temp,[StringComparison]::OrdinalIgnoreCase) -and [IO.Path]::GetFileName($path) -match '^tinglan-check-[a-f0-9]{32}$'){
    Remove-Item -LiteralPath $path -Recurse -Force
  }
}
