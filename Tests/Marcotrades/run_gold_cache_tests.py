"""Gold's actual cache/lifecycle: zero timeframe, chart reuse and legacy migration."""
from pathlib import Path
import re
import shutil
import subprocess
import tempfile

root = Path(__file__).resolve().parents[2]
adapter = root/'Tests/Marcotrades/run_indicator_cache_tests.py'
prefix = adapter.read_text().split("cases=r'''", 1)[0]
prefix = prefix.replace('marco_backtest_trades.mq5', 'gold_deVanci_trades.mq5').replace('marco_backtest.mqh', 'gold_deVanci_backtest.mqh')
env = {'__file__': str(adapter)}
exec(compile(prefix, str(adapter), 'exec'), env)
# The generic cache adapter initializes all bools to true; use Gold's real default.
wait_default = re.search(r'input bool InpAlwaysWaitIndMitigatingStructure\s*=\s*(true|false)', env['indicator']).group(1)
assert wait_default == 'false'
env['inputs'] = [re.sub(r'(bool InpAlwaysWaitIndMitigatingStructure=)(true|false)',
                        lambda m: m.group(1)+wait_default, line) for line in env['inputs']]

env['mock'] = env['mock'].replace('int StringFind(const string&s,const string&needle){auto pos=s.find(needle);',
                                'int StringFind(const string&s,const string&needle,int start=0){auto pos=s.find(needle,start);')
env['adapters'] = env['adapters'].replace('const datetime __DATETIME__=424242;', 'datetime __DATETIME__=424242;')
env['adapters'] = env['adapters'].replace('ulong ChartID(){return 1234;}', 'ulong chartID=1234;ulong ChartID(){return chartID;}')
support = r'''
struct CGoldIndMitigation {static void Configure(int) {}};
const int TIME_SECONDS=4,ENTRY_PIVOT_CANDLE_EDGE=1;
int When1Rdrops=0;
class CGoldDeVanciExits{public:static void ConfigureOneRDrop(int){}};
struct SGoldIndExit{string zoneId;datetime mitigation,available,seenEvent;int count;datetime firstOpposing;double protectedReference;bool active,fullExit;};
const int InpTPVicinityTF=0,SL_LOCATION_ENTRY_CANDLE_HL=99;
class CGoldEntryCandleSL{public:static bool Configure(double){return true;}};
struct SGoldProfitFallback{double peakR;datetime seenEvent;int consecutiveOpposing;bool halfTaken,awaitingAdjacent,disabled;};
struct SGoldSweepExit{datetime available,seenEvent;int direction,count;bool active;datetime sweepTime,legStart;bool halfTaken;datetime paidSweep;bool singleStructure;};
struct SGoldSweepSignal{datetime time,available,pivotTime;double pivotPrice;int direction;double sweepPrice;datetime legStart;bool singleStructure;};
struct SGoldSweepRepeat {};
string StringSubstr(const string&s,int start){return s.substr(start);}
std::vector<string> matches;size_t matchIndex=0;
long long FileFindFirst(string mask,string &name){
 matches.clear();matchIndex=0;string dir=mask.substr(0,mask.find('*'));
 for(auto &item:files){
  if(item.first.find(dir)!=0)continue;
  string base=item.first.substr(dir.size());
  if(base.find('_')!=string::npos&&base.size()>4&&base.substr(base.size()-4)==".bin")matches.push_back(base);
 }
 if(matches.empty())return INVALID_HANDLE;
 name=matches[0];return 1;
}
bool FileFindNext(long long,string &name){if(++matchIndex>=matches.size())return false;name=matches[matchIndex];return true;}
void FileFindClose(long long){}
'''
distance_policy=(root/'Include/Custom/Marcotrades/gold_deVanci_ind_distances.mqh').read_text()
support = distance_policy + support
for mode in ('InpProximityMode','InpClusterToleranceMode'):
    for section in ('cache','drawing'):
        env[section]=env[section].replace(mode+',', '(ENUM_GOLD_IND_DISTANCE_MODE)'+mode+',')
