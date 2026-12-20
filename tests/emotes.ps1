$ErrorActionPreference='Stop'
@'
using System;
using System.Web.Script.Serialization;
class EmoteTests {
    static string Describe(string text,out int mood){
        var s=new ChatSummary();
        for(int i=0;i<5;i++)s.Add(text);
        int theme,d,e;string clues;
        var result=s.Describe(out theme,out mood,out d,out e,out clues);
        return clues+" | "+result;
    }
    static int Main(){try{
        var parser=new JavaScriptSerializer();
        int mood;
        var raw=parser.DeserializeObject(@"{""text"":""chess Pizza opening"",""fragments"":[{""type"":""text"",""text"":""chess ""},{""type"":""emote"",""text"":""Pizza""},{""type"":""text"",""text"":"" opening""}]}");
        foreach(string text in new[]{TwitchClient.ChatText(raw),"chess [emote:123:Pizza] opening","chess :Pizza: opening","chess emotes opening"}){
            var line=Describe(text,out mood).ToLowerInvariant();
            if(line.Contains("pizza")||line.Contains("emote")||line.Contains("chess opening")||!line.Contains("chess"))throw new Exception(line);
        }
        if(!Describe("chess opening pizza",out mood).Contains("chess opening"))throw new Exception("real phrase lost");
        foreach(string reaction in new[]{"KEKW","LUL","LMAO"}){
            var line=Describe("[emote:42:"+reaction+"]",out mood);
            if(mood!=2||line.Contains("Top mentions"))throw new Exception(line);
        }
        Console.WriteLine("Emote exclusion, boundaries, real phrases and laughter passed");
        return 0;}catch(Exception ex){Console.WriteLine(ex.Message);return 1;}
    }
}
'@ | Set-Content -Encoding UTF8 ./work/EmoteTests.cs
& "$env:windir\Microsoft.NET\Framework64\v4.0.30319\csc.exe" /nologo /codepage:65001 /out:work\EmoteTests.exe /r:System.Net.Http.dll /r:System.Security.dll /r:System.Web.Extensions.dll ChatSummary.cs TwitchClient.cs work\EmoteTests.cs
if($LASTEXITCODE){throw 'compile'}
& ./work/EmoteTests.exe
if($LASTEXITCODE){throw 'emotes'}
