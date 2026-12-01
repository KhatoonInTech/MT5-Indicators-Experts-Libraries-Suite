"""Gold IND mitigation continuity: production history, qualification and permanent veto."""
from pathlib import Path
import subprocess,tempfile
root=Path(__file__).resolve().parents[2]
adapter=root/'Tests/Marcotrades/run_gold_sweep_link_tests.py'
env={'__file__':str(adapter)}
exec(compile(adapter.read_text().split("support = r'''",1)[0],str(adapter),'exec'),env)
context=env['env']
cases=r'''
int checks=0;
#define CHECK(x) do{++checks;if(!(x)){std::cerr<<"Failed "<<__LINE__<<": "<<#x<<"\n";std::exit(1);}}while(0)
struct Cached {bool indEntry=true,isBullish=false,sourceActive=true,isMitigated=false;int touchCount=0;
 datetime entryTriggerTime=0,indAvailable=0,mitigationTime=0;double zoneLow=80,zoneHigh=120;string id="target";};
class Candidate {public:int m_tradeTF=1,selected=1;string m_symbol="X";CMarcoM1LBContext* m1LBContext=nullptr;
 std::vector<Cached>m_htf_lbs;int EntryFrame(){return selected;}
'''+env['method']('SkipEntryTFIndStructureLink')+r'''
};
CInducementZone* source(CMarcoM1LBContext &c,bool buy,datetime step,int pool=0){
 auto z=new CInducementZone();z->id="source";z->isBullish=!buy;z->isInducement=true;
 z->structureRejected=false;z->isMitigated=false;z->qualifiedTime=step;z->zoneLow=90;z->zoneHigh=110;
 if(pool==0)c.goldGuardInd.m_zones.Add(z);else c.ind->m_zones.Add(z);
 c.CaptureGoldSweepIndZones(step);z->isMitigated=true;z->mitigationTime=2*step;
 c.CaptureGoldChainIndMitigations(3*step);c.CaptureGoldSweepIndZones(3*step);return z;
}
int main(){
 for(int tf:{1,3,15})for(bool buy:{false,true})for(int pool:{0,1})for(int gap=0;gap<=3;gap++)for(int mode=0;mode<6;mode++){
  CMarcoM1LBContext c(tf);datetime step=PeriodSeconds(tf),t=3*step;source(c,buy,step,pool);
  string same=buy?"BR-BOS":"BL-BOS",counter=buy?"BL-CHoCH":"BR-CHoCH";
  auto add=[&](string name){c.rejectionHistory.Observe(name,t,t+step,step,100);t+=step;};
  c.rejectionHistory.Observe(counter,2*step,3*step,step,100); // Source's mitigating event is excluded.
  if(mode!=1)add(same);
  for(int j=0;j<gap;j++)add(mode==5?(buy?"BSL-Swept":"SSL-Swept"):counter);
  if(mode!=2)add(same);
  if(mode==3){for(int j=0;j<gap;j++)add(counter);add(same);}
  if(mode==4){add(buy?"SSL-Swept":"BSL-Swept");add(same);}
  bool expected=gap<=2 && (gap<=1 || (mode!=1&&mode!=2));
  c.times={t};c.highs={130};c.lows={70};c.closes={100};string id;datetime at=0;
  CHECK(c.GoldIndStructureChain(buy,2*step,t,t+step)==expected);
  CHECK(c.LinkedIndStructureMitigation(buy,t,t+step,80,120,t+step,id,at)==expected);
  if(expected){CHECK(at==2*step);CHECK(id==(pool==0?"guard|source":"entry|source"));}
  CHECK(!c.LinkedIndStructureMitigation(buy,t,t+step,80,120,t+step-1,id,at));
  CHECK(!c.LinkedIndStructureMitigation(!buy,t,t+step,80,120,t+step,id,at));
  CGoldIndMitigation::Configure(GOLD_IND_MITIGATION_CLOSE);
  CHECK(!c.LinkedIndStructureMitigation(buy,t,t+step,80,120,t+step,id,at));
  c.closes[0]=buy?70:130;
  CHECK(c.LinkedIndStructureMitigation(buy,t,t+step,80,120,t+step,id,at)==expected);
  CGoldIndMitigation::Configure(GOLD_IND_MITIGATION_WICK);

  for(int setup:{tf,60}){
   Candidate candidate;candidate.m_tradeTF=setup;candidate.selected=tf;candidate.m1LBContext=&c;
   Cached state;state.isBullish=buy;state.entryTriggerTime=t;state.indAvailable=t+step;candidate.m_htf_lbs={state};
   CHECK(candidate.SkipEntryTFIndStructureLink(0,t+step)==expected);
   CHECK(candidate.m_htf_lbs[0].sourceActive==!expected);
   CHECK(CTradeRejection::Used(candidate.m_htf_lbs[0].touchCount,candidate.m_htf_lbs[0].isMitigated)==expected);
   candidate.m_htf_lbs={state};candidate.m_htf_lbs[0].indEntry=false;
   CHECK(!candidate.SkipEntryTFIndStructureLink(0,t+step));
  }
 }

 // Exact Nov26 example, plus mirrored BUY: source mitigation 03:18,
 // one counter at 03:25, matching 03:28/03:42/03:45, BSL 03:55,
 // matching 04:12 and target mitigation 04:13 (known 04:14).
 for(bool buy:{false,true}){
  CMarcoM1LBContext c(1);source(c,buy,60);auto &h=c.rejectionHistory;
  datetime base=1795651200LL,src=base+3*3600+18*60,target=base+4*3600+13*60;
  c.goldChainIndMitigations[0].time=src;c.goldChainIndMitigations[0].available=src+60;
  string same=buy?"BR-BOS":"BL-BOS",other=buy?"BL-BOS":"BR-BOS",sw=buy?"SSL-Swept":"BSL-Swept";
  h.Observe(other,src,src+60,1,100);
  h.Observe(other,base+3*3600+25*60,base+3*3600+26*60,1,100);
  for(int minute:{28,42,45})h.Observe(same,base+3*3600+minute*60,base+3*3600+(minute+1)*60,1,100);
  h.Observe(sw,base+3*3600+55*60,target,1,100);
  h.Observe(same,target-60,target,1,100);
  c.times={target};c.highs={130};c.lows={70};c.closes={100};string id;datetime at=0;
  CHECK(c.LinkedIndStructureMitigation(buy,target,target+60,80,120,target+60,id,at));
  CHECK(at==src);
  Candidate candidate;candidate.m1LBContext=&c;Cached state;state.isBullish=buy;
  state.entryTriggerTime=target;state.indAvailable=target+60;candidate.m_htf_lbs={state};
  CHECK(candidate.SkipEntryTFIndStructureLink(0,target+60));
  CHECK(!candidate.m_htf_lbs[0].sourceActive);
 }
 // Source must be a qualified IND observed active before mitigation.
 for(bool buy:{false,true})for(int mode=0;mode<7;mode++){
  CMarcoM1LBContext c(1);auto z=new CInducementZone();z->id="source";z->isBullish=!buy;
  z->isInducement=mode!=1;z->structureRejected=mode==2;z->isMitigated=false;z->qualifiedTime=mode==3?121:60;
  z->zoneLow=90;z->zoneHigh=110;c.goldGuardInd.m_zones.Add(z);
  if(mode!=4)c.CaptureGoldSweepIndZones(mode==5?121:60);
  z->isMitigated=mode!=6;z->mitigationTime=120;
  c.CaptureGoldChainIndMitigations(180);c.CaptureGoldChainIndMitigations(240);
  CHECK(c.goldChainIndMitigations.size()==(mode==0?1:0));
 }
 // Freeze at the FIRST actual mitigating bar, not a later setup-TF close.
 for(bool buy:{false,true})for(int mode=0;mode<5;mode++){
  CMarcoM1LBContext c(1);source(c,buy,60);auto &h=c.rejectionHistory;
  string same=buy?"BR-BOS":"BL-BOS",counter=buy?"BL-BOS":"BR-BOS";
  h.Observe(same,180,240,1,100);
  h.Observe(counter,240,300,1,100);h.Observe(counter,300,360,1,100);
  if(mode==1)h.Observe(same,360,480,1,100); // Right bracket known too late.
  if(mode==2)h.Observe(same,360,420,1,100); // Known at mitigation close.
  if(mode==3){h.Observe(same,360,420,1,100);h.Observe(counter,360,480,1,100);} // Later rename ignored.
  if(mode==4)c.goldChainIndMitigations[0].available=480; // Source discovered too late.
  h.Observe(same,420,480,1,100);
  c.times={360,420};c.highs={130,130};c.lows={70,70};c.closes={100,100};string id;datetime at=0;
  CHECK(c.LinkedIndStructureMitigation(buy,360,480,80,120,480,id,at)==(mode==2||mode==3));
  if(mode==0){c.highs[0]=120;c.lows[0]=80; // Boundary touch is not mitigation.
   CHECK(c.LinkedIndStructureMitigation(buy,360,480,80,120,480,id,at));}
 }
 // No matching structures, or simultaneous source mitigation, cannot link.
 for(bool buy:{false,true}){
  CMarcoM1LBContext c(1);source(c,buy,60);string id;datetime at=0;
  c.times={120,180};c.highs={130,130};c.lows={70,70};c.closes={100,100};
  CHECK(!c.LinkedIndStructureMitigation(buy,120,240,80,120,240,id,at));
  CHECK(!c.LinkedIndStructureMitigation(buy,180,240,80,120,240,id,at));
 }
 std::cout<<checks<<" Gold IND mitigation structure-chain checks passed\n";
}
'''
engine=env['engine']
assert engine.index('CaptureGoldChainIndMitigations(available)')<engine.index('CaptureGoldSweepIndZones(available)')
assert engine.index('if(SkipEntryTFIndStructureLink(k,m_sim.run_time[i]))')<engine.index('if(!ReverseGoldTrades(')
with tempfile.TemporaryDirectory(prefix='gold_ind_chain_') as folder:
 cpp,exe=Path(folder)/'test.cpp',Path(folder)/'test.exe'
 cpp.write_text(context['mock']+context['source']+cases)
 subprocess.run(['C:/MinGW/bin/g++.exe','-std=c++17','-O0','-fmax-errors=3',str(cpp),'-o',str(exe)],check=True)
 subprocess.run([str(exe)],check=True)
