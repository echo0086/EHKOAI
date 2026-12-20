$ErrorActionPreference='Stop'
. ./DiscordPhrases.ps1 -Preview|Out-Null
Add-Type @"
using System;
public class GameContext {
 public static int calls;
 public static string[] Playing(string path){calls++;return new[]{"Test Farm","Farming"};}
}
public class PhraseWindow {
 public static bool full=true;
 public static uint pid=(uint)System.Diagnostics.Process.GetCurrentProcess().Id;
 public static IntPtr GetForegroundWindow(){return new IntPtr(111);}
 public static bool Fullscreen(IntPtr window){return full && window.ToInt32()==111;}
 public static uint GetWindowThreadProcessId(IntPtr w,out uint id){id=pid;return 1;}
}
public class KickView {public static string[] Read(string display){return null;}}
public class CaptionSignal {public static string[] Read(){return null;}}
public class YouTubeInput {public static string[] Read(){return null;}}
public class EhkoRecap {public static string SafeGame(string game){return game;}}
"@
function Get-BackgroundStream {return 'stream'}
$aiReady=$true;$avoid='unsafe';$options=@{Titles=$true;AI=$true;GamePause=$false};$specificity=2
if((Get-CurrentPool) -ne 'play' -or $fullscreenGame.Name -ne 'Test Farm' -or !(Test-StatusWindow)){throw 'Foreground game did not win'}
[PhraseWindow]::pid++
if(Test-StatusWindow){throw 'Stale process'}
[PhraseWindow]::pid--
[PhraseWindow]::full=$false
if(Test-StatusWindow){throw 'Stale fullscreen'}
if((Get-CurrentPool) -ne 'stream' -or $fullscreenGame){throw 'Restore media'}
[PhraseWindow]::full=$true
foreach($flag in 'Titles','AI','GamePause'){
 $options[$flag]=!$options[$flag]
 if((Get-CurrentPool) -ne 'stream'){throw "Flag $flag"}
 $options[$flag]=!$options[$flag]
}
$specificity=0
if((Get-CurrentPool) -ne 'stream' -or [GameContext]::calls -ne 1){throw 'privacy'}
'Passed fullscreen, switch, background restoration and settings tests'
