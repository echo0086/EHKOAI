using System;
using System.Collections.Generic;
using System.Diagnostics;
using System.Runtime.InteropServices;
using System.Text;

// Drain stdout off the polling thread. Only newline-delimited output is exposed early.
public sealed class EhkoOutput {
    volatile string complete="";
    public string Complete {get{return complete;}}
    public async System.Threading.Tasks.Task<string> ReadAsync(System.IO.StreamReader reader){
        var buffer=new char[1024];
        var text=new StringBuilder();
        int n;
        while((n=await reader.ReadAsync(buffer,0,buffer.Length).ConfigureAwait(false))>0){
            if(text.Length+n>65536)throw new InvalidOperationException("Output limit");
            text.Append(buffer,0,n);
            int last=Array.LastIndexOf(buffer,'\n',n-1,n);
            if(last>=0)complete=text.ToString(0,text.Length-n+last+1);
        }
        return text.ToString();
    }
}

public static class EhkoCpu {
    [DllImport("kernel32.dll",SetLastError=true)]
    static extern bool GetSystemCpuSetInformation(IntPtr ptr,uint size,out uint needed,IntPtr process,uint flags);
    [DllImport("kernel32.dll")] static extern bool GetSystemTimes(out long idle,out long kernel,out long user);
    [DllImport("kernel32.dll")] static extern bool GlobalMemoryStatusEx([In,Out] ulong[] info);
    [DllImport("user32.dll")] static extern IntPtr GetForegroundWindow();
    [DllImport("user32.dll")] static extern bool GetWindowRect(IntPtr win,out Rect r);
    [DllImport("user32.dll")] static extern IntPtr MonitorFromWindow(IntPtr h,uint flags);
    [DllImport("user32.dll")] static extern bool GetMonitorInfo(IntPtr m,ref Monitor i);
    [DllImport("user32.dll")] static extern uint GetWindowThreadProcessId(IntPtr h,out uint p);
    [StructLayout(LayoutKind.Sequential)] struct Rect { public int l,t,r,b; }
    [StructLayout(LayoutKind.Sequential)] struct Monitor { public int size; public Rect bounds,work; public int flags; }
    static long idle0,total0;
    public static int Load(){
        long i,k,u;
        if(!GetSystemTimes(out i,out k,out u))return 100;
        long delta=k+u-total0, idle=i-idle0;
        total0=k+u;idle0=i;
        if(delta<=0)return 100;
        return (int)Math.Max(0,100-100*idle/delta);
    }
    public static long FreeMB(){
        ulong[] mem=new ulong[8];mem[0]=64;
        return GlobalMemoryStatusEx(mem)?(long)(mem[2]/1048576):0;
    }
    public static bool GameRunning(){
        Process[] all=Process.GetProcesses();
        try {
            foreach(var proc in all){
                string name;
                try {name=proc.ProcessName.ToLowerInvariant();} catch {continue;}
                if(name.EndsWith("-win64-shipping")||name.EndsWith("-win64-test")) return true;
                switch(name) {
                    case "revolution idle":case "revolutionidle":case "cs2":case "javaw":
                    case "minecraft":case "minecraft.windows":case "eldenring":case "gta5":
                    case "gta5_enhanced":case "robloxplayerbeta":case "balatro":case "terraria":
                    case "rocketleague":case "overwatch":case "stardew valley":case "wow":
                    case "wowclassic":case "cod":case "r5apex":case "destiny2":case "dota2":
                    case "league of legends":case "bg3":case "bg3_dx11":case "cyberpunk2077":
                    case "diablo iv":case "escapefromtarkov":case "helldivers2":case "rustclient":
                    case "factorio":case "rdr2":case "skyrimse":case "starfield":case "warframe.x64":
                        return true;
                }
            }
            return false;
        } finally {foreach(var proc in all)proc.Dispose();}
    }
    public static bool BusyWindow(){
        IntPtr w=GetForegroundWindow();
        if(w==IntPtr.Zero)return true;
        uint pid;GetWindowThreadProcessId(w,out pid);
        try {
            using(Process p=Process.GetProcessById((int)pid)){
                string name=p.ProcessName.ToLowerInvariant();
                if(name=="explorer")return false;
                if(name=="revolution idle"||name=="revolutionidle"||name=="cs2"||name=="javaw"||name=="minecraft"||name=="eldenring"||name=="gta5"||name=="robloxplayerbeta"||name=="balatro"||name=="terraria"||name=="rocketleague"||name=="overwatch"||name=="stardew valley"||name.Contains("win64-shipping"))return true;
            }
        }catch{return true;}
        Rect r;Monitor m=new Monitor();m.size=Marshal.SizeOf(m);
        if(!GetWindowRect(w,out r)||!GetMonitorInfo(MonitorFromWindow(w,2),ref m))return true;
        return r.l<=m.bounds.l&&r.t<=m.bounds.t&&r.r>=m.bounds.r&&r.b>=m.bounds.b;
    }
    public static long Mask(){
        uint n;
        GetSystemCpuSetInformation(IntPtr.Zero,0,out n,IntPtr.Zero,0);
        if(n<32)return 0;
        IntPtr mem=Marshal.AllocHGlobal((int)n);
        try{
            if(!GetSystemCpuSetInformation(mem,n,out n,IntPtr.Zero,0))return 0;
            int min=256;var cores=new SortedDictionary<int,int>();
            for(int i=0;i+32<=n;){
                int length=Marshal.ReadInt32(mem,i);if(length<32)break;
                if(Marshal.ReadInt32(mem,i+4)==0&&Marshal.ReadInt16(mem,i+12)==0){
                    int cls=Marshal.ReadByte(mem,i+18);
                    if(cls<min){cores.Clear();min=cls;}
                    if(cls==min&&(Marshal.ReadByte(mem,i+19)&2)==0)
                        cores[Marshal.ReadByte(mem,i+15)]=Marshal.ReadByte(mem,i+14);
                }
                i+=length;
            }
            // Homogeneous CPUs have one efficiency class. Keep the same two-core limit.
            if(cores.Count<2)return 0;
            var ids=new List<int>(cores.Values);
            return (1L<<ids[ids.Count-1])|(1L<<ids[ids.Count-2]);
        }finally{Marshal.FreeHGlobal(mem);}
    }
}

