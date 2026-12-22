param([ValidateSet('Apply','Restore','Check')][string]$Mode='Check')
# Local patch for GPT-Niang 1.3.6, current Windows user only. No elevation,
# autostart registration, downloads, global policy changes or forced exits.
$ErrorActionPreference='Stop'
$base=Join-Path $env:USERPROFILE 'AppData\Local'
$root=Join-Path $base 'Programs\GPTNiangUsage\gpt-niang-usage'
$state=Join-Path $base 'GPTNiangUsage\state'
$index=Join-Path $PSScriptRoot 'checksums.json'
function Read-LocalObject([string]$Path) {
  return [IO.File]::ReadAllText($Path,[Text.Encoding]::UTF8)|ConvertFrom-Json
}
function Read-OptionalStatus([string]$Name){
  try{return Read-LocalObject (Join-Path $state $Name)}catch{return $null}
}
function Hash-Of([string]$Path){
  if(![IO.File]::Exists($Path)){return ''}
  return (Get-FileHash -LiteralPath $Path -Algorithm SHA256).Hash
}
function Require-Child([string]$Parent,[string]$Relative){
  $full=[IO.Path]::GetFullPath((Join-Path $Parent $Relative))
  $safe=[IO.Path]::GetFullPath($Parent).TrimEnd('\')+'\'
  if(!$full.StartsWith($safe,[StringComparison]::OrdinalIgnoreCase)){throw '路径超出挂件目录。'}
  $cursor=$full
  while($cursor -and $cursor.Length -ge $safe.Length-1){
    if([IO.File]::Exists($cursor) -or [IO.Directory]::Exists($cursor)){
      if(([IO.File]::GetAttributes($cursor) -band [IO.FileAttributes]::ReparsePoint) -ne 0){throw "挂件目录中存在链接，已停止。$cursor"}
    }
    $cursor=[IO.Path]::GetDirectoryName($cursor)
  }
  return $full
}
function Test-WidgetReady($Presence){
  if(!$Presence -or !$Presence.pid -or !$Presence.at){return $false}
  return ([Math]::Abs([DateTimeOffset]::UtcNow.ToUnixTimeMilliseconds()-[long]$Presence.at) -lt 12000)
}
function Request-WidgetRestart($Previous,[bool]$WantNew) {
  $path=Require-Child $state 'stop.flag'
  if([IO.File]::Exists($path)){throw '挂件已有退出请求。'}
  # This is the same graceful exit flag used by the shipped control.mjs.
  $flag=[IO.File]::Open($path,[IO.FileMode]::CreateNew,[IO.FileAccess]::Write,[IO.FileShare]::Read)
  try{$bytes=[Text.Encoding]::ASCII.GetBytes('stop');$flag.Write($bytes,0,$bytes.Length)}finally{$flag.Dispose()}
  $watch=[Diagnostics.Stopwatch]::StartNew()
  while($watch.Elapsed.TotalSeconds -lt 45){
    Start-Sleep -Milliseconds 450
    $p=Read-OptionalStatus 'presence.json'
    if(!(Test-WidgetReady $p) -or $p.pid -eq $Previous.pid){continue}
    $new=[bool]$p.character.PSObject.Properties['followQuota']
    if($new -ne $WantNew){continue}
    if($WantNew -and $Previous.visible -and !$p.visible -and $watch.Elapsed.TotalSeconds -lt 18){continue}
    if($WantNew -and $p.visible -and $p.character.followQuota -and !$p.character.quotaForm -and $watch.Elapsed.TotalSeconds -lt 21){continue}
    if($WantNew -and $p.visible -and $p.character.motion.enabled -and $p.character.id -like 'tinglan-*' -and !(($p.character.motion.frames -gt 2) -and $p.character.motion.running)){continue}
    return $p
  }
  $manager=Read-OptionalStatus 'supervisor-status.json'
  $pref=Read-OptionalStatus 'settings.json'
  if($manager.paused -or ($manager.visibleWindows -eq 0 -and $pref.followHost)){return $null}
  throw '挂件未在预期时间内恢复运行。'
}
if((Hash-Of $index) -ne 'ED11BADAD141F5EAD0E114DF04879C7B9270A6E37CAEA01CE616CD6CDDE53701'){throw '校验清单与本补丁不匹配。'}
$config=Read-LocalObject (Require-Child $root 'installation.json')
if($config.version -ne '1.3.6' -or $config.appDir -ine $root -or $config.dataDir -ine $state){throw '此包仅适用于当前用户原路径下的 GPT 娘 1.3.6。没有修改任何文件。'}
$changed=[Collections.Generic.List[object]]::new()
$planned=[Collections.Generic.List[object]]::new()
$wantNew=($Mode -ne 'Restore')
$rows=Read-LocalObject $index
if($Mode -eq 'Restore'){[array]::Reverse($rows)}
foreach($r in $rows){
  $to=Require-Child $root $r.path
  $source=Require-Child (Join-Path $PSScriptRoot 'new') $r.path
  $orig=Require-Child (Join-Path $PSScriptRoot 'original') $r.path
  if((Hash-Of $source) -ne $r.new -or (Hash-Of $orig) -ne $r.orig){throw ('补丁文件校验失败。'+$r.path)}
  $have=Hash-Of $to
  if($have -ne $r.orig -and $have -ne $r.new -and !($r.prior -and $have -eq $r.prior)){throw ('检测到其他版本或本地改动，已保留现有文件。'+$r.path)}
  $target=if($wantNew){$r.new}else{$r.orig}
  if($have -eq $target){continue}
  $from=if($wantNew){$source}else{$orig}
  $planned.Add([pscustomobject]@{Relative=$r.path;To=$to;From=$from;Old=$have;Expected=$target;Backup=''})
}
"校验通过。共 $($rows.Count) 个文件，应用本次选择需要更新 $($planned.Count) 个。"
if($Mode -eq 'Check' -or $planned.Count -eq 0){return}
$presence=Read-OptionalStatus 'presence.json'
$manager=Read-OptionalStatus 'supervisor-status.json'
$restart=(Test-WidgetReady $presence) -and $manager.widgetRunning -and !$manager.paused
if($restart -and ($presence.character.galleryOpen -or $presence.sizing.preview -or $presence.music.enabled)){
  throw '挂件正在调节大小、浏览图库或播放音乐律动。请先结束该操作，再应用补丁。'
}
$backupRoot=Require-Child $base ('GPTNiangUsage\TinglanBackups\'+[DateTime]::Now.ToString('yyyyMMdd-HHmmss')+'-'+[guid]::NewGuid().ToString('N').Substring(0,8))
$null=[IO.Directory]::CreateDirectory($backupRoot)
try{
  foreach($step in $planned){
    if((Hash-Of $step.To) -ne $step.Old){throw ('文件刚刚被其他程序修改。'+$step.Relative)}
    $step.Backup=Require-Child $backupRoot $step.Relative
    $null=[IO.Directory]::CreateDirectory([IO.Path]::GetDirectoryName($step.Backup))
    $null=[IO.Directory]::CreateDirectory([IO.Path]::GetDirectoryName($step.To))
    if(!$step.Expected){
      # Archive only files with this package's exact hash. Do not remove user files.
      [IO.File]::Move($step.To,$step.Backup)
    }else{
      $draft=$step.To+'.'+[guid]::NewGuid().ToString('N')+'.pending'
      [IO.File]::Copy($step.From,$draft,$false)
      if((Hash-Of $draft) -ne $step.Expected){throw ('复制校验失败。'+$step.Relative)}
      try{
        if($step.Old){[IO.File]::Replace($draft,$step.To,$step.Backup,$true)}
        else{[IO.File]::Move($draft,$step.To)}
      }finally{
        if([IO.File]::Exists($draft)){[IO.File]::Move($draft,$step.Backup+'.unused')}
      }
    }
    $changed.Add($step)
    if((Hash-Of $step.To) -ne $step.Expected){throw ('写入校验失败。'+$step.Relative)}
  }
  if($restart){
    $running=Request-WidgetRestart $presence $wantNew
    if($running){
      [pscustomobject]@{Result=$Mode;Character=$running.character.id;QuotaForm=$running.character.quotaForm;Source=$running.character.quotaSource;Animation=$running.character.motion.running;Frames=$running.character.motion.frames;Visible=$running.visible} | Format-List
    }
  }
  if($wantNew){'已应用听澜动态挂件。'}else{'已恢复原版挂件。'}
  "原有文件备份在 $backupRoot"
}catch{
  $failure=$_.Exception.Message
  $reversed=$changed.ToArray();[array]::Reverse($reversed)
  foreach($step in $reversed){
    if((Hash-Of $step.To) -ne $step.Expected){continue}
    $hold=$step.Backup+'.not-applied'
    if($step.Old){
      if([IO.File]::Exists($step.To)){[IO.File]::Replace($step.Backup,$step.To,$hold,$true)}
      else{[IO.File]::Move($step.Backup,$step.To)}
    }else{[IO.File]::Move($step.To,$hold)}
  }
  $p=Read-OptionalStatus 'presence.json'
  if($restart -and (Test-WidgetReady $p) -and $p.pid -ne $presence.pid){
    try{$null=Request-WidgetRestart $p (!$wantNew)}catch{}
  }
  throw ('操作未完成，已回退本次写入。'+$failure)
}
