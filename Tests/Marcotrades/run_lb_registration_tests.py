"""Source-bound LB registration and recognition-before-mitigation regressions."""
from pathlib import Path
import subprocess
ROOT=Path(__file__).resolve().parents[2]
adapter=ROOT/'Tests/Marcotrades/replay_us30_context.py'
env={'__file__':str(adapter)}
exec(compile(adapter.read_text().split("main = r'''",1)[0],str(adapter),'exec'),env)
env['mock']+=r'''
struct MqlDateTime {int year,mon,day,hour,min,sec;};
bool TimeToStruct(datetime t,MqlDateTime &v){time_t n=t;auto a=*gmtime(&n);v={a.tm_year+1900,a.tm_mon+1,a.tm_mday,a.tm_hour,a.tm_min,a.tm_sec};return true;}
datetime StructToTime(MqlDateTime v){std::tm t{};t.tm_year=v.year-1900;t.tm_mon=v.mon-1;t.tm_mday=v.day;return std::mktime(&t);}
'''
main=r'''
int checks=0;
#define check(x) do{++checks;if(!(x)){std::cerr<<"failed line "<<__LINE__<<" check "<<checks<<"\n";return 1;}}while(0)
void event(CMarketStructure &s,datetime t,string n){s.all_event_times.Add(t);s.all_event_names.Add(n);}
int main(){
 for(bool bull:{false,true})for(bool same:{false,true}){
  CLiquidityBlockLogic::ConfigureRegistration(same);
  auto indType=bull?LB_TRIGGER_BL_IND:LB_TRIGGER_BR_IND;
  string first=bull?"BL-CHoCH":"BR-CHoCH",next=bull?"BL-BOS":"BR-BOS",opp=bull?"BR-BOS":"BL-BOS";
  CInducementLogic inds;inds.m_minTouches=2;CMarketStructure ms;
  CInducementZone late;late.id="late";late.createdTime=10;late.touchCount=2;late.isBullish=bull;
  late.isMitigated=true;late.mitigationTime=100;
  inds.QualifyZone(&late,&ms,150,210);check(!late.isInducement&&late.qualifiedTime==0);
  CInducementZone valid;valid.id="source";valid.createdTime=10;valid.touchCount=2;valid.isBullish=bull;
  inds.QualifyZone(&valid,&ms,20,80);check(valid.isInducement&&valid.qualifiedTime==80);
  valid->isMitigated=true;valid->mitigationTime=100;
  inds.QualifyZone(&valid,&ms,150,210);check(valid.qualifiedTime==80);
  for(int bad=0;bad<4;bad++){
   CLiquidityBlockLogic rejected;
   rejected.RegisterLiquidityBlock(bull,indType,20,10,50,0,150,nullptr,10,bad==3?100:150,
     bad==0?"":"source",bad==1?0:(bad==2?101:80),100);
   check(rejected.m_candidates.Total()==0&&rejected.m_liquidity_blocks.Total()==0);
  }
  CLiquidityBlockLogic lbs;
  lbs.RegisterLiquidityBlock(bull,indType,20,10,50,0,150,nullptr,10,150,"source",80,100);
  check(lbs.m_candidates.Total()==1&&lbs.m_liquidity_blocks.Total()==0);
  auto lb=(CLiquidityBlock*)lbs.m_candidates.At(0);
  event(ms,150,first);lbs.RefreshRegistration(&ms,150,210);check(lbs.m_liquidity_blocks.Total()==0);
  event(ms,200,next);check(lbs.QualificationTime(lb,&ms,199)==0);
  lbs.RefreshRegistration(&ms,200,260);check(lbs.m_liquidity_blocks.Total()==(same?0:1));
  event(ms,250,next);lbs.RefreshRegistration(&ms,250,310);check(lbs.m_liquidity_blocks.Total()==1);
  check(lbs.QualificationTime(lb,&ms,500)==(same?250:200));
  check(lb->registeredTime==(same?310:260));
  // A later same-origin registration cannot move the candidate's causal anchor.
  lbs.RegisterLiquidityBlock(bull,indType,20,10,50,0,300,nullptr,15,300,"other",90,110);
  check(lb->causalChochTime==150&&lb->sourceInducementId=="source"&&lb->sourceIndMitigationTime==100);
  event(ms,300,opp);lbs.RefreshRegistration(&ms,300,360);check(lbs.m_liquidity_blocks.Total()==1);
  // Broken adjacency never restarts from a later matching pair.
  CMarketStructure broken;event(broken,150,first);event(broken,175,opp);event(broken,200,next);event(broken,250,next);
  check(lbs.QualificationTime(lb,&broken,500)==0);
  CMarketStructure unrelated;event(unrelated,20,first);event(unrelated,40,next);event(unrelated,60,next);
  check(lbs.QualificationTime(lb,&unrelated,500)==0);
  // The specific originating structure must remain valid.
  ms.all_event_names.Update(0,opp);lbs.RefreshRegistration(&ms,300,360);check(lbs.m_liquidity_blocks.Total()==0);
  check(lbs.m_candidates.Total()==1);
  // No source IND object from another zone can repair a missing source snapshot.
  lb->sourceInducementId="";check(lbs.QualificationTime(lb,&broken,500)==0);
  // Both pure and merged sweep types require exactly two events after the sweep.
  for(auto type:{bull?LB_TRIGGER_BL_BSL:LB_TRIGGER_BR_SSL,bull?LB_TRIGGER_BL_IND_BSL:LB_TRIGGER_BR_IND_SSL}){
   CLiquidityBlockLogic swept;CMarketStructure sm;
   string name=bull?"BSL-Swept":"SSL-Swept";
   event(sm,100,name);
   if(bull)sm.RegisterBSLSweep(100,50,90,150);else sm.RegisterSSLSweep(100,50,90,150);
   swept.RegisterLiquidityBlock(bull,type,20,10,50,0,100,nullptr,0,150);
   auto b=(CLiquidityBlock*)swept.m_candidates.At(0);check(b!=nullptr);
   swept.RefreshRegistration(&sm,100,160);check(swept.m_liquidity_blocks.Total()==0);
   event(sm,150,first);swept.RefreshRegistration(&sm,150,210);check(swept.m_liquidity_blocks.Total()==0);
   event(sm,200,next);check(swept.QualificationTime(b,&sm,199)==0);
   swept.RefreshRegistration(&sm,200,260);check(swept.m_liquidity_blocks.Total()==1);
   check(swept.QualificationTime(b,&sm,200)==200);
   sm.all_event_names.Update(1,opp);swept.RefreshRegistration(&sm,200,260);check(swept.m_liquidity_blocks.Total()==0);
  }
  // A candidate broken before qualification must not become a live registered LB.
  CLiquidityBlockLogic dead;CMarketStructure dm;event(dm,150,first);event(dm,200,next);event(dm,250,next);
  dead.RegisterLiquidityBlock(bull,indType,20,10,50,0,150,nullptr,10,150,"source",80,100);
  auto d=(CLiquidityBlock*)dead.m_candidates.At(0);d->isMitigated=true;d->mitigationTime=175;
  dead.RefreshRegistration(&dm,250,310);check(dead.m_liquidity_blocks.Total()==0);
  // Protection/exit history still observes pending raw candidates.
  CMarketStructure empty;CTradeRejectionHistory raw;CMarcoRawExitHistory::Capture(&empty,&dead,310,raw);
  check(raw.ZoneCount()==1);
  dead.ResetState();check(dead.m_candidates.Total()==0&&dead.m_liquidity_blocks.Total()==0);
 }
 CLiquidityBlockLogic::ConfigureRegistration();
 std::cout<<checks<<" LB registration assertions passed\n";
}
'''
out=ROOT/'Tests/Marcotrades/_review';out.mkdir(exist_ok=True)
cpp=out/'lb_registration.cpp';exe=out/'lb_registration.exe'
cpp.write_text(env['mock']+env['source']+main,encoding='utf-8')
r=subprocess.run([r'C:\MinGW\bin\g++.exe','-std=c++17','-O0','-fmax-errors=5',str(cpp),'-o',str(exe)],capture_output=True,text=True)
if r.returncode: print(r.stderr);raise SystemExit(r.returncode)
subprocess.run([str(exe)],check=True)
