"""Exercise worker Advance with entry candles longer than its refresh cadence."""
from pathlib import Path
import subprocess,tempfile
root=Path(__file__).resolve().parents[2]
s=(root/'Experts/Custom EAs/Marcotrades/marco_recovery_worker.mq5').read_text(encoding='utf-8-sig')
start=s.index('bool Advance(');end=s.index('int RecordIndex(',start)
method=s[start:end].replace('worker_items[i].','worker_items[i]->').replace('s.nextBar','s->nextBar').replace('s.run_copy','s->run_copy').replace('s.run_time','s->run_time').replace('m_sim.nextBar','m_sim->nextBar').replace('m_sim.run_copy','m_sim->run_copy').replace('m_sim.run_time','m_sim->run_time')
source=r'''
#include <vector>
#include <string>
#include <iostream>
#include <cstdlib>
using datetime=long long;using ulong=unsigned long long;using string=std::string;
const int PERIOD_M1=1;datetime now=0;ulong clockCalls=0;
datetime TimeCurrent(){return now;}datetime iTime(string,int,int){return now-now%60;}
ulong GetTickCount64(){return ++clockCalls;}
int PeriodSeconds(int tf){return tf*60;}
struct CMarcoSimulationState{int nextBar=0,run_copy=0;std::vector<datetime> run_time;};
struct Clusters{void RetireCompleted(){}};
struct CMarcoBacktestInstance{
 static Clusters s_clusters;CMarcoSimulationState data;CMarcoSimulationState *m_sim=&data;
 datetime m_startWindow=1,m_endWindow=0;int frame=1;std::vector<datetime> executed;
 bool HistoryReady(){return true;}bool RecoveryExtend(datetime){return true;}
 int EntryFrame(){return frame;}
 void RegisterPreparedClusters(datetime){}void RegisterPreparedTFPreferences(datetime){}
};Clusters CMarcoBacktestInstance::s_clusters;
bool edge=true;struct CMarcoPivotEntry{static bool Enabled(){return edge;}};
struct CMarcoSimulationBatch{
 static bool Run(CMarcoBacktestInstance *p,int,datetime at,bool=false,bool prepare=false){
  if(!prepare){p->executed.push_back(at);p->m_sim->nextBar++;}return true;
 }
};
std::vector<string> worker_symbols={"TEST"};std::vector<int> worker_first={0},worker_ends={1};
std::vector<datetime> worker_refreshed={0},worker_covered={0};
std::vector<CMarcoBacktestInstance*> worker_items;int worker_simConfig=0;
void ReleaseWorker(){std::abort();}
int checks=0;
#define check(x) do{checks++;if(!(x)){std::cerr<<"worker clock "<<__LINE__<<" "<<#x<<"\n";std::exit(1);}}while(0)
'''+method+r'''
int main(){
 for(int tf:{1,2,3,5,15}){
  CMarcoBacktestInstance p;p.frame=tf;int sec=tf*60;
  datetime start=sec*20;p.data.run_time={start,start+sec};p.data.run_copy=2;
  worker_items={&p};worker_covered[0]=worker_refreshed[0]=0;clockCalls=0;edge=true;
  now=start;check(Advance(0,10000));check(p.executed.empty());
  for(int delta=60;delta<sec;delta+=60){
   now=start+delta;check(Advance(0,10000));check(p.executed.empty());
   check(worker_covered[0]==now); // live freshness is not held at the old entry-bar open
  }
  now=start+sec;check(Advance(0,10000));
  check(p.executed==std::vector<datetime>{start});check(p.data.nextBar==1);
  now=start+2*sec;check(Advance(0,10000));check(p.executed.size()==2);
  now+=60;check(Advance(0,10000));check(worker_covered[0]==now);
  // Immediate-after-confirmation mode can execute at the new selected bar's open.
  CMarcoBacktestInstance immediate;immediate.frame=tf;immediate.data.run_time={start};immediate.data.run_copy=1;
  worker_items={&immediate};edge=false;now=start;
  check(Advance(0,10000));check(immediate.executed==std::vector<datetime>{start});
 }
 std::cout<<checks<<" recovery selected-candle scheduling checks passed\n";
}
'''
with tempfile.TemporaryDirectory(prefix='marco_worker_entry_clock_') as d:
 cpp=Path(d)/'test.cpp';exe=Path(d)/'test.exe';cpp.write_text(source)
 subprocess.run([r'C:/MinGW/bin/g++.exe','-std=c++17','-O2',str(cpp),'-o',str(exe)],check=True)
 subprocess.run([str(exe)],check=True)
