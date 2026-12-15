param([string]$Package=(Split-Path -Parent $PSScriptRoot))
$ErrorActionPreference='Stop'
$testUser=Join-Path $PSScriptRoot ('fixture-'+[guid]::NewGuid().ToString('N'))
$base=Join-Path $testUser 'AppData\Local'
$app=Join-Path $base 'Programs\GPTNiangUsage\gpt-niang-usage'
$state=Join-Path $base 'GPTNiangUsage\state'
$null=[IO.Directory]::CreateDirectory($app)
$null=[IO.Directory]::CreateDirectory($state)
Copy-Item -Path (Join-Path $Package 'files\original\*') -Destination $app -Recurse
[IO.File]::WriteAllText((Join-Path $app 'installation.json'),(@{version='1.3.6';appDir=$app;dataDir=$state}|ConvertTo-Json))
$marker=Join-Path $state 'settings.json'
[IO.File]::WriteAllText($marker,'{"unchanged":true}')
$program=Join-Path $Package 'files\Deploy.ps1'
function Verify-Files([string]$Side){
  $list=Get-Content -LiteralPath (Join-Path $Package 'files\checksums.json') -Raw -Encoding UTF8|ConvertFrom-Json
  foreach($item in $list){
    $target=Join-Path $app $item.path
    if($item.$Side){
      if((Get-FileHash -LiteralPath $target).Hash -ne $item.$Side){throw ('Mismatch '+$target)}
    }else{
      if(Test-Path -LiteralPath $target){throw ('Unexpected residue '+$target)}
    }
  }
}
$previous=$env:USERPROFILE
try{
  $env:USERPROFILE=$testUser
  & $program -Mode Check
  Verify-Files orig
  & $program -Mode Apply
  Verify-Files new
  & $program -Mode Apply
  Verify-Files new
  & $program -Mode Restore
  Verify-Files orig
  $lock=[IO.File]::Open((Join-Path $app 'widget.xaml'),[IO.FileMode]::Open,[IO.FileAccess]::Read,[IO.FileShare]::Read)
  $failed=$false
  try{& $program -Mode Apply}catch{$failed=$true;"Expected locked write: "+$_.Exception.Message}finally{$lock.Dispose()}
  if(!$failed){throw 'Locked destination did not force a transaction rollback.'}
  Verify-Files orig
  [IO.File]::AppendAllText((Join-Path $app 'widget.ps1'),"# local edits")
  $failed=$false
  try{& $program -Mode Apply}catch{$failed=$true;"Expected conflict: "+$_.Exception.Message}
  if(!$failed){throw 'Did not preserve unrelated user edits'}
  if([IO.File]::ReadAllText($marker) -ne '{"unchanged":true}'){throw 'Settings changed'}
  "PASS: isolated preflight, apply twice, exact rollback, write failure and conflict protection"
}finally{
  $env:USERPROFILE=$previous
  $safe=[IO.Path]::GetFullPath($PSScriptRoot).TrimEnd('\')+'\'
  $resolved=[IO.Path]::GetFullPath($testUser)
  if($resolved.StartsWith($safe,[StringComparison]::OrdinalIgnoreCase) -and [IO.Path]::GetFileName($resolved) -match '^fixture-[a-f0-9]{32}$'){
    Remove-Item -LiteralPath $resolved -Recurse -Force
  }
}
