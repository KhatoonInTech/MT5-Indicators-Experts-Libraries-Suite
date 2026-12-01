"""Execute Gold sweep IND guard with actual zone/history and ZigZag pivot types."""
from pathlib import Path
import subprocess,tempfile
import re
root=Path(__file__).resolve().parents[2]
adapter=root/'Tests/Marcotrades/run_gold_sweep_link_tests.py'
scope={'__file__':str(adapter)}
exec(compile(adapter.read_text().split("support = r'''",1)[0],str(adapter),'exec'),scope)
env=scope['env']
manager=scope['method']('GoldSweepIndBlocked').replace('m_sim.','m_sim->')
manager+=scope['method']('GoldSweepNearIndBlocked').replace('m_sim.','m_sim->')
manager+=scope['method']('GoldSweepNeedsConfirmation').replace('m_sim.','m_sim->').replace('m_tradeTF,m_sim->indHtf)', 'm_tradeTF,*m_sim->indHtf)')
manager+=scope['method']('GoldSweepPivotIndBlocked').replace('m_sim.','m_sim->').replace('m1LBContext->ind,distance', '*m1LBContext->ind,distance').replace('m_sim->indHtf,distance', '*m_sim->indHtf,distance')
manager=manager.replace('m_htfRejection,m_sim->indHtf,','m_htfRejection,*m_sim->indHtf,')
def production_method(source,name):
 match=re.search(r'   static bool '+name+r'\(',source)
 a=source.index('{',match.end());b=a+1;depth=1
 while depth:
  depth+=(source[b]=='{')-(source[b]=='}');b+=1
 return source[match.start():b]
