"""Production entry-TF mitigation veto: direction, history timing, source interval and permanence."""
from pathlib import Path
import re,subprocess,tempfile
root=Path(__file__).resolve().parents[2]
engine=(root/'Include/Custom/Marcotrades/gold_deVanci_backtest.mqh').read_text()
policy=(root/'Include/Custom/Marcotrades/gold_deVanci_entry.mqh').read_text()
def method(name):
 m=re.search(r'^   \w+\s+'+name+r'\(',engine,re.M);a=engine.index('{',m.end());b=a+1;d=1
 while d:d+=(engine[b]=='{')-(engine[b]=='}');b+=1
 s=engine[m.start():b].replace("goldGuardInd.","ind.") # Fixture supplies the dedicated guard history.
 for p in ['ind','opposite','m1LBContext']:s=s.replace(p+'.',p+'->')
 return s
mock=r'''
#include <cmath>
#include <iostream>
#include <string>
#include <vector>
using datetime=long long;using string=std::string;
enum {TIME_DATE=1,TIME_SECONDS=2};
template<class T>int ArraySize(const std::vector<T>&v){return v.size();}
template<class...T>void PrintFormat(T...){}
string EnumToString(int t){return std::to_string(t);}string TimeToString(datetime t,int){return std::to_string(t);}
int PeriodSeconds(int tf){return tf*60;}bool MathIsValidNumber(double p){return std::isfinite(p);}
struct CInducementZone {string id="opposing";bool isBullish=true,isInducement=true,structureRejected=false,isMitigated=true;datetime qualifiedTime=400,mitigationTime=550;};
struct Zones {std::vector<CInducementZone*> data;int Total(){return data.size();}CInducementZone* At(int i){return data.at(i);}};
struct Ind {Zones m_zones;};
'''
classes='''class EntryGuard {public: int frame=1;Ind* ind;
std::vector<datetime> times,goldLowStarts,goldHighStarts;std::vector<double> lows,highs;
'''+method('OpposingIndMitigation')+'''};
struct Cached {bool indEntry=true,isBullish=false,sourceActive=true,isMitigated=false;int touchCount=0;
datetime entryTriggerTime=600,indAvailable=900,mitigationTime=0;double zoneLow=80,zoneHigh=120;string id="setup";};
struct CTradeRejection {static void Retire(int&count,bool&used,datetime&at,datetime now){count=1;used=true;at=now;}};
class Candidate {public:int m_tradeTF=3,selected=1;string m_symbol="X";EntryGuard* m1LBContext=nullptr;std::vector<Cached>m_htf_lbs;
int EntryFrame(){return selected;}
'''+method('SkipEntryTFIndLink')+'};'
cases=r'''
int checks=0;
#define CHECK(x) do{checks++;if(!(x)){std::cerr<<"Failed line "<<__LINE__<<": "<<#x<<"\n";return 1;}}while(0)
int main(){
for(bool buy:{false,true})for(int tf:{1,2,3,5,60}){
 CInducementZone zone;zone.isBullish=!buy;Ind ind;ind.m_zones.data={&zone};
 EntryGuard e;e.ind=&ind;e.frame=tf;e.times={600};e.goldLowStarts={500};e.goldHighStarts={500};e.lows={70};e.highs={130};string id;
 datetime now=600+tf*60;
 CHECK(e.OpposingIndMitigation(buy,600,900,80,120,now,id));CHECK(id=="opposing");
 CHECK(!e.OpposingIndMitigation(buy,600,900,80,120,now-1,id)); // Unclosed entry candle.
 zone.isBullish=buy;CHECK(!e.OpposingIndMitigation(buy,600,900,80,120,now,id));zone.isBullish=!buy;
 zone.isInducement=false;CHECK(!e.OpposingIndMitigation(buy,600,900,80,120,now,id));zone.isInducement=true;
 zone.structureRejected=true;CHECK(!e.OpposingIndMitigation(buy,600,900,80,120,now,id));zone.structureRejected=false;
 zone.qualifiedTime=551;CHECK(!e.OpposingIndMitigation(buy,600,900,80,120,now,id));zone.qualifiedTime=400;
 zone.mitigationTime=499;CHECK(!e.OpposingIndMitigation(buy,600,900,80,120,now,id));zone.mitigationTime=500;
 CHECK(e.OpposingIndMitigation(buy,600,900,80,120,now,id)); // Inclusive approach boundary.
 zone.mitigationTime=600;CHECK(!e.OpposingIndMitigation(buy,600,900,80,120,now,id));zone.mitigationTime=550;
 e.lows={80};e.highs={120};CHECK(!e.OpposingIndMitigation(buy,600,900,80,120,now,id)); // Touch is not mitigation.
 e.lows={70};e.highs={130};
 Candidate c;c.m_tradeTF=tf==3?4:3;c.selected=tf;c.m1LBContext=&e;Cached state;state.isBullish=buy;c.m_htf_lbs={state};
 CHECK(c.SkipEntryTFIndLink(0,now));CHECK(c.m_htf_lbs[0].isMitigated&&c.m_htf_lbs[0].touchCount==1&&!c.m_htf_lbs[0].sourceActive);
 zone.isMitigated=false;CHECK(!c.SkipEntryTFIndLink(0,now+60));CHECK(c.m_htf_lbs[0].touchCount==1); // Cannot re-arm.
 c.m_htf_lbs={state};zone.isMitigated=true;c.m_tradeTF=tf;
 CHECK(!c.SkipEntryTFIndLink(0,now)); // Same-TF registration already applies the setup guard.
}
// Later recrosses must not replace the first entry-TF candle that mitigated the setup.
CInducementZone z;z.mitigationTime=650;Ind ind;ind.m_zones.data={&z};EntryGuard e;e.ind=&ind;
e.times={600,660,720};e.goldLowStarts={500,500,500};e.goldHighStarts={500,500,500};e.highs={130,130,130};e.lows={70,70,70};string id;
CHECK(!e.OpposingIndMitigation(false,600,900,80,120,900,id));
e.highs[0]=120;CHECK(!e.OpposingIndMitigation(false,600,900,80,120,659,id));
CHECK(e.OpposingIndMitigation(false,600,900,80,120,720,id));
CHECK(!e.OpposingIndMitigation(false,900,960,80,120,960,id));
std::cout<<checks<<" Gold dual-timeframe veto checks passed\n";
}
'''
# Validate the production capture and veto are connected to the selected stream.
context=engine[engine.index('class CMarcoM1LBContext'):engine.index('struct SSimulatedTrade')]
assert 'PeriodSeconds(frame)' in context and 'goldLowStarts[i]=EntryStructureScanStart' in context
assert engine.index('FeedM1EntryBar(m_sim.rejectionRates')<engine.index('if(SkipEntryTFIndLink(k,m_sim.run_time[i]))')<engine.index('if(!ReverseGoldTrades(')
with tempfile.TemporaryDirectory(prefix='gold_entry_tf_link_') as folder:
 cpp,exe=Path(folder)/'test.cpp',Path(folder)/'test.exe'
 cpp.write_text(mock+policy+classes+cases)
 subprocess.run(['C:/MinGW/bin/g++.exe','-std=c++17',str(cpp),'-o',str(exe)],check=True)
 subprocess.run([str(exe)],check=True)
