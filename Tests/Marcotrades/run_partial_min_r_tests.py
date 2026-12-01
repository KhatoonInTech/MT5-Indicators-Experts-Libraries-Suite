"""Execute production zone selectors and TP arithmetic; no terminal connection."""
from pathlib import Path
import re, shutil, subprocess, tempfile
root=Path(__file__).resolve().parents[2]
inc=root/'Include/Custom/Marcotrades'

def method(text,name):
    start=text.index('   double            '+name+'(')
    brace=text.index('{',start);end=brace+1;depth=1
    while depth:
        depth+=(text[end]=='{')-(text[end]=='}');end+=1
    return text[start:end]

mock=(root/'Tests/Marcotrades/staged_tp_mocks.cpp').read_text()
policy=(inc/'staged_tp.mqh').read_text(encoding='utf-8-sig')
policy=re.sub(r'^#include.*$','',policy,flags=re.M)
source=mock+'\n'+policy+r'''
#include <cfloat>
#include <limits>
template<class T> struct List {std::vector<T*> v;int Total(){return (int)v.size();}T* At(int i){return v.at(i);}};
struct CInducementZone {bool isInducement=true,isMitigated=false,isBullish=false;double zoneLow=0,zoneHigh=0;datetime inducementTime=100,createdTime=100;};
struct CLiquidityBlock {bool isMitigated=false,isBullish=false;double zoneLow=0,zoneHigh=0;datetime createdTime=100;};
struct CInducementLogic {List<CInducementZone> m_zones;};
struct CLiquidityBlockLogic {List<CLiquidityBlock> m_candidates;};
int checks=0;
#define CHECK(x) do{checks++;if(!(x)){std::cerr<<"FAIL line "<<__LINE__<<": "<<#x<<"\n";std::exit(1);}}while(0)
void equal(double a,double b){CHECK(std::abs(a-b)<1e-7);}
'''
for cls,file in [('Live','marco_live_auto.mqh'),('Sim','marco_backtest.mqh'),('Gold','gold_deVanci_backtest.mqh')]:
    text=(inc/file).read_text(encoding='utf-8-sig')
    methods='\n'.join(method(text,n) for n in ['FindOpposingIND_TP','FindOpposingLB_TP'])
    methods=re.sub(r'\b(ind|lb|indLtf|lbLogicLtf|indLogic|lbLogic)\.',r'\1->',methods)
    source+='\nclass '+cls+' {public: double m_fallbackRR=4; CInducementLogic* indLtf=nullptr;CLiquidityBlockLogic* lbLogicLtf=nullptr;\n'+methods+'\n};'