units=(root/'Include/Custom/Marcotrades/symbol_units.mqh').read_text()
sl=(root/'Include/Custom/Marcotrades/sl_buffer.mqh').read_text()
policy='struct CMarcoSymbolUnits {\n'+production_method(units,'Buffer')+'\n};\n'
policy+=sl[sl.index('enum ENUM_MARCO_SL_BUFFER_MODE'):sl.index('   static bool BufferedStop')]
policy+='};\n'+sl[sl.index('ENUM_MARCO_SL_BUFFER_MODE CMarcoSLBuffer::mode'):sl.index('#endif')]
support=r'''
'''+policy+r'''
struct GuardSim {CInducementLogic goldGuardIndHtf;CInducementLogic* indHtf=nullptr;std::vector<datetime> goldAnchorBar,goldAnchorLow,goldAnchorHigh;};
class Manager {public:
 CMarcoM1LBContext* m1LBContext=nullptr;GuardSim* m_sim=nullptr;CTradeRejectionHistory m_htfRejection;
 int m_tradeTF=3,entryTF=1;string m_symbol="G";int EntryFrame(){return entryTF;}
 double m_slBufferPips=75;double GetPipSize(string){return .01;}
 bool m_slsweptActiveIndConfirmation=true;
 int m_guardIndMinTouches=2;
'''+manager+r'''
};
int checks=0;
#define CHECK(x) do{++checks;if(!(x)){std::cerr<<"Failed "<<__LINE__<<": "<<#x<<"\n";std::exit(1);}}while(0)
CInducementZone* zone(bool buy,datetime mitigation){
 auto z=new CInducementZone();z->id="two_touch";z->isBullish=!buy;z->isInducement=true;z->structureRejected=false;
 z->isMitigated=true;z->qualifiedTime=1;z->mitigationTime=mitigation;z->touchCount=2;return z;
}
int main(){
 // Actual production mode manager + zone overlap + SL buffer selection.
 // Test entry/setup timeframes, both zone pools, partial/whole/touch overlap,
 // inactive/future/wrong-side zones and spread-only overlap.
 for(bool buy:{false,true})for(int pool:{0,1,2,3})for(int mode:{0,1})for(int shape=0;shape<11;shape++){
  CMarcoM1LBContext c(5);GuardSim sim;CInducementLogic normal;sim.indHtf=&normal;
  Manager m;m.m1LBContext=&c;m.m_sim=&sim;m.entryTF=5;m.m_tradeTF=3;m.m_slsweptActiveIndConfirmation=false;
  CHECK(CMarcoSLBuffer::Configure((ENUM_MARCO_SL_BUFFER_MODE)mode,1));m.m_slBufferPips=100;
  // At pivot 200, buffer is 1 in pip mode or 2 in percentage mode; spread .5.
  double width=2*(mode==0?1.:2.)+.5;
  SGoldSweepSignal s={600,1200,650,200,buy?1:-1,999};
  auto z=zone(!buy,0);z->isMitigated=false;
  double near=.25,far=.75;
  if(shape==1){near=width-.1;far=width+2;} // Partial overlap at outer edge.
  if(shape==2){near=-2;far=width+2;} // Zone contains the entire interval.
  if(shape==3){near=width;far=width+2;} // Exact boundary counts.
  if(shape==4){near=width+.001;far=width+2;} // Outside buffer.
  if(shape==5){near=width-.25;far=width-.1;} // Spread alone causes overlap.
  if(shape==6){near=-2;far=-.1;} // Entirely on inward side.
  z->zoneLow=buy?200-far:200+near;z->zoneHigh=buy?200-near:200+far;
  if(shape==7){z->isMitigated=true;z->mitigationTime=600;}
  if(shape==8)z->qualifiedTime=1201;
  if(shape==9)z->isBullish=!z->isBullish;
  if(shape==10)z->structureRejected=true;
  if(pool==0)c.goldGuardInd.m_zones.Add(z);
  if(pool==1)c.ind->m_zones.Add(z);
  if(pool==2)sim.goldGuardIndHtf.m_zones.Add(z);
  if(pool==3)normal.m_zones.Add(z);
  bool expected=shape<=3||shape==5;
  CHECK(m.GoldSweepPivotIndBlocked(s,1200,.5)==expected);
  if(shape==5)CHECK(!m.GoldSweepPivotIndBlocked(s,1200,0));
  m.m_slsweptActiveIndConfirmation=true;
  CHECK(!m.GoldSweepPivotIndBlocked(s,1200,.5));
 }
 // Overhead BR-IND now overlaps two .3% buffers; a sufficiently distant
 // zone must still pass rather than turning this into an any-zone veto.
 {
  CMarcoM1LBContext c(1);Manager m;m.m1LBContext=&c;m.m_slsweptActiveIndConfirmation=false;
  SGoldSweepSignal s={600,1200,650,3489.868,-1,3486.802};
  auto z=zone(true,0);z->isMitigated=false;z->zoneLow=3506.836;z->zoneHigh=3511.494;c.ind->m_zones.Add(z);
  CHECK(CMarcoSLBuffer::Configure(SL_BUFFER_PRICE_PERCENTAGE,.3));
  CHECK(m.GoldSweepPivotIndBlocked(s,1200,.221));
  z->zoneLow=3511.100;z->zoneHigh=3515;
  CHECK(!m.GoldSweepPivotIndBlocked(s,1200,.221));
  CHECK(CMarcoSLBuffer::Configure(SL_BUFFER_PRICE_PERCENTAGE,.5));
  CHECK(m.GoldSweepPivotIndBlocked(s,1200,.221));
 }

 // Nov 26 02:35 BUY: active blue BL-IND now lies in the doubled vicinity.
 {
  CMarcoM1LBContext c(1);Manager m;m.m1LBContext=&c;m.m_slsweptActiveIndConfirmation=false;
  SGoldSweepSignal s={600,1200,650,3579.265,1,3582.015};
  auto z=zone(false,0);z->isMitigated=false;z->zoneLow=3551.334;z->zoneHigh=3564.002;c.goldGuardInd.m_zones.Add(z);
  CHECK(CMarcoSLBuffer::Configure(SL_BUFFER_PRICE_PERCENTAGE,.3));
  double buffer=0;CHECK(CMarcoSLBuffer::Distance(75,.1,s.pivotPrice,buffer));
  CHECK(std::abs(buffer-10.737795)<1e-8); // SL calculation itself is not doubled.
  CHECK(std::abs(s.pivotPrice-(2*buffer+.199)-3557.59041)<1e-8);
  CHECK(m.GoldSweepPivotIndBlocked(s,1200,.199));
  m.m_slsweptActiveIndConfirmation=true;CHECK(!m.GoldSweepPivotIndBlocked(s,1200,.199));
 }
 // A later sweep must retain the old leg's earlier opposite mitigation.
 // A valid 4-touch entry IND also counts with guard threshold 3 even if the
 // independently qualified 3-touch pool previously rejected that zone.
 for(bool buy:{false,true}){
  CMarcoM1LBContext c(1);SGoldSweepSignal signal={900,1000,950,buy?70.:130.,buy?1:-1,100,300};string id;
  c.goldGuardTouches=3;
  c.rejectionHistory.Observe(buy?"BL-BOS":"BR-BOS",850,851,800,100);
  auto z=zone(buy,600);z->touchCount=4;c.ind->m_zones.Add(z);
  CHECK(c.GoldSweepOpposingInd(signal,1000,id));CHECK(id==z->id);
  signal.legStart=900;CHECK(!c.GoldSweepOpposingInd(signal,1000,id));
  signal.legStart=300;c.goldGuardTouches=5;CHECK(!c.GoldSweepOpposingInd(signal,1000,id));
  GuardSim sim;CInducementLogic normal;sim.indHtf=&normal;Manager m;m.m_sim=&sim;m.m_guardIndMinTouches=3;
  auto other=zone(buy,600);other->touchCount=4;normal.m_zones.Add(other);
  CHECK(m.GoldSweepIndBlocked(signal,1000));m.m_guardIndMinTouches=5;CHECK(!m.GoldSweepIndBlocked(signal,1000));
 }
 for(bool buy:{false,true})for(int entry:{1,3,5})for(int setup:{1,2,5}){
  CMarcoM1LBContext c(entry);GuardSim sim;CInducementLogic setupInd;sim.indHtf=&setupInd;
  Manager m;m.m1LBContext=&c;m.m_sim=&sim;m.entryTF=entry;m.m_tradeTF=setup;
  SGoldSweepSignal signal={600,1200,650,999,buy?1:-1,buy?111.:99.};
  CHECK(!m.GoldSweepNeedsConfirmation(signal,1200));
  auto z=zone(!buy,0);z->isMitigated=false;z->zoneLow=100;z->zoneHigh=110;setupInd.m_zones.Add(z);
  CHECK(m.GoldSweepNeedsConfirmation(signal,1200));
  m.m_slsweptActiveIndConfirmation=false;CHECK(!m.GoldSweepNeedsConfirmation(signal,1200));
  m.m_slsweptActiveIndConfirmation=true;z->structureRejected=true;
  c.ind=new CInducementLogic();auto z2=zone(!buy,0);z2->isMitigated=false;z2->zoneLow=100;z2->zoneHigh=110;c.ind->m_zones.Add(z2);
  CHECK(m.GoldSweepNeedsConfirmation(signal,1200));
 }
 for(bool buy:{false,true})for(int tf:{1,2,3,5,60}){
  datetime s=PeriodSeconds(tf);CMarcoM1LBContext c(tf);string id;
  // Preceding structure, sweep, following confirmation. Different frozen
  // pivots show that ALL three legs count, not just the immediate swing.
  SGoldSweepSignal signal={60*s,70*s,65*s,100,buy?1:-1};
  c.rejectionHistory.Observe(buy?"BL-BOS":"BR-BOS",50*s,51*s,49*s,100);
  c.times={50*s,60*s,69*s};c.goldLowStarts={44*s,55*s,65*s};c.goldHighStarts=c.goldLowStarts;
  auto z=zone(buy,45*s);c.goldGuardInd.m_zones.Add(z);
  for(datetime mitigation:{44*s,45*s,50*s,59*s,60*s,68*s,69*s}){
   z->mitigationTime=mitigation;CHECK(c.GoldSweepOpposingInd(signal,70*s,id));CHECK(id=="two_touch");
  }
  z->mitigationTime=43*s;CHECK(!c.GoldSweepOpposingInd(signal,70*s,id)); // Before the incoming leg.
  z->mitigationTime=70*s;CHECK(!c.GoldSweepOpposingInd(signal,70*s,id)); // Not closed yet.
  CHECK(c.GoldSweepOpposingInd(signal,71*s,id)); // Recheck before a later exit/replacement.
  z->mitigationTime=45*s;z->qualifiedTime=46*s;CHECK(!c.GoldSweepOpposingInd(signal,70*s,id));
  z->qualifiedTime=44*s;z->structureRejected=true;CHECK(!c.GoldSweepOpposingInd(signal,70*s,id));z->structureRejected=false;
  z->isBullish=buy;CHECK(!c.GoldSweepOpposingInd(signal,70*s,id));z->isBullish=!buy;
  CHECK(!c.GoldSweepOpposingInd(signal,70*s-1,id)); // Signal itself not available.
  // Later renaming and a future anchor cannot move this historical boundary.
  c.rejectionHistory.Observe(buy?"BR-CHoCH":"BL-CHoCH",50*s,80*s,49*s,100);
  c.times.push_back(80*s);c.goldLowStarts.push_back(s);c.goldHighStarts.push_back(s);
  CHECK(c.GoldSweepOpposingInd(signal,70*s,id));
 }
 // Active-zone premise uses entry-qualified INDs, strict outer edge, closed mitigation.
 for(bool buy:{false,true})for(int tf:{1,3,5}){
  CInducementLogic ind;auto z=zone(!buy,0);z->isMitigated=false;z->zoneLow=100;z->zoneHigh=110;ind.m_zones.Add(z);
  SGoldSweepSignal signal={600,1200,650,999,buy?1:-1,buy?111.:99.};
  CHECK(CMarcoM1LBContext::SweepBeyondActiveInd(signal,1200,tf,ind));
  signal.sweepPrice=buy?110:100;CHECK(!CMarcoM1LBContext::SweepBeyondActiveInd(signal,1200,tf,ind));
  signal.sweepPrice=105;CHECK(!CMarcoM1LBContext::SweepBeyondActiveInd(signal,1200,tf,ind));
  signal.sweepPrice=buy?111:99;z->isMitigated=true;z->mitigationTime=1200-PeriodSeconds(tf);
  CHECK(!CMarcoM1LBContext::SweepBeyondActiveInd(signal,1200,tf,ind));
  z->isMitigated=false;z->qualifiedTime=1201;CHECK(!CMarcoM1LBContext::SweepBeyondActiveInd(signal,1200,tf,ind));
  z->qualifiedTime=1;z->structureRejected=true;CHECK(!CMarcoM1LBContext::SweepBeyondActiveInd(signal,1200,tf,ind));
  z->structureRejected=false;z->isBullish=!buy;CHECK(!CMarcoM1LBContext::SweepBeyondActiveInd(signal,1200,tf,ind));
 }
 // Exact annotated boundary: the 00:51 low/high is formed from 00:44;
 // the 00:45 mitigation must count before the 01:25 sweep/structure.
 for(bool buy:{false,true}){
  CMarcoM1LBContext c(1);Settings* settings=new Settings(.001,1,0,false,false,false,false,"Absolute");
  ZigZag* zz=newInstance(settings);
  zz->pivots->Add(new Pivot("confirmed","",buy,0,new chart_point(44*60,0,100),new chart_point(51*60,1,90)));
  datetime start=c.EntryStructureScanStart(buy,51*60,zz);CHECK(start==44*60);
  c.times={85*60};c.goldLowStarts={start};c.goldHighStarts={start};
  c.goldGuardInd.m_zones.Add(zone(buy,45*60));SGoldSweepSignal signal={85*60,86*60,51*60,90,buy?1:-1};string id;
  CHECK(c.GoldSweepOpposingInd(signal,86*60,id));
 }
 // Production manager must consult EntryTF AND independent setup TF guard zones.
 for(bool buy:{false,true})for(int entry:{1,3,5})for(int setup:{1,2,3,5}){
  CMarcoM1LBContext c(entry);GuardSim sim;Manager m;m.m1LBContext=&c;m.m_sim=&sim;m.entryTF=entry;m.m_tradeTF=setup;
  SGoldSweepSignal signal={600,1200,650,100,buy?1:-1};
  c.times={600};c.goldLowStarts={400};c.goldHighStarts={400};
  sim.goldAnchorBar={600};sim.goldAnchorLow={400};sim.goldAnchorHigh={400};
  auto z=zone(buy,500);sim.goldGuardIndHtf.m_zones.Add(z);
  CHECK(m.GoldSweepIndBlocked(signal,1200));
  z->isMitigated=false;c.goldGuardInd.m_zones.Add(zone(buy,500));
  CHECK(m.GoldSweepIndBlocked(signal,1200));
 }
 // Actual same-side zone geometry: expand only ABOVE BL / BELOW BR, include edges.
 for(bool buy:{false,true})for(int tf:{1,3,5}){
  CMarcoM1LBContext c(tf);string id;
  auto z=zone(!buy,0);z->isMitigated=false;z->zoneLow=100;z->zoneHigh=110;c.goldGuardInd.m_zones.Add(z);
  SGoldSweepSignal signal={600,1200,650,999,buy?1:-1,105};
  for(double price:{100.,105.,110.,buy?112.:98.}){
   signal.sweepPrice=price;CHECK(c.GoldSweepNearInd(signal,1200,2,id));CHECK(id=="two_touch");
  }
  for(double price:{buy?99.:111.,buy?112.0001:97.9999}){
   signal.sweepPrice=price;CHECK(!c.GoldSweepNearInd(signal,1200,2,id));
  }
  signal.sweepPrice=105;z->qualifiedTime=1201;CHECK(!c.GoldSweepNearInd(signal,1200,2,id));z->qualifiedTime=1;
  z->isBullish=!buy;CHECK(!c.GoldSweepNearInd(signal,1200,2,id));z->isBullish=buy;
  z->structureRejected=true;CHECK(!c.GoldSweepNearInd(signal,1200,2,id));z->structureRejected=false;
  z->isMitigated=true;z->mitigationTime=1200-PeriodSeconds(tf);CHECK(!c.GoldSweepNearInd(signal,1200,2,id));
  CHECK(!c.GoldSweepNearInd(signal,1199,2,id));
 }
 // Check both real context pools, use the sweep line rather than the SL pivot,
 // and convert pip input with the symbol's pip size.
 CHECK(CMarcoSLBuffer::Configure(SL_BUFFER_PIP_SIZE,50)); // Unselected large percent has no effect.
 for(bool buy:{false,true})for(int entry:{1,3,5})for(int setup:{1,3,5}){
  CMarcoM1LBContext c(entry);GuardSim sim;Manager m;m.m1LBContext=&c;m.m_sim=&sim;m.entryTF=entry;m.m_tradeTF=setup;
  SGoldSweepSignal signal={600,1200,650,999,buy?1:-1,buy?110.75:99.25};
  auto z=zone(!buy,0);z->isMitigated=false;z->zoneLow=100;z->zoneHigh=110;sim.goldGuardIndHtf.m_zones.Add(z);
  CHECK(m.GoldSweepNearIndBlocked(signal,1200));
  signal.sweepPrice=buy?110.751:99.249;CHECK(!m.GoldSweepNearIndBlocked(signal,1200));
  auto local=zone(!buy,0);local->isMitigated=false;local->zoneLow=100;local->zoneHigh=110;c.goldGuardInd.m_zones.Add(local);
  z->isMitigated=true;z->mitigationTime=600;signal.sweepPrice=105;
  CHECK(m.GoldSweepNearIndBlocked(signal,1200));
 }
 // Percentage mode uses the sweep line price; even a huge pip input is ignored.
 CHECK(CMarcoSLBuffer::Configure(SL_BUFFER_PRICE_PERCENTAGE,1));
 for(bool buy:{false,true}){
  CMarcoM1LBContext c(1);GuardSim sim;Manager m;m.m1LBContext=&c;m.m_sim=&sim;m.m_slBufferPips=100000;
  auto z=zone(!buy,0);z->isMitigated=false;z->zoneLow=100;z->zoneHigh=110;c.goldGuardInd.m_zones.Add(z);
  SGoldSweepSignal signal={600,1200,650,999,buy?1:-1,buy?111.:99.1};
  CHECK(m.GoldSweepNearIndBlocked(signal,1200));
  signal.sweepPrice=buy?111.2:99.;CHECK(!m.GoldSweepNearIndBlocked(signal,1200));
  m.m_slBufferPips=0;CHECK(!m.GoldSweepNearIndBlocked(signal,1200));
  signal.sweepPrice=buy?111.:99.1;CHECK(m.GoldSweepNearIndBlocked(signal,1200));
 }
 std::cout<<checks<<" Gold sweep IND geometry / incoming-leg / dual-TF checks passed\n";
}
'''
with tempfile.TemporaryDirectory(prefix='gold_sweep_ind_') as folder:
 cpp,exe=Path(folder)/'test.cpp',Path(folder)/'test.exe'
 cpp.write_text(env['mock']+env['source']+support)
 subprocess.run(['C:/MinGW/bin/g++.exe','-std=c++17','-O0','-fmax-errors=3',str(cpp),'-o',str(exe)],check=True)
 subprocess.run([str(exe)],check=True)
