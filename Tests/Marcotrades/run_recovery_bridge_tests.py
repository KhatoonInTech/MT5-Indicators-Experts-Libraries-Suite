"""Exercise the production bridge with deterministic terminal/file adapters; no MT5 orders."""
from pathlib import Path
import re,subprocess,tempfile
root=Path(__file__).resolve().parents[2]
folder=root/'Include/Custom/Marcotrades'
parts=[]
for name in ['missed_entry_recovery','recovery_config','recovery_wire','recovery_client']:
 s=(folder/(name+'.mqh')).read_text(encoding='utf-8-sig')
 s=re.sub(r'^#include[^\n]+','',s,flags=re.M)
 s=s.replace('datetime m_coverage[],m_started,m_heartbeat;','datetime m_coverage[];datetime m_started,m_heartbeat;')
 s=s.replace('bool m_dirty[],m_active;','bool m_dirty[];bool m_active;')
 s=re.sub(r'\b(const\s+)?(\w+)\s+&(\w+)\[\]',lambda m:('const ' if m[1] else '')+'std::vector<'+m[2]+'> &'+m[3],s)
 s=re.sub(r'\b(\w+)\s+(m_symbols\[\],m_waiting\[\])',r'std::vector<\1> m_symbols,m_waiting',s)
 s=re.sub(r'\b(\w+)\s+(\w+)\[\]',r'std::vector<\1> \2',s)
 s=s.replace('private:','public:')
 s=re.sub(r'\(string\)([\w.]+(?:\([^()]*\))?)',r'str(\1)',s)
 s=re.sub(r'\blong\b','long long',s)
 parts.append(s)
