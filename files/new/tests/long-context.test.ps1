$ErrorActionPreference='Stop'
$base=Split-Path $PSScriptRoot -Parent
$dir=Join-Path $env:TEMP ('dragon-context-'+[guid]::NewGuid().ToString('N'))
$null=New-Item -ItemType Directory -Path $dir
$cfgPath=Join-Path $dir 'installation.json'
@{appDir=$base;dataDir=$dir;version='1.3.6';nodePath=(Get-Command node.exe).Source}|ConvertTo-Json|Set-Content $cfgPath -Encoding UTF8
$code=[IO.File]::ReadAllText("$base\widget.ps1")
$code=$code.Substring(0,$code.IndexOf('if($CheckOnly){$hostWindow='))
$hook='$script:configPath=Join-Path $script:appDir ''installation.json'''
if(!$code.Contains($hook)){throw 'fixture mismatch'}
$code=$code.Replace($hook,'$script:configPath=$cfgPath')
. ([scriptblock]::Create($code)) -AppDir $base
if($script:dataDir -ne $dir){throw 'bad isolation'}
$u=$script:ui;$time=[DateTimeOffset]::UtcNow.ToUnixTimeMilliseconds()
@{source='relay';site='example.invalid';ok=$true;queryOk=$true;observedAt=$time;balance=@{unit='USD';remaining=48.73}}|ConvertTo-Json|Set-Content "$dir\status.json" -Encoding UTF8
$rows=@(@{id=[guid]::NewGuid().ToString();title='A';at=$time;input=320000;idle=$false},@{id=[guid]::NewGuid().ToString();title='B';at=$time;input=370000;idle=$true})
$file=Join-Path $dir 'long-context.json'
@{site='example.invalid';threshold=272000;at=$time;items=$rows}|ConvertTo-Json -Depth 4|Set-Content $file -Encoding UTF8
Update-Quota
$script:collapsed=$true
Click-Character
if(!$script:collapsed){throw 'character expanded quota'}
$link=New-HandoffLink 'C:\测试 & 项目' 'C:\测试\交接.json' 'A & B'
$psi=[Diagnostics.ProcessStartInfo]@{FileName=$link;UseShellExecute=$true}
if(!$psi.FileName.StartsWith('codex://threads/new?path=') -or $link.Split('&').Count -ne 2 -or ![Uri]::UnescapeDataString($link).Contains('A & B')){throw 'bad link'}
if($u.LongTitle.Text -ne 'A' -or $u.LongHandoff.IsEnabled -or $u.QuotaCharm.Height -ne 118){throw 'running'}
$u.LongNext.RaiseEvent([Windows.RoutedEventArgs]::new([Windows.Controls.Button]::ClickEvent))
if($u.LongTitle.Text -ne 'B' -or !$u.LongHandoff.IsEnabled -or $u.LongHandoff.Tag.id -ne $rows[1].id){throw 'switch'}
# A fake site and random id must be rejected before starting Codex.
$u.LongHandoff.RaiseEvent([Windows.RoutedEventArgs]::new([Windows.Controls.Button]::ClickEvent))
if(!$script:dragon.job.WaitForExit(6000)){throw 'helper timeout'}
Update-Quota
if($u.LongHandoff.Content -ne '状态已变，请重试'){throw ('helper: '+$u.LongHandoff.Content)}
$script:dragon.until=0
Remove-Item -LiteralPath $file
Update-Quota
if($u.LongPanel.Visibility -ne 'Collapsed' -or $u.QuotaCharm.Height -ne 38){throw 'restore'}
'PASS running, selection, idle, rejected wrong target, restore'
