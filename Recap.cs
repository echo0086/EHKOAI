using System;
using System.Collections.Generic;
using System.Collections.Concurrent;
using System.IO;
using System.Diagnostics;
using System.Text.RegularExpressions;
using System.Threading;
using System.Threading.Tasks;
using System.Windows;
using System.Windows.Controls;
using System.Windows.Threading;
using System.Security.Cryptography;
using System.Text;

internal sealed class RecapPreferences {
    readonly string path;
    readonly Dictionary<string,int[]> weights=new Dictionary<string,int[]>();
    internal void Rate(string name,int style,int delta){
        if(style<0||style>2||Array.IndexOf(ParseNames(Names),name)<0)return;
        if(!weights.ContainsKey(name))weights[name]=new int[3];
        int[] scores=weights[name];
        scores[style]=Math.Min(6,Math.Max(-2,scores[style]+delta));
    }
    internal int Choose(string name,int mood,int turn,int learned){
        int[] scores;
        if(!weights.TryGetValue(name,out scores))scores=new int[3];
        int preferred=mood==1||mood==3?2:mood==2||mood==4||mood==6?1:0;
        int[] chances=new int[3];int total=0;
        for(int i=0;i<3;i++){chances[i]=3+scores[i]+(i==preferred?2:0)+(i==learned?2:0);total+=chances[i];}
        int pick=(int)((turn*7919L+preferred*101L)%total);
        for(int i=0;i<3;i++){pick-=chances[i];if(pick<0)return i;}
        return preferred;
    }
    internal string Names="";
    internal bool Share,Resume,AutoAdd;
    internal static string Viewed(string[] info,EhkoSettings options){
        if(info==null||info.Length<15||info[14]!="1"||info[10]!=options.Code||!options.Titles||options.Paused)return "";
        return Regex.IsMatch(info[13]??"",@"\A[a-z0-9_]{1,25}\z")?info[13]:"";
    }
    // Saved order is oldest first. Revisiting a stream never changes its place.
    internal static string[] WithViewed(string[] saved,string viewed){
        if(String.IsNullOrEmpty(viewed)||Array.IndexOf(saved,viewed)>=0)return saved;
        var list=new List<string>(saved);
        if(list.Count==10)list.RemoveAt(0);
        list.Add(viewed);
        return list.ToArray();
    }
    readonly bool kick;
    string[] ParseNames(string text){return kick?KickClient.Channels(text):TwitchClient.Channels(text);}
    internal RecapPreferences(string folder,bool load=true,bool forKick=false){
        kick=forKick;
        path=Path.Combine(folder,kick?"kick-channels.bin":"twitch-channels.bin");
        if(!load||!File.Exists(path))return;
        string[] fields=Encoding.UTF8.GetString(ProtectedData.Unprotect(File.ReadAllBytes(path),null,DataProtectionScope.CurrentUser)).Split('|');
        if(fields.Length<3||fields.Length>5||(ParseNames(fields[0]).Length==0 && !(fields.Length==5&&fields[0]=="")))throw new InvalidDataException();
        Names=fields[0];Share=fields[1]=="1";Resume=fields[2]=="1";
        AutoAdd=fields.Length==5 && fields[4]=="1";
        if(fields.Length>=4){
            var names=ParseNames(Names);var rows=fields[3].Split(';');
            if(rows.Length==names.Length)for(int i=0;i<names.Length;i++){
                if(Regex.IsMatch(rows[i],@"\A[0-8]{3}\z"))weights[names[i]]=Array.ConvertAll(rows[i].ToCharArray(),x=>x-'0'-2);
            }
        }
    }
    internal void Save(string names,bool share,bool resume){
        var parsed=ParseNames(names);
        if(parsed.Length==0&&(!String.IsNullOrWhiteSpace(names)||(resume&&!AutoAdd)))throw new InvalidDataException();
        string normalized=String.Join(", ",parsed);
        string text=normalized+"|"+(share?"1":"0")+"|"+(resume?"1":"0");
        var rows=new List<string>();
        foreach(var name in parsed){
            int[] scores;
            if(!weights.TryGetValue(name,out scores))scores=new int[3];
            rows.Add(String.Concat(scores[0]+2,scores[1]+2,scores[2]+2));
        }
        text+="|"+String.Join(";",rows)+"|"+(AutoAdd?"1":"0");
        var data=ProtectedData.Protect(Encoding.UTF8.GetBytes(text),null,DataProtectionScope.CurrentUser);
        Directory.CreateDirectory(Path.GetDirectoryName(path));
        var tmp=path+".tmp";
        File.WriteAllBytes(tmp,data);
        if(File.Exists(path))File.Replace(tmp,path,null);else File.Move(tmp,path);
        Names=normalized;Share=share;Resume=resume;
        foreach(var key in new List<string>(weights.Keys))if(Array.IndexOf(parsed,key)<0)weights.Remove(key);
    }
    internal void Delete(){
        File.Delete(path);File.Delete(path+".tmp");Names="";Resume=Share=AutoAdd=false;weights.Clear();
    }
}