source+=r'''
int main(){
 CHECK(CMarcoStagedTP::ZoneTargetAtLeastOneR(true,100,10,110,0,.01,2));
 CHECK(CMarcoStagedTP::ZoneTargetAtLeastOneR(false,100,10,90,0,.01,2));
 CHECK(!CMarcoStagedTP::ZoneTargetAtLeastOneR(true,100,10,109.99,0,.01,2));
 CHECK(!CMarcoStagedTP::ZoneTargetAtLeastOneR(false,100,10,90.01,0,.01,2));
 CHECK(CMarcoStagedTP::ZoneTargetAtLeastOneR(true,100,10,110.4,.4,.25,2));
 CHECK(CMarcoStagedTP::ZoneTargetAtLeastOneR(false,100,10,89.6,.4,.25,2));
 CHECK(!CMarcoStagedTP::ZoneTargetAtLeastOneR(true,100,10,110.39,.4,.25,2));
 CHECK(!CMarcoStagedTP::ZoneTargetAtLeastOneR(false,100,10,89.61,.4,.25,2));
 CHECK(!CMarcoStagedTP::ZoneTargetAtLeastOneR(true,100,0,120,0,.01,2));
 CHECK(!CMarcoStagedTP::ZoneTargetAtLeastOneR(true,100,10,120,0,0,2));
 CHECK(!CMarcoStagedTP::ZoneTargetAtLeastOneR(true,100,10,120,-1,.01,2));
 CHECK(!CMarcoStagedTP::ZoneTargetAtLeastOneR(true,100,10,std::numeric_limits<double>::quiet_NaN(),0,.01,2));
 // Exercise all six production selectors, direction mirrors and zero/spread cases.
 for(int engine=0;engine<3;engine++)for(bool buy:{false,true})for(double spread:{0.,.4})for(int priority=0;priority<3;priority++){
  int direction=buy?1:-1;CInducementLogic inds;CLiquidityBlockLogic lbs;
  CInducementZone iz[5];CLiquidityBlock lz[5];double distance[5]={20,2,11,10,30};
  for(int i=0;i<5;i++){
   double target=100+direction*distance[i];iz[i].isBullish=lz[i].isBullish=!buy;
   iz[i].zoneHigh=buy?target:target+.5;iz[i].zoneLow=buy?target-.5:target;
   lz[i].zoneLow=buy?target:target-.5;lz[i].zoneHigh=buy?target+.5:target;
   inds.m_zones.v.push_back(&iz[i]);lbs.m_candidates.v.push_back(&lz[i]);
  }
  Live live;live.indLtf=&inds;live.lbLogicLtf=&lbs;Sim sim;Gold gold;
  auto pick=[&](bool ind){
   if(engine==0)return ind?live.FindOpposingIND_TP(buy,100,50,150,10,spread,.01,2):live.FindOpposingLB_TP(buy,100,50,150,10,spread,.01,2);
   if(engine==1)return ind?sim.FindOpposingIND_TP(buy,100,50,150,10,spread,.01,2,&inds):sim.FindOpposingLB_TP(buy,100,50,150,10,spread,.01,2,&lbs);
   return ind?gold.FindOpposingIND_TP(buy,100,50,150,10,spread,.01,2,&inds):gold.FindOpposingLB_TP(buy,100,50,150,10,spread,.01,2,&lbs);
  };
  equal(pick(true),100+direction*(spread>0?11:10));equal(pick(false),pick(true));
  // Explicit user exception: RR=1 retains the legacy closest zone, even <1R.
  live.m_fallbackRR=sim.m_fallbackRR=gold.m_fallbackRR=1.0;
  equal(pick(true),100+direction*2);equal(pick(false),100+direction*2);
  // The condition is !=1, including fractional fallback values, not >1.
  for(double fallback:{.5,1.00001,2.,4.}){
   live.m_fallbackRR=sim.m_fallbackRR=gold.m_fallbackRR=fallback;
   equal(pick(true),100+direction*(spread>0?11:10));equal(pick(false),pick(true));
  }
  SMarcoTPPlan p;CHECK(CMarcoStagedTP::Build(p,buy,100,100-direction*10,pick(false),pick(true),4,priority,spread,.01,2));
  CHECK(!CMarcoStagedTP::ZoneTargetsBelowOneR(p));CHECK(p.count==3);
  // Exclude mitigation, wrong side, unrecognised IND and out-of-session zones.
  iz[3].isMitigated=lz[3].isMitigated=true;
  iz[2].isBullish=lz[2].isBullish=buy;
  equal(pick(true),100+direction*20);equal(pick(false),100+direction*20);
  iz[0].isInducement=false;lz[0].createdTime=200;
  equal(pick(true),100+direction*30);equal(pick(false),100+direction*30);
  iz[4].inducementTime=200;lz[4].isMitigated=true;
  equal(pick(true),0);equal(pick(false),0);
  CHECK(CMarcoStagedTP::Build(p,buy,100,100-direction*10,pick(false),pick(true),4,priority,spread,.01,2));
  CHECK(p.count==4 && p.kind[0]==4 && p.kind[3]==2);equal(p.fraction[0],.25);equal(p.fraction[1],.25);
 }
 // US500 screenshot: 7308.80 entry and 7336.68 SL need >=27.88 points.
 CHECK(!CMarcoStagedTP::ZoneTargetAtLeastOneR(false,7308.8,27.88,7305.0,.4,.01,2));
 CHECK(CMarcoStagedTP::ZoneTargetAtLeastOneR(false,7308.8,27.88,7280.52,.4,.01,2));
 // Actual fill worsens risk; select next zones while retaining entry identity.
 SMarcoTPPlan p;CHECK(CMarcoStagedTP::Build(p,true,100,90,110,112,4,0,0,.01,2));
 p.reversalEntryEvent=123;p.reversalEntryTF=5;
 CMarcoStagedTP::RebaseFill(p,101,4,0,.01,2);CHECK(CMarcoStagedTP::ZoneTargetsBelowOneR(p));
 CHECK(CMarcoStagedTP::RefreshEntryZoneTargets(p,114,115,4,0,0,.01,2));
 CHECK(!CMarcoStagedTP::ZoneTargetsBelowOneR(p));CHECK(p.reversalEntryEvent==123 && p.reversalEntryTF==5);equal(p.entry,101);equal(p.initialSL,90);
 CHECK(CMarcoStagedTP::RefreshEntryZoneTargets(p,0,0,4,0,0,.01,2));CHECK(p.count==4 && p.kind[0]==4);
 p.remaining=.75;CHECK(!CMarcoStagedTP::RefreshEntryZoneTargets(p,120,121,4,0,0,.01,2));
 std::cout<<checks<<" minimum-R production selector and fill checks passed\n";
}
'''
with tempfile.TemporaryDirectory(prefix='partial_min_r_') as directory:
    cpp=Path(directory)/'test.cpp';exe=Path(directory)/'test.exe';cpp.write_text(source,encoding='utf8')
    subprocess.run([shutil.which('g++') or 'C:/MinGW/bin/g++.exe','-std=c++17','-O2',str(cpp),'-o',str(exe)],check=True)
    subprocess.run([str(exe)],check=True)