// Run network I/O outside the status and window-monitoring loop. No redirects or request logging.
public sealed class EhkoGroqRequest {
    readonly System.Net.HttpWebRequest req;
    public System.Threading.Tasks.Task<string> Result;
    public int Code, Remaining=-1, Retry, Limit;
    public void Cancel(){try{req.Abort();}catch{}}
    public EhkoGroqRequest(string key,string json){
        req=(System.Net.HttpWebRequest)System.Net.WebRequest.Create("https://api.groq.com/openai/v1/chat/completions");
        req.AllowAutoRedirect=false;
        req.Method="POST"; req.Timeout=12000; req.ReadWriteTimeout=12000;
        req.ContentType="application/json";req.UserAgent="EHKOAI/2";
        req.Headers["Authorization"]="Bearer "+key;
        Result=System.Threading.Tasks.Task.Run<string>(()=>Send(json));
    }
    void Headers(System.Net.HttpWebResponse r){
        Code=(int)r.StatusCode;
        int n;
        if(int.TryParse(r.Headers["x-ratelimit-remaining-requests"],out n))Remaining=n;
        int.TryParse(r.Headers["x-ratelimit-limit-requests"],out Limit);
        int.TryParse(r.Headers["retry-after"],out Retry);
    }
    string Send(string body){
        try{
            byte[] bytes=Encoding.UTF8.GetBytes(body);
            req.ContentLength=bytes.Length;
            using(var s=req.GetRequestStream()){s.Write(bytes,0,bytes.Length);}
            using(var response=(System.Net.HttpWebResponse)req.GetResponse()){
                Headers(response);
                using(var r=new System.IO.StreamReader(response.GetResponseStream())){
                    var buf=new char[65536];
                    int length=r.ReadBlock(buf,0,buf.Length);
                    if(length<buf.Length)return new string(buf,0,length);
                }
            }
        }catch(System.Net.WebException ex){
            using(var r=ex.Response as System.Net.HttpWebResponse){if(r!=null)Headers(r);}
        }catch{}
        return "";
    }
}