partial class PanelApp {
    static Window recap;
    static bool cardIsKick;
    static void ShowCurrentStream(string login=null,string game="",int mood=0,string description="",bool isKick=false,string topics="",string pulse=""){
        cardIsKick=isKick;
        Label("StreamPlatform",isKick?"KICK RECAP":"TWITCH RECAP");
        var card=Find<Border>("StreamCard");
        bool visible=!String.IsNullOrEmpty(login);
        var signals=Find<TextBlock>("StreamTopics");
        var meter=Find<TextBlock>("StreamPulse");
        meter.Text=pulse;meter.Visibility=pulse==""?Visibility.Collapsed:Visibility.Visible;
        signals.Text=topics;
        signals.Visibility=topics==""?Visibility.Collapsed:Visibility.Visible;
        card.ToolTip=isKick?new TextBlock{Text=description,TextWrapping=TextWrapping.Wrap,MaxWidth=420}:null;
        Find<TextBlock>("StreamRecap").Visibility=isKick?Visibility.Collapsed:Visibility.Visible;
        var mentions=Find<TextBlock>("StreamMentions");
        int split=description.IndexOf(" Top mentions: ",StringComparison.Ordinal);
        Label("StreamIdentity",visible?login+(String.IsNullOrEmpty(game)?"":"   ·   "+game)+(mood==0?"":"   ·   "+EhkoRecap.Mood(mood)):"");
        Label("StreamRecap",split<0?description:description.Substring(0,split));
        mentions.Text=split<0?"":description.Substring(split+1);
        mentions.Visibility=isKick||split<0?Visibility.Collapsed:Visibility.Visible;
        card.Visibility=visible?Visibility.Visible:Visibility.Collapsed;
    }
    static void OpenRecap(bool background=false){
        if(recap!=null){if(!background){recap.Show();recap.WindowState=WindowState.Normal;recap.Activate();}return;}
        string folder=Path.GetDirectoryName(EhkoSettings.FileName);
        RecapPreferences prefs;
        try{prefs=new RecapPreferences(folder);}
        catch{problem="Saved Twitch settings could not be opened.";prefs=new RecapPreferences(folder,false);}
        RecapPreferences kickPrefs;
        try{kickPrefs=new RecapPreferences(folder,true,true);}catch{kickPrefs=new RecapPreferences(folder,false,true);}
        bool resumeTwitch=prefs.Resume&&TwitchClient.HasSession;
        if(background&&!resumeTwitch&&!kickPrefs.Resume)return;
        var w=recap=new Window{Title="EHKOAI  •  Stream recaps",Width=540,
            Height=Math.Min(710,SystemParameters.WorkArea.Height),MinWidth=420,MinHeight=350,
            WindowStartupLocation=WindowStartupLocation.CenterOwner,Background=window.Background,
            Foreground=window.Foreground,FontFamily=window.FontFamily,FontSize=14};
        if(window.IsVisible && !background)w.Owner=window;
        var body=new StackPanel{Margin=new Thickness(24)};
        var kickTab=new KickTab(folder,kickPrefs);
        var tabs=new TabControl{Background=window.Background,BorderBrush=Ink("#3A4A64"),Margin=new Thickness(8)};
        tabs.Items.Add(new TabItem{Header="Twitch",Padding=new Thickness(24,8,24,8),Content=new ScrollViewer{Content=body,VerticalScrollBarVisibility=ScrollBarVisibility.Auto}});
        tabs.Items.Add(new TabItem{Header="Kick",Padding=new Thickness(24,8,24,8),Content=kickTab.Content});
        tabs.SelectedIndex=kickPrefs.Resume&&!resumeTwitch?1:0;
        w.Content=tabs;
        Func<string,int,string,TextBlock> label=(text,size,color)=>{
            var t=new TextBlock{Text=text,FontSize=size,Foreground=Ink(color),TextWrapping=TextWrapping.Wrap,
                Margin=new Thickness(0,0,0,9)};
            body.Children.Add(t);return t;
        };
        Func<string,TextBox> input=name=>{
            var t=new TextBox{Background=Ink("#111C2C"),Foreground=Ink("#F0F5FF"),CaretBrush=Ink("#FFFFFF"),
                BorderBrush=Ink("#435270"),Padding=new Thickness(9),Margin=new Thickness(0,0,0,12)};
            System.Windows.Automation.AutomationProperties.SetName(t,name);
            body.Children.Add(t);return t;
        };
        Func<string,Button> button=text=>new Button{Content=text,Style=(Style)window.FindResource(typeof(Button)),
            Padding=new Thickness(13,8,13,8),Margin=new Thickness(0,0,8,8)};
        Action<string> browse=url=>{
            try{Process.Start(new ProcessStartInfo(url){UseShellExecute=true});}
            catch{MessageBox.Show(w,"Open "+url+" in your browser.","Twitch");}
        };
        label("Twitch chat recap",24,"#EEF3FF").FontWeight=FontWeights.SemiBold;
        label("Read-only  •  Rolling 10 minutes  •  Recent comments weigh more",13,"#7FE2D8");
        label("Follow up to 10 channels. Separate names with commas. Closing this window keeps chat running.",13,"#ACBED6");
        const string clientId="pomrc840ulsumxdb5s2ptjxukjpvbz";
        label("Channel names",14,"#F0F5FF");
        var channel=input("Twitch channel names");
        channel.Text=prefs.Names;
        var extra=new Grid{Margin=new Thickness(0,0,0,10),Visibility=Visibility.Collapsed};
        extra.ColumnDefinitions.Add(new ColumnDefinition());
        extra.ColumnDefinitions.Add(new ColumnDefinition{Width=GridLength.Auto});
        var more=input("Additional Twitch channels");body.Children.Remove(more);
        more.Margin=new Thickness(0,0,8,0);
        more.ToolTip="Enter one or more new channel names separated by commas";
        var add=button("+ Add channels");add.Margin=new Thickness(0);add.Background=Ink("#51368F");
        Grid.SetColumn(add,1);extra.Children.Add(more);extra.Children.Add(add);body.Children.Add(extra);
        var automatic=new CheckBox{Content="Auto-add Twitch channels I view",IsChecked=prefs.AutoAdd,Foreground=Ink("#FFFFFF"),
            FontSize=15,FontWeight=FontWeights.SemiBold,Margin=new Thickness(0,4,0,6)};
        body.Children.Add(automatic);
        label("Enable public page titles to add the stream in the foreground. At 10 channels, a new stream replaces the first saved channel.",13,"#ACBED6");
        var share=new CheckBox{Content="Use Twitch recaps for Discord status",Foreground=Ink("#FFFFFF"),
            FontSize=15,FontWeight=FontWeights.SemiBold,Margin=new Thickness(0,4,0,6)};
        body.Children.Add(share);
        share.IsChecked=prefs.Share;
        label("An open Twitch stream takes priority, even in the background. Spot on shares the streamer, game and a paraphrase. Balanced omits the name. Vague keeps it general.",13,"#ACBED6");
        var row=new WrapPanel();body.Children.Add(row);
        var start=button("Connect");start.Background=Ink("#51368F");
        var verify=button("Authorize ↗");verify.Visibility=Visibility.Collapsed;
        var save=button("Save channels");
        var forget=button("Forget session");
        row.Children.Add(start);row.Children.Add(verify);row.Children.Add(save);row.Children.Add(forget);
        var help=label("Windows protects your saved sign-in and channels. Connected sessions resume when the dashboard starts. Remove a name and save to delete a channel.",13,"#AFC1DB");
        var code=label("",18,"#86E8DB");code.Visibility=Visibility.Collapsed;
        Func<string> authState=()=>TwitchClient.HasSession?"Saved sign-in · Connect to resume":"Disconnected";
        var status=label(authState(),14,"#CDAEFF");
        var lastJoke=label("",14,"#95E4DD");
        var ratings=new WrapPanel();body.Children.Add(ratings);
        var moreLike=button("More like this");var lessLike=button("Less like this");
        ratings.Children.Add(moreLike);ratings.Children.Add(lessLike);
        lastJoke.Visibility=ratings.Visibility=Visibility.Collapsed;
        string voteChannel="",lastStamp="";
        int voteStyle=0;
        var turns=new Dictionary<string,int>();
        Action<int> vote=delta=>{
            if(voteChannel==""||ratings.Visibility!=Visibility.Visible)return;
            try{
                prefs.Rate(voteChannel,voteStyle,delta);
                prefs.Save(prefs.Names,prefs.Share,prefs.Resume);
                lastJoke.Text="Saved for "+voteChannel+" · "+(delta>0?"More ":"Less ")+EhkoRecap.Style(voteStyle)+" humor";
            }catch{lastJoke.Text="Could not save this rating.";}
            ratings.Visibility=Visibility.Collapsed;
        };
        moreLike.Click+=(s,e)=>vote(2);lessLike.Click+=(s,e)=>vote(-2);
        var summary=label("Start a session to see what chat is reacting to.",17,"#F0F5FF");
        var timer=new DispatcherTimer{Interval=TimeSpan.FromSeconds(3)};
        var retry=new DispatcherTimer();
        int failures=0;
        EventWaitHandle listening=null;
        var badge=Find<Button>("ChatRecap");
        ConcurrentDictionary<string,ChatSummary> stats=null;
        var feeds=new Dictionary<string,EhkoRecap>();
        var games=new Dictionary<string,string>();
        DateTime nextGames=DateTime.MinValue;
        bool checkingGames=false;
        CancellationTokenSource current=null;
        TwitchClient active=null;
        string link=null;
        verify.Click+=(s,e)=>{if(link!=null)browse(link);};
        var ccRow=new WrapPanel{Margin=new Thickness(0,8,0,6)};
        var channelsCC=new ComboBox{Width=175,Margin=new Thickness(0,0,10,8),ToolTip="Connected channel to watch"};
        var launchCC=button("Open Twitch player");
        ccRow.Children.Add(channelsCC);ccRow.Children.Add(launchCC);
        body.Children.Insert(body.Children.IndexOf(row),ccRow);
        var ccHint=label("This player uses chat and game only. Watch in Chrome for Live Caption.",13,"#ACBED6");
        body.Children.Remove(ccHint);body.Children.Insert(body.Children.IndexOf(row),ccHint);
        launchCC.IsEnabled=false;
        launchCC.Click+=(s,e)=>{
            string name=channelsCC.SelectedItem as string;
            if(name==null||stats==null||!stats.ContainsKey(name))return;
            try{OpenPlayer(name,()=>current!=null&&stats!=null&&stats.ContainsKey(name)&&share.IsChecked==true);}
            catch{ClosePlayer();status.Text="Could not open the player. Check WebView2 Runtime.";}
        };
        Action unshare=()=>{foreach(var feed in feeds.Values)feed.Dispose();feeds.Clear();};
        Action update=()=>{
            if(stats==null||!timer.IsEnabled)return;
            var info=EhkoBridge.Read();
            if(share.IsChecked==true&&info!=null&&info.Length>9&&info[7]!=lastStamp){
                var parts=info[8].Split(':');
                int style;
                if((parts.Length==3||parts.Length==4)&&parts[0].StartsWith("recap")&&stats.ContainsKey(parts[1])&&
                    Int32.TryParse(parts[2],out style)&&style>=0&&style<3){
                    lastStamp=info[7];voteChannel=parts[1];voteStyle=style;
                    lastJoke.Text=voteChannel+" · "+EhkoRecap.Style(style)+(parts.Length==4?" · AI mood: "+parts[3]:"")+"\n"+info[9];
                    lastJoke.Visibility=ratings.Visibility=Visibility.Visible;
                    if(turns.ContainsKey(voteChannel))turns[voteChannel]++;
                }
            }
            string selected=info!=null && info.Length>13 && info[10]==settings.Code && settings.Titles && !settings.Paused ? info[13] : "";
            foreach(var login in stats.Keys)if(!channelsCC.Items.Contains(login))channelsCC.Items.Add(login);
            if(channelsCC.SelectedIndex<0 && channelsCC.Items.Count>0)channelsCC.SelectedItem=channelsCC.Items.Contains(selected)?selected:channelsCC.Items[0];
            launchCC.IsEnabled=channelsCC.SelectedIndex>=0;
            bool matched=false;
            var rows=new List<string>();
            foreach(var entry in stats){
                int theme,mood,detail,extraDetail;
                string clues;
                string description=entry.Value.Describe(out theme,out mood,out detail,out extraDetail,out clues,EhkoRecap.Detail);
                if(extraDetail>0)description+=" "+EhkoRecap.Detail(extraDetail);
                entry.Value.Describe(out theme,out mood,out detail,out extraDetail,out clues,EhkoRecap.Detail,true);
                if(!turns.ContainsKey(entry.Key))turns[entry.Key]=0;
                int style=prefs.Choose(entry.Key,mood,turns[entry.Key],entry.Value.LearnedStyle());
                int codeForStatus=EhkoRecap.DetailedCode(theme,mood,style,detail);
                string game;
                games.TryGetValue(entry.Key,out game);
                var pulse=entry.Value.Measure(game,DateTime.UtcNow);
                string cc=entry.Key==selected&&info!=null&&info.Length>21&&info[13]==entry.Key&&settings.ChromeCC&&share.IsChecked==true&&info[21]!=""?"Chrome · "+info[21]:"";
                string metrics=pulse.Display(clues,cc,EhkoRecap.Mood(mood));
                if(selected.Length>0 && String.Equals(selected,entry.Key,StringComparison.OrdinalIgnoreCase)){
                    ShowCurrentStream(entry.Key,game,mood,description,false,cc==""?"":"Live captions · "+cc,metrics);
                    matched=true;
                }
                rows.Add(entry.Key+(String.IsNullOrEmpty(game)?"":"   ·   "+game)+(mood==0?"":"   ·   "+EhkoRecap.Mood(mood))+"\n"+metrics+"\n"+description);
                if(share.IsChecked==true||!String.IsNullOrEmpty(game)){
                    try{
                        if(!feeds.ContainsKey(entry.Key))feeds.Add(entry.Key,new EhkoRecap(entry.Key));
                        feeds[entry.Key].Update(codeForStatus,game,clues,share.IsChecked==true,pulse.Stamp,pulse.Kind,pulse.Topic,pulse.Score);
                    }catch{unshare();share.IsChecked=false;status.Text="Status sharing unavailable. Recaps are private.";break;}
                }else if(feeds.ContainsKey(entry.Key)){feeds[entry.Key].Dispose();feeds.Remove(entry.Key);}
            }
            if(!matched&&!cardIsKick)ShowCurrentStream();
            summary.Text=String.Join("\n\n",rows);
        };
        Action<bool> persist=resume=>{
            try{prefs.Save(channel.Text,share.IsChecked==true,resume);}
            catch{status.Text="Could not save the session. Check channel names and folder access.";}
        };
        more.KeyDown+=(s,e)=>{
            if(e.Key==System.Windows.Input.Key.Enter && add.IsEnabled){
                e.Handled=true;add.RaiseEvent(new RoutedEventArgs(Button.ClickEvent));
            }
        };
        Func<string[],bool,Task> join=async (names,fromPage)=>{
            var session=current;
            var client=active;
            var samples=stats;
            if(session==null||client==null||samples==null||!add.IsEnabled)return;
            if(names.Length==0){status.Text="Enter channel names without URLs.";return;}
            int pending=0;
            foreach(var name in names)if(!samples.ContainsKey(name))pending++;
            if(pending==0){status.Text="Already listening to those channels.";return;}
            var saved=TwitchClient.Channels(channel.Text);
            string oldest=fromPage&&saved.Length==10&&samples.Count==10?saved[0]:null;
            if(oldest==null&&samples.Count+pending>10){status.Text="Up to 10 channels can be connected at once.";return;}
            var token=session.Token;
            automatic.IsEnabled=add.IsEnabled=more.IsEnabled=false;
            status.Text="Adding channels…";
            try{
                foreach(var name in names){
                    if(samples.ContainsKey(name))continue;
                    bool added=await client.AddChannelAsync(name,token,oldest,
                        ()=>RecapPreferences.Viewed(EhkoBridge.Read(),settings)==name);
                    if(current!=session)return;
                    if(!added)continue;
                    if(oldest!=null){
                        ChatSummary removed;
                        if(samples.TryRemove(oldest,out removed))removed.Clear();
                        games.Remove(oldest);turns.Remove(oldest);channelsCC.Items.Remove(oldest);
                        if(feeds.ContainsKey(oldest)){feeds[oldest].Dispose();feeds.Remove(oldest);}
                        if(voteChannel==oldest){voteChannel="";lastJoke.Text="";ratings.Visibility=lastJoke.Visibility=Visibility.Collapsed;}
                    }
                    samples.GetOrAdd(name,n=>new ChatSummary());
                    saved=RecapPreferences.WithViewed(saved,name);
                    channel.Text=String.Join(", ",saved);
                    nextGames=DateTime.MinValue;
                    prefs.Save(channel.Text,share.IsChecked==true,true);
                    update();
                }
                if(!fromPage)more.Clear();
                status.Text=(fromPage?"Auto-added "+names[0]+" · ":"")+"Listening to "+samples.Count+" channels · Sign-in saved";
            }catch(OperationCanceledException){}
            catch(InvalidOperationException ex){if(current==session)status.Text=ex.Message;}
            catch{if(current==session)status.Text="Could not save the updated list. Existing chats are still connected.";}
            finally{if(current==session)automatic.IsEnabled=add.IsEnabled=more.IsEnabled=true;}
        };
        add.Click+=async (s,e)=>await join(TwitchClient.Channels(more.Text),false);
        save.Click+=(s,e)=>{
            if(TwitchClient.Channels(channel.Text).Length==0 && !(automatic.IsChecked==true && String.IsNullOrWhiteSpace(channel.Text))){status.Text="Enter 1–10 names or choose Forget session.";return;}
            status.Text="Channel list saved.";persist(false);
        };
        share.Unchecked+=(s,e)=>{unshare();lastJoke.Visibility=ratings.Visibility=Visibility.Collapsed;lastJoke.Text="";if(prefs.Names!=""||prefs.AutoAdd)persist(prefs.Resume);};
        share.Checked+=(s,e)=>{if(prefs.Names!=""||prefs.AutoAdd)persist(prefs.Resume);update();};
        Action pollGames=async ()=>{
            if(active==null||stats==null||current==null||checkingGames||DateTime.UtcNow<nextGames)return;
            var session=current;
            checkingGames=true;nextGames=DateTime.UtcNow.AddSeconds(45);
            try{
                var results=await active.GamesAsync(new List<string>(stats.Keys).ToArray(),session.Token);
                if(current!=session)return;
                games.Clear();
                foreach(var pair in results){
                    if(!stats.ContainsKey(pair.Key))continue;
                    games[pair.Key]=EhkoRecap.SafeGame(pair.Value.game);
                    ChatSummary streamChat;
                    if(stats.TryGetValue(pair.Key,out streamChat))streamChat.Meta=pair.Value;
                }
                update();
            }catch{if(current==session){games.Clear();update();}}
            finally{if(current==session)checkingGames=false;}
        };
        DateTime retryAdd=DateTime.MinValue;
        string lastCandidate="";
        timer.Tick+=async (s,e)=>{
            update();pollGames();
            if(automatic.IsChecked!=true||current==null||stats==null||extra.Visibility!=Visibility.Visible||!add.IsEnabled)return;
            string candidate=RecapPreferences.Viewed(EhkoBridge.Read(),settings);
            if(candidate==""||stats.ContainsKey(candidate))return;
            if(lastCandidate==candidate && DateTime.UtcNow<retryAdd)return;
            lastCandidate=candidate;retryAdd=DateTime.UtcNow.AddMinutes(1);
            await join(new[]{candidate},true);
        };
        Action stop=()=>{
            ClosePlayer();channelsCC.Items.Clear();launchCC.IsEnabled=false;
            retry.Stop();automatic.IsEnabled=true;lastCandidate="";
            if(listening!=null){listening.Dispose();listening=null;}
            if(!cardIsKick)ShowCurrentStream();
            badge.Content="Stream recaps";
            var old=current;current=null;timer.Stop();
            if(old!=null)old.Cancel();
            if(active!=null){active.Dispose();active=null;}
            unshare();
            lastJoke.Visibility=ratings.Visibility=Visibility.Collapsed;lastJoke.Text="";voteChannel="";turns.Clear();
            checkingGames=false;games.Clear();nextGames=DateTime.MinValue;
            if(stats!=null)foreach(var sample in stats.Values)sample.Clear();
            stats=null;link=null;code.Text="";
            verify.Visibility=code.Visibility=Visibility.Collapsed;
            start.Content="Connect";channel.IsEnabled=true;help.Visibility=save.Visibility=Visibility.Visible;
            extra.Visibility=Visibility.Collapsed;add.IsEnabled=more.IsEnabled=true;more.Clear();
            summary.Text="Listening stopped. Recaps cleared.";status.Text=authState();
        };
        automatic.Click+=(s,e)=>{
            prefs.AutoAdd=automatic.IsChecked==true;
            if(!prefs.AutoAdd && current!=null && String.IsNullOrWhiteSpace(channel.Text))stop();
            lastCandidate="";
            status.Text=prefs.AutoAdd?(current==null?"Choose Connect, then view a Twitch stream.":"Auto-add on · View a stream on the selected monitor."):"Auto-add off · Saved channels are unchanged.";
            try{prefs.Save(prefs.Names,share.IsChecked==true,prefs.Resume && (prefs.AutoAdd||prefs.Names!=""));}
            catch{status.Text="Could not save the auto-add setting.";}
        };
        bool closing=false;
        window.Closed+=(s,e)=>{closing=true;stop();if(recap!=null)w.Close();};
        w.Closing+=(s,e)=>{if(!closing&&!exiting&&!window.Dispatcher.HasShutdownStarted){e.Cancel=true;w.Hide();}};
        w.Closed+=(s,e)=>{kickTab.Stop();stop();recap=null;};
        retry.Tick+=(s,e)=>{
            retry.Stop();
            if(current==null&&prefs.Resume&&TwitchClient.HasSession)
                start.RaiseEvent(new RoutedEventArgs(Button.ClickEvent));
        };
        forget.Click+=(s,e)=>{
            if(MessageBox.Show(w,"Remove all saved channels and the Twitch sign-in from this PC?","Forget Twitch session",MessageBoxButton.YesNo,MessageBoxImage.Question)!=MessageBoxResult.Yes)return;
            stop();
            bool deleted=true;
            try{prefs.Delete();}catch{deleted=false;}
            try{TwitchClient.Forget();}catch{deleted=false;}
            automatic.IsChecked=false;share.IsChecked=false;channel.Clear();
            status.Text=deleted?"Saved Twitch session removed.":"Could not remove all session files. Check folder access.";
        };
        start.Click+=async (s,e)=>{
            if(retry.IsEnabled){stop();persist(false);return;}
            if(current!=null){stop();failures=0;persist(false);return;}
            var names=TwitchClient.Channels(channel.Text);
            if(names.Length==0 && !(prefs.AutoAdd && String.IsNullOrWhiteSpace(channel.Text))){
                status.Text="Enter 1–10 channel names, without URLs.";return;
            }
            var session=current=new CancellationTokenSource();
            var ct=session.Token;
            var samples=stats=new ConcurrentDictionary<string,ChatSummary>();
            foreach(var name in names)samples.TryAdd(name,new ChatSummary());
            channel.IsEnabled=false;
            start.Content="Disconnect";help.Visibility=save.Visibility=Visibility.Collapsed;
            status.Text=TwitchClient.HasSession?"Restoring saved Twitch sign-in…":"Contacting Twitch…";summary.Text="";
            Action<Action> ui=action=>w.Dispatcher.BeginInvoke(new Action(()=>{if(current==session)action();}));
            string end="Disconnected";
            bool transient=false;
            try{
                using(var twitch=new TwitchClient(clientId)){
                    active=twitch;
                    await Task.Run(()=>twitch.ConnectAsync((url,key)=>ui(()=>{
                        Uri uri;
                        if(!Uri.TryCreate(url,UriKind.Absolute,out uri)||uri.Scheme!="https"||
                            (uri.Host!="www.twitch.tv" && uri.Host!="twitch.tv" && uri.Host!="id.twitch.tv")){
                            stop();status.Text="Unrecognized authorization address.";return;
                        }
                        link=url;code.Text="Device code   "+key;
                        badge.Content="Stream recaps";
                        verify.Visibility=code.Visibility=Visibility.Visible;
                        status.Text="Choose Authorize and enter this code on Twitch. Do not share it.";
                    }),ct),ct);
                    if(current!=session)return;
                    verify.Visibility=code.Visibility=Visibility.Collapsed;code.Text="";link=null;
                    if(names.Length==0){
                        persist(true);
                        status.Text="Waiting for a Twitch stream · View a channel on the selected monitor with public page titles enabled.";
                        while(current==session && prefs.AutoAdd){
                            string viewed=RecapPreferences.Viewed(EhkoBridge.Read(),settings);
                            if(viewed!=""){
                                names=new[]{viewed};samples.TryAdd(viewed,new ChatSummary());break;
                            }
                            await Task.Delay(1500,ct);
                        }
                        if(current!=session||names.Length==0)return;
                    }
                    status.Text="Joining Twitch…";timer.Start();update();
                    await Task.Run(()=>twitch.ListenAsync(names,(name,text)=>{ChatSummary chat;if(!ct.IsCancellationRequested&&samples.TryGetValue(name,out chat))chat.Add(text);},
                        msg=>ui(()=>{
                            if(String.IsNullOrWhiteSpace(channel.Text))channel.Text=String.Join(", ",names);
                            failures=0;extra.Visibility=Visibility.Visible;
                            pollGames();
                            badge.Content="Stream recaps";
                            try{if(listening==null)listening=new EventWaitHandle(true,EventResetMode.ManualReset,@"Local\EHKOAI_Twitch_Connected");}catch{}
                            status.Text=msg+" · Sign-in saved";persist(true);
                        }),ct),ct);
                }
            }catch(OperationCanceledException){end="Session ended. Connect to try again.";}
            catch(InvalidOperationException ex){
                end=ex.Message;
                transient=link==null && (end.StartsWith("Twitch chat disconnected") ||
                    end.StartsWith("Twitch sign-in timed out") || end.StartsWith("Twitch could not complete") ||
                    end.StartsWith("Twitch chat closed") || end.StartsWith("Twitch authorization ended"));
            }
            catch{end="Could not reach Twitch. Check the connection and try again.";transient=link==null;}
            finally{
                if(current==session){
                    stop();status.Text=end;
                    if(transient&&prefs.Resume&&TwitchClient.HasSession){
                        int delay=15<<Math.Min(4,failures++);
                        retry.Interval=TimeSpan.FromSeconds(delay);
                        start.Content="Disconnect";channel.IsEnabled=false;save.Visibility=Visibility.Collapsed;
                        status.Text="Connection lost. Retrying in "+delay+" seconds.";
                        badge.Content="Stream recaps";retry.Start();
                    }
                }
                session.Dispose();
            }
        };
#if PREVIEW
        body.Measure(new Size(462,Double.PositiveInfinity));
        Console.WriteLine("Recap content height: "+body.DesiredSize.Height);
        closing=true;w.Close();
#else
        if(background){if(resumeTwitch)start.RaiseEvent(new RoutedEventArgs(Button.ClickEvent));}
        else w.Show();
#endif
    }
}
