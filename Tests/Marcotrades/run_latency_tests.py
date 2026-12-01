"""Execute production queue, candle pool and identity index with deterministic I/O.

No terminal, account or broker access. C++ adaptation changes syntax only.
"""
from pathlib import Path
import re
import subprocess
import tempfile

ROOT = Path(__file__).resolve().parents[2]
OUT = Path(tempfile.mkdtemp(prefix="marco_latency_tests_"))


def adapt(source):
    source = re.sub(r'^#(?:include|property).*$', '', source, flags=re.M)
    source = re.sub(r'\b(\w+)\*\s+&(\w+)\[\]', r'std::vector<\1*> &\2', source)
    source = re.sub(r'\b(\w+)\s+&(\w+)\[\]', r'std::vector<\1> &\2', source)
    source = re.sub(r'\b(\w+)\s*\*\s*(\w+)\[\];', r'std::vector<\1*> \2;', source)
    source = re.sub(r'\b(\w+)\s+(\w+)\[\];', r'std::vector<\1> \2;', source)
    source = source.replace('c.', 'c->').replace('item.', 'item->').replace('instance.', 'instance->')
    source = re.sub(r'(items\[[^\]]+\])\.', r'\1->', source)
    return source


mock = r'''
#include <algorithm>
#include <cassert>
#include <cstdio>
#include <iostream>
#include <string>
#include <vector>
using string=std::string; using datetime=long long; using ENUM_TIMEFRAMES=int; using ulong=unsigned long;
const int PERIOD_M1=1,SERIES_SYNCHRONIZED=1,TIME_DATE=1,TIME_MINUTES=2;
struct MqlRates {datetime time; double open,high,low,close; long tick_volume;};
template<class T> int ArraySize(const std::vector<T>&v){return (int)v.size();}
template<class T> int ArrayResize(std::vector<T>&v,int n,int=0){v.resize(n);return n;}
template<class T> int ArrayCopy(std::vector<T>&a,const std::vector<T>&b){a=b;return (int)a.size();}
int StringCompare(string a,string b){return a.compare(b);}
template<class... T> string StringFormat(const char*f,T... x){char b[1024];snprintf(b,sizeof(b),f,x...);return b;}
string StringFormat(string f,string symbol,string at,int pass,int count){return symbol+at+std::to_string(pass)+std::to_string(count);}
string TimeToString(datetime t,int){return std::to_string(t);} string EnumToString(int v){return std::to_string(v);}
template<class... T> void Print(T...){} template<class... T> void PrintFormat(T...){}
bool syncHistory=true; int reads=0; double revised=10;
bool SeriesInfoInteger(string,int,int){return syncHistory;}
datetime iTime(string,int,int){return 120;}
int CopyRates(string,int,datetime from,datetime through,std::vector<MqlRates>&out){
 reads++;out.clear();if(!syncHistory)return -1;
 for(datetime at=from;at<=through;at+=60)out.push_back({at,revised,revised+2,revised-2,revised+1,100});
 return out.size();
}
'''
context = (ROOT/'Include/Custom/Marcotrades/calculation_context.mqh').read_text()
pool = (ROOT/'Include/Custom/Marcotrades/calculation_pool.mqh').read_text()
queue = (ROOT/'Include/Custom/Marcotrades/replay_queue.mqh').read_text()
queue_mocks = r'''
enum ENUM_MARCO_REPLAY_STATE { REPLAY_PENDING_HISTORY,REPLAY_READY,REPLAY_RUNNING,REPLAY_COMPLETE,REPLAY_SKIPPED };
struct SMarcoSimulationConfig {};
struct CMarcoHistoryContext {static datetime DayStart(datetime t){return t-t%86400;}};
std::vector<string> execution;
struct CMarcoBacktestInstance {
 string m_symbol,m_historyDiagnostic="missing";int m_tradeTF=2,m_tpVicinityTF=1;
 datetime m_startWindow=86400,m_endWindow=172800;
 bool m_enableVicinityExit=false,m_simComplete=false,m_simFailed=false;
 ENUM_MARCO_REPLAY_STATE m_replayState=REPLAY_PENDING_HISTORY;
 int attempts=0,resets=0,result=0;bool first=false,second=false;
 CMarcoBacktestInstance(string s="",int tf=2,bool a=true,bool b=true):m_symbol(s),m_tradeTF(tf),first(a),second(b){}
 template<class...T> void Init(T...){}
 bool HistoryReady(){return ++attempts==1?first:second;}
 void ResetReplay(){resets++;result=0;m_simComplete=false;m_simFailed=false;}
 static void ResetGlobalTrades(){}
 datetime NextSimulationTime(){return m_simComplete?0:90000;}
};
struct CMarcoSimulationBatch {
 static bool Pump(std::vector<CMarcoBacktestInstance*>&v,int first,int end,const SMarcoSimulationConfig&,int budget){
  assert(budget==50);int members=0;
  for(int i=first;i<end;i++)if(!v[i]->m_simComplete)members++;
  for(int phase=0;phase<2;phase++)for(int i=first;i<end;i++)if(!v[i]->m_simComplete)
   execution.push_back(v[i]->m_symbol+std::to_string(v[i]->m_tradeTF)+":"+std::to_string(phase));
  for(int i=first;i<end;i++)if(!v[i]->m_simComplete){v[i]->result=members;v[i]->m_simComplete=true;v[i]->m_replayState=REPLAY_COMPLETE;}
  return true;
 }
};
'''

