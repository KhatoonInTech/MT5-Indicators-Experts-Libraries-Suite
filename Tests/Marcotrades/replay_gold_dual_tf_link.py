"""Replay all Gold setup TFs against the selected entry TF using production IND engines and guards."""
from pathlib import Path
import re,subprocess,tempfile
root=Path(__file__).resolve().parents[2]
adapter=root/'Tests/Marcotrades/run_momentum_context_tests.py'
env={'__file__':str(adapter)}
exec(compile(adapter.read_text().split("cases=r'''",1)[0],str(adapter),'exec'),env)
engine=(root/'Include/Custom/Marcotrades/gold_deVanci_backtest.mqh').read_text()
policy=(root/'Include/Custom/Marcotrades/gold_deVanci_entry.mqh').read_text()
def method(name):
 m=re.search(r'^   \w+\s+'+name+r'\(',engine,re.M);a=engine.index('{',m.end());b=a+1;depth=1
 while depth:
  depth+=(engine[b]=='{')-(engine[b]=='}');b+=1
 s=engine[m.start():b]
 for ptr in ['zz','pv','start','end','setup','opposite','ind','indHtf','goldGuardIndHtf','goldGuardInd','msHtf','m1LBContext']:
  s=re.sub(r'\b'+ptr+r'\.',ptr+'->',s)
 return s.replace('pivots.','pivots->')
setupsource=env['source'].replace('CMarcoMomentumContext','GoldSetupContext').replace('MARCO_MOMENTUM_CONTEXT_MQH','GOLD_REPLAY_SETUP_CONTEXT_MQH')
for call in ['ds->UpdateMitigation(closes[i]);','sp->UpdateMitigation(closes[i]);','ob->UpdateMitigation(closes[i]);','fz->UpdateMitigation(closes[i]);','bb->UpdateMitigation(highs[i],lows[i],times[i]);']:
 setupsource=setupsource.replace(call,'')
