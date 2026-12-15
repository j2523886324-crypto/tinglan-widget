param([string]$TestRoot=$PSScriptRoot)
$ErrorActionPreference='Stop'
Add-Type -AssemblyName PresentationCore,WindowsBase,System
$script:appDir=Split-Path $TestRoot -Parent
$dir=Join-Path ([IO.Path]::GetTempPath()) ('tinglan-audio-test-'+[guid]::NewGuid().ToString('N'))
$null=[IO.Directory]::CreateDirectory($dir)
$script:dataDir=$dir
. ([scriptblock]::Create([IO.File]::ReadAllText((Join-Path $appDir 'runtime\audio.ps1'),[Text.Encoding]::UTF8)))
. ([scriptblock]::Create([IO.File]::ReadAllText((Join-Path $appDir 'runtime\dragon.ps1'),[Text.Encoding]::UTF8)))
function Update-WidgetSettingsMenu {}
function Show-WidgetAudioError([string]$Message){throw $Message}
function Save-Settings {$script:lastTone=$script:dragonTone}
$script:count=0
function Check-Audio($Value,[string]$Message){if(!$Value){throw $Message};$script:count++}
function Advance-Sound([int]$Ms){
  $frame=[Windows.Threading.DispatcherFrame]::new()
  $timer=[Windows.Threading.DispatcherTimer]::new()
  $timer.Tag=$frame;$timer.Interval=[TimeSpan]::FromMilliseconds($Ms)
  $timer.Add_Tick({param($sender,$event)$sender.Stop();$sender.Tag.Continue=$false})
  $timer.Start();[Windows.Threading.Dispatcher]::PushFrame($frame)
}
try{
  # Mute only copies sent to this isolated player's playback queue.
  $script:factory=${function:New-WidgetAudioClip}
  function New-WidgetAudioClip([string]$Path,[double]$Volume){& $script:factory $Path 0.0}
  $script:soundOn=$true;$script:soundVolume=.9;$script:dragonTone='jade'
  Initialize-WidgetAudio $appDir $dir
  foreach($tone in @('jade','water','classic','jade')){
    Select-TinglanTone $tone
    $active=$script:gptNiangAudio
    $s=Get-WidgetAudioStatus
    Check-Audio ($s.ready -and $s.theme -eq $tone -and $s.press.active -and $s.release.active) 'Selection'
    Check-Audio ($s.volume -eq .9 -and $script:lastTone -eq $tone) 'Volume retention or preference error'
    $period=($active.Duration+$active.ReleaseGap+(Get-WidgetWaveSeconds $active.ReleasePath))
    if($tone -eq 'classic'){
      Check-Audio ([math]::Abs($period-.350) -lt .001) 'Classic timing changed'
    }else{
      Check-Audio ($period -lt .242 -and $active.Duration -lt .05) 'Click too long'
      foreach($slot in @('press','release')){
        $wav=Read-WidgetPcmWave $active[$slot+'Path']
        $peak=0
        for($i=$wav.Offset;$i -lt $wav.Offset+$wav.Length;$i+=2){$peak=[math]::Max($peak,[math]::Abs([int][BitConverter]::ToInt16($wav.Bytes,$i)))}
        Check-Audio ($peak -gt 2500 -and $peak -lt 4700) 'Unexpected peak'
        Check-Audio ([BitConverter]::ToInt16($wav.Bytes,$wav.Offset) -eq 0 -and [BitConverter]::ToInt16($wav.Bytes,($wav.Offset+$wav.Length-2)) -eq 0) 'Unsafe endpoints'
      }
    }
    foreach($click in 1..15){Play-WidgetPressSound;Play-WidgetReleaseSound;Advance-Sound 3}
    Advance-Sound ([int][math]::Ceiling(($active.Duration+$active.ReleaseGap+.065)*1000))
    Check-Audio ($active.ReleasePlayed -and !$active.PendingRelease -and !$active.Timer.IsEnabled) 'Rapid-click tail'
    Play-WidgetPressSound;Advance-Sound 230;Play-WidgetReleaseSound
    Check-Audio ($active.ReleasePlayed -and !$active.PendingRelease) 'Long press'
    $script:soundOn=$false;Play-WidgetPressSound;Play-WidgetReleaseSound
    Check-Audio (!$active.Timer.IsEnabled -and !$active.Pressing) 'Mute'
    $script:soundOn=$true
  }
  Set-WidgetAudioMode 'custom'
  $custom=Get-WidgetAudioStatus
  Check-Audio ($custom.mode -eq 'custom' -and !$custom.press.active -and !$custom.release.active) 'Silent custom slots were changed'
  Select-TinglanTone 'water'
  Check-Audio ((Get-WidgetAudioStatus).theme -eq 'water') 'Return to built-in tone'
  "PASS: $script:count sound checks including short taps, drag hold, repeated presses, mute, original timing, sample peaks, volume and custom slots"
}finally{
  Close-WidgetAudio
  $path=[IO.Path]::GetFullPath($dir)
  $temp=[IO.Path]::GetFullPath([IO.Path]::GetTempPath()).TrimEnd('\')+'\'
  if($path.StartsWith($temp,[StringComparison]::OrdinalIgnoreCase) -and [IO.Path]::GetFileName($path) -match '^tinglan-audio-test-[a-f0-9]{32}$'){
    Remove-Item -LiteralPath $path -Recurse -Force
  }
}