cases = r'''
int checks=0;
#define CHECK(x) do{++checks;if(!(x)){std::cerr<<"Failed "<<__LINE__<<": "<<#x<<"\n";std::exit(1);}}while(0)
void complete(){
 CMarcoBacktestInstance instance;instance.m_tradeTF=1;instance.m_wins=1;instance.m_totalRewards=1;
 SSimulatedTrade t{};t.symbol=_Symbol;t.setupType="IND_ENTRY";t.outcome="WIN";t.ticket=6000000000ULL;
 t.direction=1;t.openTime=200;t.closeTime=300;t.openPrice=100;t.slPrice=90;t.tpPrice=140;t.closePrice=120;t.lots=1;t.realizedProfit=40;
 t.tpPlan.direction=1;t.tpPlan.entry=100;t.tpPlan.initialSL=90;t.tpPlan.realizedR=1;t.tpPlan.structureClosed[1]=.2;
 t.goldSweepEntryTF=5;t.tpPlan.count=1;t.tpPlan.kind[0]=4;t.tpPlan.closed[0]=.5;t.tpPlan.exitTime[0]=300;
 instance.m_trades.push_back(t);CollectTrades(&instance);
 g_nextTF=g_setupTFs.size();g_finished=true;g_progress="Complete";CHECK(SaveSimulationCache());
}
int main(){
 CHECK(!InpAlwaysWaitIndMitigatingStructure); // New chart default.
 InpAllSetupTFs=true;InpMaxTrades=20;
 CHECK(OnInit()==INIT_SUCCEEDED);CHECK(!g_finished&&timers==1);CHECK(g_simulationVicinityTF==0);
 string key=g_cacheKey,path=g_cachePath;
 InpAlwaysWaitIndMitigatingStructure=!InpAlwaysWaitIndMitigatingStructure;
 CHECK(SimulationCacheKey()!=key);
 InpAlwaysWaitIndMitigatingStructure=!InpAlwaysWaitIndMitigatingStructure;
 CHECK(SimulationCacheKey()==key);
 CHECK(SimulationCachePath(key).find("1234_")==string::npos);
 complete();auto saved=files.at(path);
 for(int tf:{1,3,5,15,60}){
  OnDeinit(REASON_CHARTCHANGE);_Period=tf;
  CHECK(OnInit()==INIT_SUCCEEDED);CHECK(g_finished&&timers==0);CHECK(g_cacheKey==key&&g_cachePath==path);
  CHECK(g_trades.size()==1&&g_trades[0].ticket==6000000000ULL);CHECK(g_simulationVicinityTF==0);
  CHECK(g_trades[0].plan.structureClosed[1]==.2);
  CHECK(g_trades[0].tf==5&&g_trades[0].plan.kind[0]==4&&g_trades[0].plan.closed[0]==.5&&g_trades[0].plan.exitTime[0]==300);
 }
 // New charts, chart closure and reattachment preserve the same completed history.
 OnDeinit(REASON_CHARTCLOSE);CHECK(files.count(path));chartID=9876;
 CHECK(OnInit()==INIT_SUCCEEDED);CHECK(g_finished&&timers==0);CHECK(g_cachePath==path);
 OnDeinit(REASON_REMOVE);CHECK(files.count(path));CHECK(OnInit()==INIT_SUCCEEDED);CHECK(g_finished&&timers==0);
 OnDeinit(REASON_PARAMETERS);InpShowLabels=!InpShowLabels;InpMaxTrades=1;
 CHECK(OnInit()==INIT_SUCCEEDED);CHECK(g_finished&&timers==0);CHECK(g_cacheKey==key);
 bool exitSetting=InpEnableSLSweptExits;
 OnDeinit(REASON_PARAMETERS);InpEnableSLSweptExits=!exitSetting;
 CHECK(OnInit()==INIT_SUCCEEDED);CHECK(!g_finished&&timers==1);CHECK(g_cacheKey!=key);
 OnDeinit(REASON_PARAMETERS);InpEnableSLSweptExits=exitSetting;
 CHECK(OnInit()==INIT_SUCCEEDED);CHECK(g_finished&&timers==0);CHECK(g_cacheKey==key);
 // Each independent switch and their combination must select a different cache.
 bool savedEntryOverride=InpActiveIndEntryOverride,savedBlockade=InpActiveIndBlockade;
 string splitKeys[4];int splitIndex=0;
 for(bool entry:{false,true})for(bool blockade:{false,true}){
  OnDeinit(REASON_PARAMETERS);InpActiveIndEntryOverride=entry;InpActiveIndBlockade=blockade;
  CHECK(OnInit()==INIT_SUCCEEDED);splitKeys[splitIndex++]=g_cacheKey;
  CHECK(g_finished==(entry==savedEntryOverride&&blockade==savedBlockade));
 }
 for(int a=0;a<4;a++)for(int b=a+1;b<4;b++)CHECK(splitKeys[a]!=splitKeys[b]);
 OnDeinit(REASON_PARAMETERS);InpActiveIndEntryOverride=savedEntryOverride;InpActiveIndBlockade=savedBlockade;
 CHECK(OnInit()==INIT_SUCCEEDED);CHECK(g_finished&&timers==0);CHECK(g_cacheKey==key);
 bool savedInpSLSweptEntryGuardrails=InpSLSweptEntryGuardrails;
 OnDeinit(REASON_PARAMETERS);InpSLSweptEntryGuardrails=!savedInpSLSweptEntryGuardrails;
 CHECK(OnInit()==INIT_SUCCEEDED);CHECK(!g_finished&&timers==1);CHECK(g_cacheKey!=key);
 OnDeinit(REASON_PARAMETERS);InpSLSweptEntryGuardrails=savedInpSLSweptEntryGuardrails;
 CHECK(OnInit()==INIT_SUCCEEDED);CHECK(g_finished&&timers==0);CHECK(g_cacheKey==key);
 bool savedInpSLSweptExitGuardrails=InpSLSweptExitGuardrails;
 OnDeinit(REASON_PARAMETERS);InpSLSweptExitGuardrails=!savedInpSLSweptExitGuardrails;
 CHECK(OnInit()==INIT_SUCCEEDED);CHECK(!g_finished&&timers==1);CHECK(g_cacheKey!=key);
 OnDeinit(REASON_PARAMETERS);InpSLSweptExitGuardrails=savedInpSLSweptExitGuardrails;
 CHECK(OnInit()==INIT_SUCCEEDED);CHECK(g_finished&&timers==0);CHECK(g_cacheKey==key);
 bool savedConfirmation=InpSLSweptActiveIndConfirmation;
 OnDeinit(REASON_PARAMETERS);InpSLSweptActiveIndConfirmation=!savedConfirmation;
 CHECK(OnInit()==INIT_SUCCEEDED);CHECK(!g_finished&&timers==1);CHECK(g_cacheKey!=key);
 OnDeinit(REASON_PARAMETERS);InpSLSweptActiveIndConfirmation=savedConfirmation;
 CHECK(OnInit()==INIT_SUCCEEDED);CHECK(g_finished&&timers==0);CHECK(g_cacheKey==key);
 int savedGuardTouches=InpGuardIndMinTouches;
 OnDeinit(REASON_PARAMETERS);InpGuardIndMinTouches=savedGuardTouches+1;
 CHECK(OnInit()==INIT_SUCCEEDED);CHECK(!g_finished&&timers==1);CHECK(g_cacheKey!=key);
 OnDeinit(REASON_PARAMETERS);InpGuardIndMinTouches=savedGuardTouches;
 CHECK(OnInit()==INIT_SUCCEEDED);CHECK(g_finished&&timers==0);CHECK(g_cacheKey==key);
 for(int invalid:{0,-1}){OnDeinit(REASON_PARAMETERS);InpGuardIndMinTouches=invalid;CHECK(OnInit()==INIT_PARAMETERS_INCORRECT);}
 InpGuardIndMinTouches=1;CHECK(OnInit()==INIT_SUCCEEDED);
 OnDeinit(REASON_PARAMETERS);InpGuardIndMinTouches=savedGuardTouches;
 CHECK(OnInit()==INIT_SUCCEEDED);CHECK(g_finished&&g_cacheKey==key);
 // Each new distance control invalidates completed history independently.
 for(int* setting:{&InpProximityMode,&InpClusterToleranceMode}){
  int old=*setting;OnDeinit(REASON_PARAMETERS);*setting=1-old;
  CHECK(OnInit()==INIT_SUCCEEDED);CHECK(!g_finished&&g_cacheKey!=key);
  OnDeinit(REASON_PARAMETERS);*setting=old;
  CHECK(OnInit()==INIT_SUCCEEDED);CHECK(g_finished&&g_cacheKey==key);
 }
 for(double* setting:{&InpProximityPercent,&InpClusterTolerancePercent}){
  double old=*setting;OnDeinit(REASON_PARAMETERS);*setting=old+.01;
  CHECK(OnInit()==INIT_SUCCEEDED);CHECK(!g_finished&&g_cacheKey!=key);
  OnDeinit(REASON_PARAMETERS);*setting=old;
  CHECK(OnInit()==INIT_SUCCEEDED);CHECK(g_finished&&g_cacheKey==key);
 }
 // An unfinished competing instance must not overwrite complete results.
 g_finished=false;g_nextTF=0;g_trades.clear();CHECK(SaveSimulationCache());CHECK(files.at(path)==saved);
 CHECK(LoadSimulationCache());CHECK(g_finished&&g_trades.size()==1);
 // Only display identity is ignored; symbol and strategy settings still isolate results.
 OnDeinit(REASON_CHARTCHANGE);_Symbol="OTHER";CHECK(OnInit()==INIT_SUCCEEDED);CHECK(!g_finished&&g_trades.empty());
 OnDeinit(REASON_CHARTCHANGE);_Symbol="TEST";CHECK(OnInit()==INIT_SUCCEEDED);CHECK(g_finished&&timers==0);
 OnDeinit(REASON_PARAMETERS);InpMinTouches++;
 CHECK(OnInit()==INIT_SUCCEEDED);CHECK(!g_finished&&timers==1);CHECK(g_cacheKey!=key);
 OnDeinit(REASON_PARAMETERS);InpMinTouches--;
 CHECK(OnInit()==INIT_SUCCEEDED);CHECK(g_finished&&timers==0);
 // Mitigation mode must isolate cached results even when all other inputs match.
 OnDeinit(REASON_PARAMETERS);int savedMitigation=InpIndMitigationMode;InpIndMitigationMode=1-savedMitigation;
 CHECK(OnInit()==INIT_SUCCEEDED);CHECK(!g_finished&&g_cacheKey!=key);
 OnDeinit(REASON_PARAMETERS);InpIndMitigationMode=savedMitigation;
 CHECK(OnInit()==INIT_SUCCEEDED);CHECK(g_finished&&g_cacheKey==key);
 // Recompilation isolates both completed and unfinished prior-build history.
 // Same-build chart switches still reuse results, and legacy migration cannot
 // strip the Build field to resurrect an older build's completed snapshot.
 OnDeinit(REASON_REMOVE);datetime originalBuild=__DATETIME__;__DATETIME__++;
 CHECK(OnInit()==INIT_SUCCEEDED);CHECK(!g_finished&&timers==1&&g_trades.empty());
 CHECK(g_cacheKey!=key&&g_cachePath!=path);CHECK(!CacheKeyMatches(key));
 CHECK(!LoadSimulationCacheFile(path));
 string previousLegacy=GOLD_CACHE_REVISION+"424242|"+key.substr(GOLD_CACHE_REVISION.size());
 CHECK(!CacheKeyMatches(previousLegacy));
 files["marcotrades\\GoldDeVanciIndicatorCache\\9999_111.bin"]=saved;
 FileDelete(g_cachePath); // Remove only this build's fresh empty checkpoint.
 CHECK(!LoadSimulationCache());
 string buildKey=g_cacheKey,buildPath=g_cachePath;complete();
 OnDeinit(REASON_CHARTCHANGE);_Period=15;
 CHECK(OnInit()==INIT_SUCCEEDED);CHECK(g_finished&&timers==0&&g_cacheKey==buildKey);
 OnDeinit(REASON_REMOVE);__DATETIME__++;
 CHECK(OnInit()==INIT_SUCCEEDED);CHECK(!g_finished&&timers==1&&g_trades.empty());
 CHECK(!LoadSimulationCacheFile(buildPath));
 // A pre-build-key cache is also incompatible.
 CHECK(!CacheKeyMatches(key.substr(0,key.find("|Build="))));
 OnDeinit(REASON_REMOVE);__DATETIME__=originalBuild;
 CHECK(OnInit()==INIT_SUCCEEDED);CHECK(g_finished&&timers==0&&g_cacheKey==key);
 // Same-build legacy chart-ID paths can still migrate.
 bool sweepSetting=InpEnableSLSweptEntries;
 OnDeinit(REASON_PARAMETERS);InpEnableSLSweptEntries=!sweepSetting;
 CHECK(OnInit()==INIT_SUCCEEDED);CHECK(!g_finished&&timers==1);CHECK(g_cacheKey!=key);
 OnDeinit(REASON_PARAMETERS);InpEnableSLSweptEntries=sweepSetting;
 CHECK(OnInit()==INIT_SUCCEEDED);CHECK(g_finished&&timers==0);CHECK(g_cacheKey==key);
 string legacyKey=GOLD_CACHE_REVISION+"424242|"+key.substr(GOLD_CACHE_REVISION.size());
 CHECK(CacheKeyMatches(legacyKey));CHECK(!CacheKeyMatches(legacyKey+"changed"));
 CHECK(!CacheKeyMatches("old_strategy|"+legacyKey));
 CHECK(!CacheKeyMatches(GOLD_CACHE_REVISION+"badstamp|"+key.substr(GOLD_CACHE_REVISION.size())));
 string legacyPath="marcotrades\\GoldDeVanciIndicatorCache\\1234_777.bin";
 g_cachePath=legacyPath;g_cacheKey=legacyKey;CHECK(SaveSimulationCache());
 g_cachePath=path;g_cacheKey=key;FileDelete(path);
 OnDeinit(REASON_CHARTCHANGE);chartID=3333;
 CHECK(OnInit()==INIT_SUCCEEDED);CHECK(g_finished&&timers==0);CHECK(files.count(path));CHECK(g_trades.size()==1);
 // Migration chooses the most recent completed snapshot when several charts
 // saved the same strategy with EndWindow=0. Incomplete files cannot replace it.
 OnDeinit(REASON_PARAMETERS);InpEndWindow=0;clockNow=2000;
 CHECK(OnInit()==INIT_SUCCEEDED);complete();string rollingKey=g_cacheKey,rollingPath=g_cachePath;
 g_cacheKey=GOLD_CACHE_REVISION+"111111|"+rollingKey.substr(GOLD_CACHE_REVISION.size());
 g_cachePath="marcotrades\\GoldDeVanciIndicatorCache\\2222_1.bin";CHECK(SaveSimulationCache());
 g_windowEnd=2500;g_cachePath="marcotrades\\GoldDeVanciIndicatorCache\\2222_2.bin";CHECK(SaveSimulationCache());
 g_cacheKey=rollingKey;g_cachePath=rollingPath;FileDelete(rollingPath);
 CHECK(LoadSimulationCache());CHECK(g_finished&&g_windowEnd==2500);CHECK(files.count(rollingPath));
 InpEndWindow=1000;OnDeinit(REASON_PARAMETERS);CHECK(OnInit()==INIT_SUCCEEDED);
 // A failed competing chart cannot overwrite another chart's successful result.
 saved=files.at(path);g_finished=true;g_skipped=1;CHECK(SaveSimulationCache());CHECK(files.at(path)==saved);
 CHECK(LoadSimulationCacheFile(path));CHECK(g_finished&&g_skipped==0);
 // Failed coverage must not be persisted or restored as completed results.
 saved=files.at(path);
 STradeCacheHeader failed{};std::memcpy(&failed,files[path].data(),sizeof(failed));failed.skipped=1;
 std::memcpy(files[path].data(),&failed,sizeof(failed));CHECK(!LoadSimulationCacheFile(path));
 g_finished=true;g_skipped=1;CHECK(SaveSimulationCache());
 CHECK(LoadSimulationCacheFile(path));CHECK(!g_finished&&g_nextTF==0&&g_skipped==0&&g_trades.empty());
 files[path]=saved;CHECK(LoadSimulationCacheFile(path));CHECK(g_finished);
 // A legitimate successful zero-trade replay remains reusable.
 g_trades.clear();CMarcoBacktestInstance::s_global_trades.clear();g_totalTrades=0;g_skipped=0;g_finished=true;
 CHECK(SaveSimulationCache());CHECK(LoadSimulationCacheFile(path));CHECK(g_finished&&g_trades.empty());
 files[path]=saved;CHECK(LoadSimulationCacheFile(path));
 // Truncated/corrupt records and incompatible versions never expose partial history.
 saved=files.at(path);files[path].pop_back();CHECK(!LoadSimulationCacheFile(path));files[path]=saved;
 int32_t oldVersion=50;std::memcpy(files[path].data()+4,&oldVersion,4);
 CHECK(!LoadSimulationCacheFile(path));files[path]=saved;CHECK(LoadSimulationCacheFile(path));
 g_cacheKey+="changed";CHECK(!LoadSimulationCacheFile(path));g_cacheKey=key;
 // A partial checkpoint is not completed history and needs a chronological restart.
 OnDeinit(REASON_PARAMETERS);InpEndWindow=0;InpMinTouches++;clockNow=2000;
 CHECK(OnInit()==INIT_SUCCEEDED);CHECK(!g_finished&&timers==1&&g_windowEnd==2000);
 OnDeinit(REASON_CHARTCHANGE);clockNow=3000;
 CHECK(OnInit()==INIT_SUCCEEDED);CHECK(!g_finished&&timers==1&&g_windowEnd==2000);
 std::cout<<checks<<" Gold cache/lifecycle checks passed\n";
}
'''
indicator = env['indicator']
assert '__DATETIME__' in env['function']('SimulationCacheKey')
assert 'ChartID()' not in env['function']('SimulationCachePath')
assert 'FileDelete(g_cachePath)' not in env['function']('OnDeinit')
with tempfile.TemporaryDirectory(prefix='gold_cache_') as folder:
    cpp, exe = Path(folder)/'test.cpp', Path(folder)/'test.exe'
    source = env['mock'] + env['policy'] + '\n'.join(env['inputs']) + env['adapters'] + support + env['adapt'](env['engine'] + env['cache'] + env['drawing']) + cases
    cpp.write_text(source)
    subprocess.run([shutil.which('g++') or 'C:/MinGW/bin/g++.exe','-std=c++17','-fmax-errors=4',str(cpp),'-o',str(exe)],check=True)
    subprocess.run([str(exe)],check=True)