prefix=r'''
#include <algorithm>
#include <cmath>
#include <iostream>
#include <sstream>
#include <iomanip>
#include <string>
#include <vector>
#include <map>
#include <cstdlib>
using string=std::string;using datetime=long long;using ulong=unsigned long long;
using ENUM_TIMEFRAMES=int;int PeriodSeconds(int tf){return tf*60;}
const int FILE_WRITE=1,FILE_READ=2,FILE_CSV=4,FILE_ANSI=8,FILE_REWRITE=16,CP_UTF8=65001,INVALID_HANDLE=-1;
const int ACCOUNT_LOGIN=1,ACCOUNT_SERVER=2,ACCOUNT_BALANCE=3,CHARTEVENT_CUSTOM=1000,TIME_DATE=1,TIME_SECONDS=2;
long long clockNow=200000,wallNow=200000,chart=123,account=77,stamp=123456,monotonic=1000;
long long TimeCurrent(){return clockNow;}long long TimeLocal(){return wallNow;}long long ChartID(){return chart;}
long long GetMicrosecondCount(){return ++stamp;}ulong GetTickCount64(){return monotonic;}
long long AccountInfoInteger(int){return account;}string AccountInfoString(int){return "TEST-SERVER";}double AccountInfoDouble(int){return 10000;}
string str(string s){return s;}string str(const char* s){return s;}template<class T>string str(T x){return std::to_string(x);}
long long StringToInteger(string s){try{return std::stoll(s);}catch(...){return 0;}}
double StringToDouble(string s){try{return std::stod(s);}catch(...){return 0;}}
int StringLen(string s){return (int)s.size();}int StringGetCharacter(string s,int i){return (unsigned char)s.at(i);}
string DoubleToString(double x,int p){std::ostringstream o;o<<std::fixed<<std::setprecision(p)<<x;return o.str();}
string TimeToString(datetime x,int){return str(x);}
int StringSplit(string s,char delim,std::vector<string> &out){out.clear();std::istringstream in(s);string v;while(std::getline(in,v,delim))out.push_back(v);return out.size();}
template<class T>void ZeroMemory(T &s){s=T{};}template<class T>int ArraySize(const std::vector<T> &v){return v.size();}
template<class T>void ArrayResize(std::vector<T> &v,int n){v.resize(n);}template<class T,class U>void ArrayInitialize(std::vector<T> &v,U u){std::fill(v.begin(),v.end(),(T)u);}
bool MathIsValidNumber(double x){return std::isfinite(x);}double MathMax(double a,double b){return std::max(a,b);}double MathAbs(double x){return std::abs(x);}
template<class...T>void Print(T...x){}template<class...T>void PrintFormat(T...x){}
struct MqlTick{datetime time;double bid,ask;long long time_msc;};
bool SymbolInfoTick(string,MqlTick &q){q={clockNow,100,100,clockNow*1000};return true;}
class CMarcoSymbolUnits{public:static double PipSize(string){return .1;}};
std::map<string,double> globals;std::map<string,std::vector<string>> files;
struct Handle{string path;size_t at=0;};std::map<int,Handle> handles;int nextHandle=1;bool writeFailure=false;
datetime GlobalVariableSet(string k,double v){if(writeFailure)return 0;globals[k]=v;return wallNow;}
bool GlobalVariableCheck(string k){return globals.count(k);}
double GlobalVariableGet(string k){return globals[k];}bool GlobalVariableDel(string k){return globals.erase(k);}
int FileOpen(string path,int mode,char,int){if(mode&FILE_WRITE)files[path].clear();else if(!files.count(path))return INVALID_HANDLE;int h=nextHandle++;handles[h]={path,0};return h;}
template<class...T>int FileWrite(int h,T...values){auto &out=files[handles[h].path];(out.push_back(str(values)),...);return sizeof...(values);}
void FileFlush(int){}void FileClose(int h){handles.erase(h);}
string FileReadString(int h){auto &a=handles[h];auto &v=files[a.path];return a.at<v.size()?v[a.at++]:"";}
ulong FileSize(int h){ulong n=0;for(auto &v:files[handles[h].path])n+=v.size()+1;return n;}
bool FileMove(string from,int,string to,int){if(!files.count(from))return false;files[to]=files[from];files.erase(from);return true;}
int checks=0;
#define CHECK(x) do{++checks;if(!(x)){std::cerr<<"Failure line "<<__LINE__<<": "<<#x<<"\n";std::abort();}}while(0)
'''
cases=r'''
SMarcoRecoveryConfig config(){SMarcoRecoveryConfig c{};c.InpEntryTF=1;c.symbols="ETHUSDc";c.timeframes={2,3,4,5};c.started=clockNow;c.capital=10000;c.InpMagicNumber=88;return c;}
SMarcoRecoveryRow row(long long at=199000000){
 SMarcoRecoveryRow r{};r.symbol="ETHUSDc";r.tf=3;r.coverage=clockNow-clockNow%60;r.stop=90;r.finalTP=120;
 CHECK(CMarcoMissedEntryRecovery::Begin(r.state,"LB_ORIGINAL",1,at,100,101,101.1));
 CHECK(CMarcoMissedEntryRecovery::Observe(r.state,clockNow*1000,100,100));return r;
}
void publish(CMarcoRecoveryClient &c,std::vector<SMarcoRecoveryRow> rows){
 CHECK(CMarcoRecoveryWire::Save(c.m_config.token,0,"ETHUSDc",clockNow-clockNow%60,rows));
 c.Event(CHARTEVENT_CUSTOM+MARCO_RECOVERY_EVENT,0,c.m_config.token);c.Pulse();
}
MqlTick quote(){return {clockNow,100,100,clockNow*1000};}
int main(){
 CMarcoRecoveryClient c;auto cfg=config();CHECK(c.Start(cfg));
 SMarcoRecoveryConfig restored{};CHECK(CMarcoRecoveryConfig::Load(CMarcoRecoveryWire::Base(c.m_config.token)+".job",restored));
 for(bool enabled:{false,true}){
  auto stackConfig=c.m_config;stackConfig.InpWaitForOutermostLBTouch=enabled;
  CHECK(CMarcoRecoveryConfig::Save("stack-test.job",stackConfig));
  SMarcoRecoveryConfig stackRestored{};CHECK(CMarcoRecoveryConfig::Load("stack-test.job",stackRestored));
  CHECK(stackRestored.InpWaitForOutermostLBTouch==enabled);
 }

 // Both new unit modes and their percentage values survive the job bridge.
 for(int touchMode:{0,1})for(int clusterMode:{0,1}){
  auto distances=c.m_config;distances.InpProximityMode=touchMode;distances.InpProximityPercent=.123;
  distances.InpClusterToleranceMode=clusterMode;distances.InpClusterTolerancePercent=.456;
  CHECK(CMarcoRecoveryConfig::Save("distance.job",distances));
  SMarcoRecoveryConfig got{};CHECK(CMarcoRecoveryConfig::Load("distance.job",got));
  CHECK(got.InpProximityMode==touchMode && got.InpClusterToleranceMode==clusterMode);
  CHECK(got.InpProximityPercent==.123 && got.InpClusterTolerancePercent==.456);
 }
 // Older jobs load with pip defaults even if this object held percent settings.
 auto &legacy=files["distance.job"];legacy[0]="MARCO_RECOVERY_2";
 for(string name:{"InpProximityMode","InpProximityPercent","InpClusterToleranceMode","InpClusterTolerancePercent"}){
  auto at=std::find(legacy.begin(),legacy.end(),name);CHECK(at!=legacy.end());legacy.erase(at,at+2);
 }
 SMarcoRecoveryConfig legacyConfig{};legacyConfig.InpProximityMode=legacyConfig.InpClusterToleranceMode=1;
 CHECK(CMarcoRecoveryConfig::Load("distance.job",legacyConfig));
 CHECK(legacyConfig.InpProximityMode==0 && legacyConfig.InpClusterToleranceMode==0);
 CHECK(legacyConfig.InpProximityPercent==.01 && legacyConfig.InpClusterTolerancePercent==.01);
 files["distance.job"][0]="MARCO_RECOVERY_INVALID";
 CHECK(!CMarcoRecoveryConfig::Load("distance.job",legacyConfig));
 CHECK(restored.started==clockNow && restored.parent==chart && restored.timeframes==cfg.timeframes && restored.InpMagicNumber==88);
 CHECK(c.Mode("ETHUSDc",3,"LB_ORIGINAL",clockNow-600,clockNow)==-1);
 CHECK(c.Mode("ETHUSDc",3,"FRESH",clockNow+1,clockNow+1)==0); // no helper wait for a new setup
 CHECK(c.Mode("ETHUSDc",3,"PAST_TOUCH",clockNow+1,clockNow+180,clockNow+60)==0); // structural waiting is not a missed entry
 // No helper snapshots: normal confirmations remain independent of touch age.
 for(int age:{59,60,61,540,780,1140,3600})
  CHECK(c.Mode("ETHUSDc",3,"PENDING_STRUCTURE",clockNow+1,clockNow+120+age,clockNow+120)==0);
 // A heartbeat gap must not relabel already-live setups as pre-start history.
 auto savedClock=clockNow,savedWall=wallNow;
 clockNow+=600;wallNow+=600;c.Pulse();CHECK(c.m_started==cfg.started);
 CHECK(c.Mode("ETHUSDc",3,"PENDING_STRUCTURE",cfg.started+1,clockNow,cfg.started+60)==0);
 CHECK(c.Mode("ETHUSDc",3,"PRE_START",cfg.started-1,clockNow,cfg.started-30)==-1);
 clockNow=savedClock;wallNow=savedWall;
 // Reproduce the three reported confirmations with the helper absent or behind.
 struct EntryCase {const char* symbol;int eligible,touch,entry;};
 EntryCase entries[]={{"US500c",9*3600+16*60,9*3600+59*60,10*3600+18*60},
                     {"US30c",6*3600+2*60,12*3600+27*60,12*3600+36*60},
                     {"US500c",6*3600+2*60,12*3600+41*60,12*3600+54*60}};
 for(auto x:entries){
  CMarcoRecoveryClient live;auto setup=config();setup.symbols=x.symbol;CHECK(live.Start(setup));
  for(int lag:{0,60,600}){
   live.m_coverage[0]=lag==0?0:setup.started+x.entry-lag;
   CHECK(live.Mode(x.symbol,2,"WAITING_FOR_STRUCTURE",setup.started+x.eligible,
                   setup.started+x.entry,setup.started+x.touch)==0);
  }
  live.Missed(x.symbol,2,"WAITING_FOR_STRUCTURE");
  CHECK(live.Mode(x.symbol,2,"WAITING_FOR_STRUCTURE",setup.started+x.eligible,
                  setup.started+x.entry,setup.started+x.touch)==-1);
 }
 // Once an original missed entry is published, a new CHoCH/touch cannot bypass it.
 c.Missed("ETHUSDc",3,"FRESH");CHECK(c.Mode("ETHUSDc",3,"FRESH",clockNow+1,clockNow+100)==-1);
 auto r=row();publish(c,{r});CHECK(c.Mode("ETHUSDc",3,"LB_ORIGINAL",clockNow-600,clockNow)==1);
 CHECK(c.Mode("ETHUSDc",3,"LB_ORIGINAL",clockNow+1,clockNow,clockNow)==1); // fresh touch cannot override a published missed entry
 CHECK(c.Event(CHARTEVENT_CUSTOM+MARCO_RECOVERY_EVENT,0,c.m_config.token)); // immediate recheck on a current return
 CHECK(!c.Event(CHARTEVENT_CUSTOM+MARCO_RECOVERY_EVENT,0,"OLD_JOB"));
 CHECK(c.Permit("ETHUSDc",3,"LB_ORIGINAL",1,quote(),.1));
 CHECK(!c.Permit("ETHUSDc",3,"LB_ORIGINAL",-1,quote(),.1));
 auto q=quote();q.ask=101;CHECK(!c.Permit("ETHUSDc",3,"LB_ORIGINAL",1,q,.1));
 q=quote();q.time_msc++;CHECK(!c.Permit("ETHUSDc",3,"LB_ORIGINAL",1,q,.1)); // no stale tail inference
 q=quote();q.bid=99.9;CHECK(!c.Permit("ETHUSDc",3,"LB_ORIGINAL",1,q,.1)); // another quote with the same timestamp
 // Later CHoCH cannot reset original entry. Validate the entire batch first.
 auto changed=r;changed.state.entryMsc+=60000;changed.state.profitMsc-=60000;publish(c,{changed});
 CHECK(c.m_rows[0].state.entryMsc==r.state.entryMsc);
 changed=r;changed.state.entryPrice=101;publish(c,{changed});CHECK(c.m_rows[0].state.entryPrice==100);
 changed=r;changed.tf=10;publish(c,{changed});CHECK(c.m_rows.size()==1);
 publish(c,{r,r});CHECK(c.m_rows.size()==1);
 publish(c,{});CHECK(c.m_rows.size()==1); // helper restart cannot erase the original trade
 // Wrong job/account/symbol/footer and truncated/oversized snapshots are rejected.
 auto path=CMarcoRecoveryWire::Base(c.m_config.token)+"_0.csv";
 for(int field:{0,1,2,3}){
  publish(c,{r});auto before=c.m_rows[0].state.entryMsc;files[path][field]="WRONG";c.m_dirty[0]=true;c.Pulse();CHECK(c.m_rows[0].state.entryMsc==before);
  std::vector<SMarcoRecoveryRow> rows;datetime coverage;CHECK(!CMarcoRecoveryWire::Load(c.m_config.token,0,"ETHUSDc",rows,coverage));
 }
 publish(c,{r});files[path].pop_back();std::vector<SMarcoRecoveryRow> rows;datetime coverage;
 CHECK(!CMarcoRecoveryWire::Load(c.m_config.token,0,"ETHUSDc",rows,coverage));
 publish(c,{r});files[path][0]=string(4*1024*1024+1,'x');CHECK(!CMarcoRecoveryWire::Load(c.m_config.token,0,"ETHUSDc",rows,coverage));
 for(int failure=0;failure<6;failure++){
  changed=r;if(failure==0)changed.state.profitMsc++;if(failure==1)changed.state.lastAsk=99;
  if(failure==2)changed.state.observedMsc=clockNow*1000+60000;if(failure==3)changed.stop=0;
  if(failure==4)changed.finalTP=NAN;if(failure==5)changed.state.direction=0;
  CMarcoRecoveryWire::Save(c.m_config.token,0,"ETHUSDc",clockNow-clockNow%60,std::vector<SMarcoRecoveryRow>{changed});
  CHECK(!CMarcoRecoveryWire::Load(c.m_config.token,0,"ETHUSDc",rows,coverage));
 }
 // Mostly loss skips once and survives a new job/recompile, despite later profit history.
 r.state.lossMsc=r.state.profitMsc;r.state.profitMsc=0;publish(c,{r});
 CHECK(c.Ready("ETHUSDc",3,"LB_ORIGINAL",1,quote(),.1));CHECK(!c.m_rows[0].state.retired); // no permanent skip before broker preflight
 CHECK(!c.Permit("ETHUSDc",3,"LB_ORIGINAL",1,quote(),.1));
 CHECK(c.m_rows[0].state.retired);auto oldToken=c.m_config.token;c.Stop();CHECK(c.Start(cfg));CHECK(c.m_config.token!=oldToken);
 r=row();publish(c,{r});CHECK(c.m_rows[0].state.retired);CHECK(!c.Permit("ETHUSDc",3,"LB_ORIGINAL",1,quote(),.1));
 CHECK(c.Mode("ETHUSDc",3,"LB_ORIGINAL",clockNow-600,clockNow)==-2); // no repeated expensive candidate processing
 // Existing state is monotonic: publication cannot revive an exited trade.
 globals.clear();c.Stop();CHECK(c.Start(cfg));r=row();r.state.virtualClosed=true;publish(c,{r});
 r.state.virtualClosed=false;publish(c,{r});CHECK(c.m_rows[0].state.virtualClosed);
 CHECK(!c.Permit("ETHUSDc",3,"LB_ORIGINAL",1,quote(),.1));
 // Broker-accepted entry remains consumed through helper refresh and restart.
 globals.clear();c.Stop();CHECK(c.Start(cfg));r=row();publish(c,{r});c.Entered("ETHUSDc",3,"LB_ORIGINAL");publish(c,{r});
 CHECK(c.m_rows[0].state.entered);CHECK(!c.Permit("ETHUSDc",3,"LB_ORIGINAL",1,quote(),.1));
 c.Stop();CHECK(c.Start(cfg));publish(c,{r});CHECK(c.m_rows[0].state.retired);
 c.Stop();chart=134153681753332216LL;CHECK(c.Start(cfg));
 CHECK(CMarcoRecoveryConfig::Load(CMarcoRecoveryWire::Base(c.m_config.token)+".job",restored));CHECK(restored.parent==chart);
 oldToken=c.m_config.token;c.Stop();CHECK(c.Start(cfg));CHECK(oldToken!=c.m_config.token); // distinct generations within the same second
 // A published entry is not marked late at an intervening M1 boundary.
 for(int frame:{0,3,5}){
  globals.clear();CMarcoRecoveryClient selected;auto chosen=config();chosen.InpEntryTF=frame;
  CHECK(selected.Start(chosen));int seconds=(frame==0?3:frame)*60;
  datetime opened=(clockNow/seconds)*seconds;
  auto original=row(opened*1000);selected.m_rows={original};
  CHECK(selected.Mode("ETHUSDc",3,"LB_ORIGINAL",clockNow+1,opened+seconds-1)==0);
  CHECK(selected.Mode("ETHUSDc",3,"LB_ORIGINAL",clockNow+1,opened+seconds)==1);
 }
 std::cout<<checks<<" recovery bridge assertions passed: config/wire, identity, stale data, restart, consumption\n";
}
'''
# MQL array refs accept named arrays; use a named vector for the one test temporary.
cases=cases.replace('CMarcoRecoveryWire::Save(c.m_config.token,0,"ETHUSDc",clockNow-clockNow%60,std::vector<SMarcoRecoveryRow>{changed});',
 'std::vector<SMarcoRecoveryRow> bad{changed};CMarcoRecoveryWire::Save(c.m_config.token,0,"ETHUSDc",clockNow-clockNow%60,bad);')
with tempfile.TemporaryDirectory(prefix='marco_recovery_bridge_') as tmp:
 cpp=Path(tmp)/'test.cpp';exe=Path(tmp)/'test.exe'
 cpp.write_text(prefix+'\n'.join(parts)+cases,encoding='utf8')
 subprocess.run([r'C:\MinGW\bin\g++.exe','-std=c++17','-O2',str(cpp),'-o',str(exe)],check=True)
 subprocess.run([str(exe)],check=True)
