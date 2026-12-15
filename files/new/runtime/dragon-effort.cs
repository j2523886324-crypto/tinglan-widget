// Read-only, local effort selector for the Windows widget. Never asks the model,
// touches authentication data, or opens the transcript. No thread identifiers
// or prompts leave SQLite. All I/O runs on the thread pool, not the WPF thread.
using System;
using System.IO;
using System.Runtime.InteropServices;
using System.Text;
using System.Text.RegularExpressions;
using System.Threading;

public sealed class DragonEffortReader {
    private const int ReadOnly = 1, Row = 100;
    [DllImport("winsqlite3.dll", CallingConvention=CallingConvention.Cdecl)]
    private static extern int sqlite3_open_v2(byte[] path, out IntPtr db, int flags, IntPtr vfs);
    [DllImport("winsqlite3.dll", CallingConvention=CallingConvention.Cdecl)]
    private static extern int sqlite3_close(IntPtr db);
    [DllImport("winsqlite3.dll", CallingConvention=CallingConvention.Cdecl)]
    private static extern int sqlite3_prepare_v2(IntPtr db, byte[] sql, int n, out IntPtr st, IntPtr tail);
    [DllImport("winsqlite3.dll", CallingConvention=CallingConvention.Cdecl)]
    private static extern int sqlite3_step(IntPtr st);
    [DllImport("winsqlite3.dll", CallingConvention=CallingConvention.Cdecl)]
    private static extern int sqlite3_finalize(IntPtr st);
    [DllImport("winsqlite3.dll", CallingConvention=CallingConvention.Cdecl)]
    private static extern IntPtr sqlite3_column_text16(IntPtr st, int i);
    [DllImport("winsqlite3.dll", CallingConvention=CallingConvention.Cdecl)]
    private static extern long sqlite3_column_int64(IntPtr st, int i);
    private static byte[] Utf8(string text) { return Encoding.UTF8.GetBytes(text + "\0"); }

    private static readonly string[] Queries = {
        // recency is the user's turn. updated_at is also changed by background
        // token streaming, which would make simultaneous chats fight for the pose.
        "SELECT reasoning_effort, recency_at_ms FROM threads WHERE archived=0 AND source='vscode' AND originator='Codex Desktop' AND thread_source='user' AND recency_at_ms>0 ORDER BY recency_at_ms DESC, id DESC LIMIT 1",
        "SELECT reasoning_effort, recency_at_ms FROM threads WHERE archived=0 AND source='vscode' ORDER BY recency_at_ms DESC, id DESC LIMIT 1",
        "SELECT reasoning_effort, created_at*1000 FROM threads WHERE archived=0 AND source='vscode' ORDER BY created_at DESC LIMIT 1"
    };
    public static string Normalize(string raw) {
        if (String.IsNullOrWhiteSpace(raw)) return "";
        switch (raw.Trim().ToLowerInvariant()) {
            case "none": case "minimal": case "low": return "low";
            case "medium": return "medium";
            case "high": return "high";
            case "xhigh": case "extra_high": return "xhigh";
            case "max": return "max";
            case "ultra": return "ultra";
            case "persistent": return "persistent";
            default: return "";
        }
    }
    private static string Latest(string home, out long time) {
        time=0;
        int version=-1;
        string file=null;
        foreach (string path in Directory.GetFiles(home, "state_*.sqlite")) {
            var match=Regex.Match(Path.GetFileName(path), @"^state_(\d+)\.sqlite$");
            int n;
            if (match.Success && Int32.TryParse(match.Groups[1].Value, out n) && n>version) {
                version=n; file=path;
            }
        }
        if (file==null) return "";
        IntPtr db=IntPtr.Zero;
        try {
            if (sqlite3_open_v2(Utf8(file), out db, ReadOnly, IntPtr.Zero)!=0) return "";
            foreach (string query in Queries) {
                IntPtr statement=IntPtr.Zero;
                try {
                    if (sqlite3_prepare_v2(db, Utf8(query), -1, out statement, IntPtr.Zero)!=0) continue;
                    if (sqlite3_step(statement)!=Row) return "";
                    time=sqlite3_column_int64(statement,1);
                    return Normalize(Marshal.PtrToStringUni(sqlite3_column_text16(statement,0)));
                } finally { if(statement!=IntPtr.Zero) sqlite3_finalize(statement); }
            }
            return "";
        } finally { if(db!=IntPtr.Zero) sqlite3_close(db); }
    }
    private static string DefaultEffort(string home, out long written) {
        written=0;
        string file=Path.Combine(home, "config.toml");
        if (!File.Exists(file)) return "";
        written=(long)(File.GetLastWriteTimeUtc(file)-new DateTime(1970,1,1,0,0,0,DateTimeKind.Utc)).TotalMilliseconds;
        using (var f=new FileStream(file,FileMode.Open,FileAccess.Read,FileShare.ReadWrite|FileShare.Delete))
        using (var r=new StreamReader(f, Encoding.UTF8, true)) {
            for (int i=0; i<512; i++) {
                string line=r.ReadLine();
                if (line==null || line.TrimStart().StartsWith("[")) return "";
                var match=Regex.Match(line, @"^\s*model_reasoning_effort\s*=\s*[""']([a-zA-Z_]+)[""']\s*(?:#.*)?$");
                if (match.Success) return Normalize(match.Groups[1].Value);
            }
        }
        return "";
    }
    private readonly string home;
    private int busy;
    private volatile string result="";
    private string previousConfig="";
    private long selectedAt, lastChatTime;
    private bool initialized;
    public string Result { get {return result;} }
    public bool Busy { get {return Interlocked.CompareExchange(ref busy,0,0)!=0;} }
    public DragonEffortReader(string codexHome) { home=codexHome; }
    public void Request() {
        if (Interlocked.Exchange(ref busy,1)!=0) return;
        ThreadPool.QueueUserWorkItem(delegate(object unused) {
            try {
                long time=0, written=0;
                string chat="", config="";
                try { chat=Latest(home,out time); } catch { }
                try { config=DefaultEffort(home,out written); } catch { }
                // Ignore innocent changes to other settings. A picker change
                // can be seen before sending, then a later conversation wins.
                if (config!="" && (!initialized || config!=previousConfig)) {
                    previousConfig=config;
                    selectedAt=written;
                }
                if (time>0) lastChatTime=time;
                if (chat!="" && (config=="" || time>=selectedAt)) result="chat|"+chat;
                else if (config!="" && (time>0 || lastChatTime==0 || selectedAt>lastChatTime))
                    result="config|"+config;
                else if (result!="") result="saved|"+result.Split('|')[1];
                initialized=true;
            } finally { Interlocked.Exchange(ref busy,0); }
        });
    }
}