indicator=(ROOT/'Indicators/Custom/Marcotrades/marco_backtest_trades.mq5').read_text(encoding='utf-8-sig')
a=indicator.index('bool PrepareClusterSimulation()');b=indicator.index('\nvoid RunNextScenarios()',a)
prepare=indicator[a:b]
inputs='\n'.join('int '+name+'=1;' for name in sorted(set(re.findall(r'\bInp\w+',prepare))))
indicator_mocks=r'''
std::vector<int>g_setupTFs={2,3};std::vector<CMarcoBacktestInstance*>g_clusterInstances;
CMarcoReplayQueue g_replayQueue;bool g_replayReady=false;string g_progress,_Symbol="TEST";
ulong g_progressAt=0;int g_waitAttempts=0,g_simulationVicinityTF=1;datetime g_windowEnd=172800;
struct Finance{string error;bool Prepare(string){return true;}}g_marcoIndicatorFinance;
SMarcoSimulationConfig ClusterSimulationConfig(){return {};}
ulong GetTickCount64(){return 100;}void DrawAll(){}void EventKillTimer(){}
template<class...T>void Comment(T...){}
'''


live=(ROOT/'Include/Custom/Marcotrades/marco_live_auto.mqh').read_text(encoding='utf-8-sig')
a=live.index('   void BuildSymbolGroups()');b=live.index('   CTrade ',a)
group_source='class LiveGroups {public: std::vector<CMarcoBacktestInstance*> m_instances; int m_total_instances; std::vector<string> m_groupSymbols; std::vector<int> m_groupFirst,m_groupEnd,m_instanceGroup; std::vector<bool> m_groupPrepared,m_groupOK;'+adapt(live[a:b])+'};'
group_source=re.sub(r'(m_instances\[[^\]]+\])\.',r'\1->',group_source)

tests = r'''
int main(){
 CMarcoStringIndex index;for(int i=999;i>=0;i--)index.Add(std::to_string(i));
 for(int i=0;i<1000;i++)assert(index.Contains(std::to_string(i)));
 assert(!index.Contains("unknown"));index.Add("5");index.Clear();assert(!index.Contains("5"));
 std::vector<MqlRates>a,b;
 g_marcoCalculations.BeginCycle();int before=reads;
 for(int i=0;i<14;i++)assert(g_marcoCalculations.Rates("X",1,60,180,a)==3);
 assert(reads==before+1);a[0].close=-1;
 g_marcoCalculations.Rates("X",1,60,180,b);assert(b[0].close==11);
 g_marcoCalculations.Rates("X",2,60,180,b);assert(reads==before+2);
 revised=20;g_marcoCalculations.BeginCycle();g_marcoCalculations.Rates("X",1,60,180,b);assert(b[0].close==21);
 syncHistory=false;g_marcoCalculations.BeginCycle();before=reads;
 g_marcoCalculations.Rates("Y",1,60,180,b);g_marcoCalculations.Rates("Y",1,60,180,b);assert(reads==before+2);
 syncHistory=true;
 CMarcoBacktestInstance a2("A",2,true,true),a3("A",3,false,true),b2("B",2,true,true),c2("C",2,false,false);
 std::vector<CMarcoBacktestInstance*>items={&a2,&a3,&b2,&c2};CMarcoReplayQueue queue;SMarcoSimulationConfig config;
 queue.Init(items);assert(a3.attempts==1);int callbacks=0;
 while(!queue.Pump(items,config))assert(++callbacks<30);
 assert(a2.resets==2 && a3.resets==1 && b2.resets==1 && c2.resets==0);
 assert(a2.result==2 && a3.result==2); // provisional one-TF result was replaced
 assert(a2.attempts==1 && a3.attempts==2 && c2.attempts==2);
 assert(c2.m_replayState==REPLAY_SKIPPED && a2.m_replayState==REPLAY_COMPLETE);
 assert(execution==std::vector<string>({"A2:0","A2:1","B2:0","B2:1","A2:0","A3:0","A2:1","A3:1"}));
 CMarcoBacktestInstance none("NONE",2,false,false);items={&none};queue.Reset();
 assert(!queue.Pump(items,config));assert(none.attempts==1); // no immediate second attempt
 callbacks=0;while(!queue.Pump(items,config))assert(++callbacks<15);
 assert(none.attempts==2 && none.m_replayState==REPLAY_SKIPPED);
 LiveGroups groups;groups.m_instances={&a2,&b2,&a3};groups.m_total_instances=3;groups.BuildSymbolGroups();
 assert(groups.m_groupSymbols.size()==2 && groups.m_instanceGroup==std::vector<int>({0,1,0}));
 assert(groups.m_groupFirst[0]==0 && groups.m_groupEnd[0]==3);
 callbacks=0;while(!PrepareClusterSimulation())assert(++callbacks<30);
 assert(g_replayReady);delete g_clusterInstances[0];g_clusterInstances[0]=nullptr;
 assert(PrepareClusterSimulation()); // collecting one scenario per tick must not revisit deleted siblings
 delete g_clusterInstances[1];g_clusterInstances.clear();
 std::cout<<"Pool/index/queue tests passed; identical range reads: 14 -> 1 (92.86% fewer).\n";
}
'''
cpp=OUT/'latency.cpp';exe=OUT/'latency.exe'
cpp.write_text(mock+adapt(context)+adapt(pool)+queue_mocks+adapt(queue)+inputs+indicator_mocks+adapt(prepare)+group_source+tests,encoding='utf-8')
subprocess.run([r'C:\MinGW\bin\g++.exe','-std=c++17','-O2',str(cpp),'-o',str(exe)],check=True)
subprocess.run([str(exe)],check=True)
print('Artifacts:', OUT)
