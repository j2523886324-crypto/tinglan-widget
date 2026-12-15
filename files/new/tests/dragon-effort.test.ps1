param([string]$TestRoot=$PSScriptRoot)
$ErrorActionPreference='Stop'
# A self-contained test index with NO prompts, tokens, identifiers from the
# client, or access to real session state. It also exercises Unicode paths.
$base=Join-Path ([IO.Path]::GetTempPath()) ('dragon-effort-test-'+[Guid]::NewGuid().ToString('N'))
$fixture=Join-Path $base '龙娘 试验'
$null=[IO.Directory]::CreateDirectory($fixture)
$src=Join-Path (Split-Path $TestRoot -Parent) 'runtime\dragon-effort.cs'
Add-Type -TypeDefinition ([IO.File]::ReadAllText($src,[Text.Encoding]::UTF8))
Add-Type -TypeDefinition @'
using System;
using System.Text;
using System.Runtime.InteropServices;
public static class DragonFixture {
    [DllImport("winsqlite3.dll",CallingConvention=CallingConvention.Cdecl)] static extern int sqlite3_open_v2(byte[] path, out IntPtr db, int flags, IntPtr vfs);
    [DllImport("winsqlite3.dll",CallingConvention=CallingConvention.Cdecl)] static extern int sqlite3_close(IntPtr db);
    [DllImport("winsqlite3.dll",CallingConvention=CallingConvention.Cdecl)] static extern int sqlite3_exec(IntPtr db,byte[] sql,IntPtr fn,IntPtr arg,IntPtr err);
    public static void Run(string path,string sql) {
        IntPtr db=IntPtr.Zero;
        try {
            int rc=sqlite3_open_v2(Encoding.UTF8.GetBytes(path+"\0"),out db,6,IntPtr.Zero);
            if(rc!=0) throw new Exception("fixture open "+rc);
            rc=sqlite3_exec(db,Encoding.UTF8.GetBytes(sql+"\0"),IntPtr.Zero,IntPtr.Zero,IntPtr.Zero);
            if(rc!=0) throw new Exception("fixture write "+rc);
        } finally { if(db!=IntPtr.Zero) sqlite3_close(db); }
    }
}
'@
$script:count=0
function Assert-Reading([string]$Expected) {
  $read.Request()
  $watch=[Diagnostics.Stopwatch]::StartNew()
  while($read.Busy -and $watch.ElapsedMilliseconds -lt 3000){Start-Sleep -Milliseconds 5}
  if($read.Busy -or $read.Result -ne $Expected){throw ("Wanted "+$Expected+", got "+$read.Result)}
  $script:count++
}
try{
  $db=Join-Path $fixture 'state_10.sqlite'
  $config=Join-Path $fixture 'config.toml'
  $read=[DragonEffortReader]::new($fixture)
  $now=[DateTimeOffset]::UtcNow.ToUnixTimeMilliseconds()
  $at=$now-500000
  $utf8=[Text.UTF8Encoding]::new($false)
  [IO.File]::WriteAllText($config,"[profile]"+[Environment]::NewLine+'model_reasoning_effort = "max"',$utf8)
  Assert-Reading ''
  [IO.File]::WriteAllText($config,'model_reasoning_effort = "medium" # default',$utf8)
  [IO.File]::SetLastWriteTimeUtc($config,[DateTime]::UtcNow.AddDays(-1))
  Assert-Reading 'config|medium'
  $sql=@"
CREATE TABLE threads(id TEXT PRIMARY KEY,archived INTEGER, source TEXT, originator TEXT, thread_source TEXT, reasoning_effort TEXT, recency_at_ms INTEGER, updated_at_ms INTEGER);
INSERT INTO threads VALUES('active',0,'vscode','Codex Desktop','user','low',$at,$at);
INSERT INTO threads VALUES('streaming',0,'vscode','Codex Desktop','user','xhigh',$at-2000,$at+4000);
INSERT INTO threads VALUES('agent',0,'vscode','Codex Desktop','agent','max',$at+7000,$at+7000);
INSERT INTO threads VALUES('other',0,'vscode','VS Code','user','high',$at+8000,$at+8000);
INSERT INTO threads VALUES('cli',0,'cli','codex','user','ultra',$at+9000,$at+9000);
INSERT INTO threads VALUES('gone',1,'vscode','Codex Desktop','user','low',$at+10000,$at+10000);
"@
  [DragonFixture]::Run($db,$sql)
  [DragonFixture]::Run((Join-Path $fixture 'state_9.sqlite'),$sql+"UPDATE threads SET reasoning_effort='max';")
  Assert-Reading 'chat|low'
  foreach($level in @('none','minimal','low','medium','high','xhigh','max','ultra','persistent')){
    [DragonFixture]::Run($db,("UPDATE threads SET reasoning_effort='"+$level+"' WHERE id='active';"))
    $expected=if($level -in 'none','minimal'){'low'}else{$level}
    Assert-Reading ('chat|'+$expected)
  }
  [DragonFixture]::Run($db,"UPDATE threads SET updated_at_ms=$now WHERE id='streaming';")
  Assert-Reading 'chat|persistent'
  [IO.File]::WriteAllText($config,'model_reasoning_effort = "medium" # unrelated change',$utf8)
  Assert-Reading 'chat|persistent'
  [IO.File]::WriteAllText($config,"model_reasoning_effort = 'max'",$utf8)
  Assert-Reading 'config|max'
  [DragonFixture]::Run($db,"UPDATE threads SET recency_at_ms=$now+100000 WHERE id='streaming';")
  Assert-Reading 'chat|xhigh'
  $hash=(Get-FileHash -LiteralPath $db).Hash
  foreach($i in 1..5){Assert-Reading 'chat|xhigh'}
  if((Get-FileHash -LiteralPath $db).Hash -ne $hash){throw 'Reader wrote to SQLite'}
  [IO.File]::Move($db,($db+'.fixture'))
  [IO.File]::Move((Join-Path $fixture 'state_9.sqlite'),(Join-Path $fixture 'state_9.fixture'))
  Assert-Reading 'saved|xhigh'
  [IO.File]::Move(($db+'.fixture'),$db)
  Assert-Reading 'chat|xhigh'
  $empty=Join-Path $base 'old'
  $null=[IO.Directory]::CreateDirectory($empty)
  [DragonFixture]::Run((Join-Path $empty 'state_1.sqlite'),"CREATE TABLE threads(archived INTEGER,source TEXT,created_at INTEGER,reasoning_effort TEXT);INSERT INTO threads VALUES(0,'vscode',100,'high');")
  $read=[DragonEffortReader]::new($empty)
  Assert-Reading 'chat|high'
  'PASS: '+$script:count+' native effort reads, config and schema fallback, recency, Unicode, simultaneous chat, picker change, archived and agent exclusion, no DB edits'
}finally{
  $path=[IO.Path]::GetFullPath($base)
  $temp=[IO.Path]::GetFullPath([IO.Path]::GetTempPath()).TrimEnd('\')+'\'
  if($path.StartsWith($temp,[StringComparison]::OrdinalIgnoreCase) -and [IO.Path]::GetFileName($path) -match '^dragon-effort-test-[a-f0-9]{32}$'){
    Remove-Item -LiteralPath $path -Recurse -Force
  }
}