mock=env['mock'].replace('const double _Point=.1','const double _Point=.001').replace('const int _Digits=1','const int _Digits=3')
support=r'''
const int SERIES_SYNCHRONIZED=999;
struct MqlRates {datetime time;double open,high,low,close;long tick_volume;};
std::vector<MqlRates> streams[5];
bool SeriesInfoInteger(string,int,int){return true;}
struct Pool {int Rates(string,int tf,datetime from,datetime through,std::vector<MqlRates>&out){out.clear();for(auto r:streams[tf])if(r.time>=from&&r.time<=through)out.push_back(r);return out.size();}}g_marcoCalculations;
class CMarcoHistoryContext{public:static bool HasPriorContext(datetime bar,datetime session){return bar<session;}};
'''
harness='''
class EntryGuard {public:
 int frame=1; CInducementLogic* ind=nullptr;CInducementLogic* goldGuardInd=nullptr;
 std::vector<datetime> times,goldLowStarts,goldHighStarts;std::vector<double> lows,highs;
'''+method('EntryStructureScanStart')+method('OpposingIndMitigation')+'};\n'
harness+='''
class SetupGuard {public:
 struct {ZigZag* zzHtf;CInducementLogic* indHtf;CInducementLogic* goldGuardIndHtf;CMarketStructure* msHtf;
 std::vector<datetime> goldAnchorBar,goldAnchorLow,goldAnchorHigh;} m_sim;
'''+method('GoldStructureScanStart')+method('MitigatingLegFromOpposingInd')+'};\n'
harness+='''
struct Cached {bool indEntry=true,isBullish=false,sourceActive=true,isMitigated=false;int touchCount=0;
datetime entryTriggerTime=0,indAvailable=0,mitigationTime=0;double zoneLow,zoneHigh;string id;};
class CandidateGuard {public:
 int m_tradeTF=3,entryFrame=1;string m_symbol="XAUUSDc";EntryGuard* m1LBContext=nullptr;
 std::vector<Cached> m_htf_lbs;int EntryFrame(){return entryFrame;}
'''+method('SkipEntryTFIndLink')+'};\n'
main=r'''
int main(int argc,char**argv){
 std::ifstream f(argv[1]);string line;std::getline(f,line);
 while(std::getline(f,line)){std::replace(line.begin(),line.end(),',',' ');std::istringstream s(line);MqlRates r;s>>r.time>>r.open>>r.high>>r.low>>r.close>>r.tick_volume;streams[1].push_back(r);}
 for(int tf=2;tf<=4;tf++)for(auto r:streams[1]){
  datetime bucket=r.time/(tf*60)*(tf*60);
  if(streams[tf].empty()||streams[tf].back().time!=bucket){r.time=bucket;streams[tf].push_back(r);}
  else {auto&b=streams[tf].back();b.high=std::max(b.high,r.high);b.low=std::min(b.low,r.low);b.close=r.close;b.tick_volume+=r.tick_volume;}
 }
 CMarketStructure::ConfigureConfirmation((ENUM_MS_CONFIRMATION_MODE)2);
 CMarcoMomentumContext entry;entry.Init("XAUUSDc",1,streams[1][0].time,1795737600LL,.1,.001,1,"Absolute",true,true,4,1,true,true,5,false,true,true,true,false,false);
 CInducementLogic entryGuardInd;entryGuardInd.Init(2,1,true,true,true,false,false,true,true,5,false);
 CInducementLogic setupGuardInd[5];
 EntryGuard eg;eg.ind=entry.ind;eg.goldGuardInd=&entryGuardInd;
 GoldSetupContext* ctx[5]={};SetupGuard guards[5];int blocked[5]={},allowed=0;
 for(int tf=1;tf<=4;tf++){
  ctx[tf]=new GoldSetupContext();ctx[tf]->Init("XAUUSDc",tf,streams[tf][0].time,1795737600LL,.1,.001,1,"Absolute",true,true,4,1,true,true,5,false,true,true,true,false,false);
  setupGuardInd[tf].Init(2,1,true,true,true,false,false,true,true,5,false);
  guards[tf].m_sim.goldGuardIndHtf=&setupGuardInd[tf];guards[tf].m_sim.zzHtf=ctx[tf]->zz;guards[tf].m_sim.indHtf=ctx[tf]->ind;guards[tf].m_sim.msHtf=ctx[tf]->ms;
 }
 for(auto r:streams[1]){
  datetime now=r.time+60;if(now>1795743120LL)break; // 01:32 entry decision.
  int prior=entry.ms->trend;datetime prot=entry.ms->protected_level_time,target=entry.ms->target_level_time,last=entry.ms->last_breakout_time;
  assert(entry.Advance(now));
  entryGuardInd.Process(entry.times.size()-1,entry.times,entry.opens,entry.highs,entry.lows,entry.closes,entry.zz,entry.ms,entry.ds,entry.sp,entry.ob,entry.fz,entry.bb,.1);bool fresh=entry.ms->last_breakout_time==r.time&&last!=entry.ms->last_breakout_time;
  eg.times.push_back(r.time);eg.highs.push_back(r.high);eg.lows.push_back(r.low);
  eg.goldLowStarts.push_back(eg.EntryStructureScanStart(false,CGoldDeVanciEntry::MitigationAnchor(false,fresh,prior,prot,target,entry.ms->trend,entry.ms->protected_level_time,entry.ms->target_level_time),entry.zz));
  eg.goldHighStarts.push_back(eg.EntryStructureScanStart(true,CGoldDeVanciEntry::MitigationAnchor(true,fresh,prior,prot,target,entry.ms->trend,entry.ms->protected_level_time,entry.ms->target_level_time),entry.zz));
  for(int tf=1;tf<=4;tf++){
   if(now%(tf*60))continue;
   auto c=ctx[tf];auto&g=guards[tf];datetime bar=now-tf*60;
   int before=c->ms->trend;datetime bp=c->ms->protected_level_time,bt=c->ms->target_level_time,bb=c->ms->last_breakout_time;
   assert(c->Advance(now));
   setupGuardInd[tf].Process(c->times.size()-1,c->times,c->opens,c->highs,c->lows,c->closes,c->zz,c->ms,c->ds,c->sp,c->ob,c->fz,c->bb,.1);bool changed=c->ms->last_breakout_time==bar&&bb!=c->ms->last_breakout_time;
   g.m_sim.goldAnchorBar.push_back(bar);
   g.m_sim.goldAnchorLow.push_back(g.GoldStructureScanStart(false,CGoldDeVanciEntry::MitigationAnchor(false,changed,before,bp,bt,c->ms->trend,c->ms->protected_level_time,c->ms->target_level_time),c->zz));
   g.m_sim.goldAnchorHigh.push_back(g.GoldStructureScanStart(true,CGoldDeVanciEntry::MitigationAnchor(true,changed,before,bp,bt,c->ms->trend,c->ms->protected_level_time,c->ms->target_level_time),c->zz));
   if(bar<1795737600LL)continue;
   for(int z=0;z<c->ind->m_zones.Total();z++){
    auto zone=(CInducementZone*)c->ind->m_zones.At(z);
    if(zone->isBullish||zone->createdTime<1795737600LL||!CGoldDeVanciEntry::MitigationReady(zone->isInducement,zone->structureRejected,zone->isMitigated,zone->qualifiedTime,zone->mitigationTime,tf*60,now)||zone->mitigationTime!=bar)continue;
    string opposing;bool setupBlocked=g.MitigatingLegFromOpposingInd(zone,opposing),entryBlocked=false;
    if(!setupBlocked){
     CandidateGuard candidate;candidate.m_tradeTF=tf;candidate.m1LBContext=&eg;
     Cached state;state.entryTriggerTime=bar;state.indAvailable=now;state.zoneLow=zone->zoneLow;state.zoneHigh=zone->zoneHigh;state.id=zone->id;
     candidate.m_htf_lbs.push_back(state);
     entryBlocked=candidate.SkipEntryTFIndLink(0,now);
     if(entryBlocked){assert(!candidate.m_htf_lbs[0].sourceActive&&candidate.m_htf_lbs[0].isMitigated&&candidate.m_htf_lbs[0].touchCount==1);}
    }
    if(setupBlocked||entryBlocked)blocked[tf]++;else allowed++;
    std::cout<<"TF="<<tf<<" setup="<<zone->id<<" setup_block="<<setupBlocked<<" entry_block="<<entryBlocked<<"\n";
   }
  }
 }
 assert(blocked[1]>0&&blocked[3]>0&&allowed==0);
 // Confirm the exact M3 interval against the actual entry-TF guard, not an injected decision.
 string id;assert(eg.OpposingIndMitigation(false,1795742640LL,1795742820LL,3567.405,3574.296,1795743120LL,id));
 assert(id=="Demand / Supply_BULL_1795738260");
 for(int tf=1;tf<=4;tf++)delete ctx[tf];
 std::cout<<"All M1-M4 sell setups through 01:32 rejected; marked M3 reversal blocked by entry-TF IND.\n";
}
'''
# Check the caller runs the permanent veto before any concurrency/reversal mutation.
assert engine.index('if(SkipEntryTFIndLink(k,m_sim.run_time[i]))')<engine.index('if(!ReverseGoldTrades(')
with tempfile.TemporaryDirectory(prefix='gold_dual_tf_') as folder:
 cpp,exe=Path(folder)/'test.cpp',Path(folder)/'test.exe'
 cpp.write_text(mock+env['env']['source']+support+env['source']+setupsource+policy+harness+main)
 subprocess.run(['C:/MinGW/bin/g++.exe','-std=c++17','-O0','-fmax-errors=3',str(cpp),'-o',str(exe)],check=True)
 subprocess.run([str(exe),str(root/'Tests/Marcotrades/_review/gold_ind_link_20261127_m1.csv')],check=True)
