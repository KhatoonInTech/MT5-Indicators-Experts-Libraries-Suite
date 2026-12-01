"""Execute Gold history readiness and timeframe selection without terminal data."""
from pathlib import Path
import re, shutil, subprocess, tempfile
root=Path(__file__).resolve().parents[2]
inc=root/'Include/Custom/Marcotrades'
engine=(inc/'gold_deVanci_backtest.mqh').read_text(encoding='utf-8-sig')
indicator=(root/'Indicators/Custom/Marcotrades/gold_deVanci_trades.mq5').read_text(encoding='utf-8-sig')
def method(source,name):
 m=re.search(r'^   (?:static )?\w+\s+'+name+r'\(',source,re.M)
 a=source.index('{',m.end());b=a+1;depth=1
 while depth:
  depth+=(source[b]=='{')-(source[b]=='}');b+=1
 return source[m.start():b]
def adapt(s):
 s=s.replace('ENUM_TIMEFRAMES &result[]','std::vector<int> &result')
 return re.sub(r'\b(MqlRates|ENUM_TIMEFRAMES) (\w+)\[\];',r'std::vector<\1> \2;',s)
# Catch new runtime M1 assumptions without forbidding the selectable M1 input.
assert not re.search(r'\bPERIOD_M1\b',engine)
assert 'new CMarcoM1LBContext(EntryFrame())' in engine
assert 'Timeframes(intermediate,m_tradeTF,EntryFrame())' in engine
assert 'm_sim.startTime,EntryFrame())' in engine
assert 'historyStart,entryFrame)' in indicator
assert 'trade.opened + 60' not in indicator
assert 'm_sim.run_time[i]+PeriodSeconds(ExecutionTF())' in engine
assert 'm_sim.rejectionRates[m_sim.nextRejection].time + PeriodSeconds(EntryFrame())' in engine
enum=re.search(r'enum ENUM_MARCO_ENTRY_TF\s*\{.*?\};',engine,re.S).group()
mock=r'''
#include <vector>
#include <string>
#include <algorithm>
#include <iostream>
#include <cstdlib>
using datetime=long long;using string=std::string;using ENUM_TIMEFRAMES=int;
enum {PERIOD_CURRENT=0,PERIOD_M1=1,PERIOD_M2=2,PERIOD_M3=3,PERIOD_M4=4,PERIOD_M5=5,PERIOD_M6=6,PERIOD_M10=10,PERIOD_M12=12,PERIOD_M15=15,PERIOD_M20=20,PERIOD_M30=30,
 PERIOD_H1=16385,PERIOD_H2=16386,PERIOD_H3=16387,PERIOD_H4=16388,PERIOD_H6=16390,PERIOD_H8=16392,PERIOD_H12=16396,PERIOD_D1=16408,PERIOD_W1=32769};
enum {SERIES_SYNCHRONIZED=1,TIME_DATE=1,TIME_SECONDS=2};
int PeriodSeconds(int tf){return tf==PERIOD_W1?604800:tf>=16384?(tf-16384)*3600:tf*60;}
template<class T>int ArraySize(const std::vector<T>&v){return (int)v.size();}
template<class T,int N>int ArraySize(T (&)[N]){return N;}
template<class T>void ArrayResize(std::vector<T>&v,int n){v.resize(n);}
double MathMin(double a,double b){return std::min(a,b);}double MathMax(double a,double b){return std::max(a,b);}
struct MqlRates {datetime time;};
std::vector<int> requested,lookups,syncs;int unavailable=-1;
void ResetLastError(){}int GetLastError(){return 0;}
template<class...T>string StringFormat(T...){return "diagnostic";}
string TimeToString(datetime,int){return "time";}string EnumToString(int tf){return std::to_string(tf);}
bool SeriesInfoInteger(string,int tf,int){syncs.push_back(tf);return tf!=unavailable;}
int CopyRates(string,int tf,datetime end,int,std::vector<MqlRates>&v){lookups.push_back(tf);v={{end-86400}};return 1;}
struct Calculations{int Rates(string,int tf,datetime start,datetime,std::vector<MqlRates>&v){requested.push_back(tf);v={{start},{start+PeriodSeconds(tf)},{start+2*PeriodSeconds(tf)}};return 3;}}g_marcoCalculations;
'''
parts=[mock,enum,adapt((inc/'history_context.mqh').read_text(encoding='utf-8-sig')),
       'class CMarcoMomentumContexts {public:'+adapt(method((inc/'momentum_context.mqh').read_text(),'Timeframes'))+'};',
       'class Engine {public: int m_entryTF=1,m_tradeTF=5,m_tpVicinityTF=1,m_zzDepth=1; bool m_enableVicinityExit=true,m_applyEntryPolicyToPreventionExits=true; string m_symbol="X",m_historyDiagnostic; datetime m_startWindow=864000,m_endWindow=950400;',
       re.search(r'ENUM_TIMEFRAMES EntryFrame\(\) \{[^}]+\}',engine).group(),adapt(method(engine,'HistoryReady')),'};']
parts.append(r'''
int checks=0;
#define CHECK(x) do{++checks;if(!(x)){std::cerr<<"Failed "<<__LINE__<<": "<<#x<<"\n";std::exit(1);}}while(0)
void clear(){requested.clear();lookups.clear();syncs.clear();unavailable=-1;}
int main(){
 for(int setup:std::vector<int>{1,2,3,5,15,PERIOD_H1})for(int selected:std::vector<int>{0,1,2,3,5,15,30,PERIOD_H1,PERIOD_H4,PERIOD_D1}){
  Engine e;e.m_tradeTF=setup;e.m_entryTF=selected;e.m_tpVicinityTF=e.EntryFrame();
  int entry=selected==0?setup:selected;CHECK(e.EntryFrame()==entry);
  clear();CHECK(e.HistoryReady());CHECK(lookups==std::vector<int>{entry});
  CHECK(requested[0]==setup&&requested[1]==entry&&requested[2]==entry);
  for(int i=3;i<(int)requested.size();i++){
   CHECK(PeriodSeconds(requested[i])>std::min(PeriodSeconds(setup),PeriodSeconds(entry)));
   CHECK(PeriodSeconds(requested[i])<std::max(PeriodSeconds(setup),PeriodSeconds(entry)));
  }
  if(setup!=1&&entry!=1){CHECK(std::find(requested.begin(),requested.end(),1)==requested.end());CHECK(std::find(syncs.begin(),syncs.end(),1)==syncs.end());}
  clear();unavailable=entry;CHECK(!e.HistoryReady());CHECK(!e.m_historyDiagnostic.empty());
  for(int tf:lookups)CHECK(tf==entry); // Retry diagnostics must request the same selected stream.
  if(setup!=entry){clear();unavailable=setup;CHECK(!e.HistoryReady());}
 }
 clear();datetime start=0;CHECK(CMarcoHistoryContext::ResolveStart("X",864000,start));
 CHECK(lookups==std::vector<int>{1}); // Shared callers retain their original default.
 std::cout<<checks<<" Gold selected-timeframe/history checks passed\n";
}
''')
with tempfile.TemporaryDirectory(prefix='gold_tf_audit_') as folder:
 cpp,exe=Path(folder)/'test.cpp',Path(folder)/'test.exe';cpp.write_text('\n'.join(parts))
 subprocess.run([shutil.which('g++') or 'C:/MinGW/bin/g++.exe','-std=c++17',str(cpp),'-o',str(exe)],check=True)
 subprocess.run([str(exe)],check=True)
