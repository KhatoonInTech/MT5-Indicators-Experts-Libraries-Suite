"""Replay Gold's actual entry context: configurable guard history stays separate from entry qualification."""
from pathlib import Path
import re, subprocess, tempfile

root = Path(__file__).resolve().parents[2]
adapter = root / 'Tests/Marcotrades/run_gold_sweep_link_tests.py'
env = {'__file__': str(adapter)}
exec(compile(adapter.read_text().split('def method(name):', 1)[0], str(adapter), 'exec'), env)
engine = env['engine']
compiled = env['env']
mock = compiled['mock'].replace('const double _Point=.1', 'const double _Point=.001').replace('const int _Digits=1', 'const int _Digits=3')

# Only the dedicated guard consumes the extra histories. Entries, exits and LB
# qualification still consume the original configured-touch contexts.
assert engine.count('goldGuardInd.Init(guardMinTouches,') == 1
assert engine.count('goldGuardIndHtf.Init(m_guardIndMinTouches,') == 1
assert engine.count('goldGuardInd.Process(') == 1
assert engine.count('goldGuardIndHtf.Process(') == 1
assert 'ind.Init(minTouches,' in engine
assert 'm_sim.indHtf.Init(InpMinTouches,' in engine
assert 'm_sim.indLtf.Init(InpMinTouches,' in engine
assert 'm_applyEntryPolicyToPreventionExits,EntryFrame(),m_guardIndMinTouches);' in engine
indicator=(root/'Indicators/Custom/Marcotrades/gold_deVanci_trades.mq5').read_text()
# The default is user-configurable; exercise 2/3/4 below instead of pinning it to 2.
assert re.search(r'input int InpGuardIndMinTouches\s*=\s*[1-9]\d*;', indicator)
assert 'instance.m_guardIndMinTouches=InpGuardIndMinTouches;' in indicator


main = r'''
int main(int argc,char**argv){
 CMarketStructure::ConfigureConfirmation((ENUM_MS_CONFIRMATION_MODE)2);
 for(int touches:{2,4})for(int guardTouches:{2,3,4}){
  Settings* settings=new Settings(.001,1,0,false,false,false,false,"Absolute");settings->draw=false;
  ZigZag* zz=newInstance(settings);zz->zoneStartTime=1795737600LL;
  CMarcoM1LBContext ctx(1);
  ctx.Init(true,true,touches,1,true,true,5,false,true,true,true,false,false,.001,true,1,guardTouches);
  std::ifstream f(argv[1]);string line;std::getline(f,line);int i=0;bool inspected=false,blocked=false;
  while(std::getline(f,line)){
   std::replace(line.begin(),line.end(),',',' ');std::istringstream row(line);
   datetime t;double o,h,l,c;long volume;row>>t>>o>>h>>l>>c>>volume;
   if(t>1795766400LL)break;
   zz->update(h,l,t,volume,i++,true,false);ctx.Update(t,o,h,l,c,zz,.1);
   if(t==1795764360LL){ // 07:26 mitigation, known at the following close.
    CInducementZone* guard=nullptr;CInducementZone* entry=nullptr;
    for(int z=0;z<ctx.goldGuardInd.m_zones.Total();z++){
     auto p=(CInducementZone*)ctx.goldGuardInd.m_zones.At(z);
     if(p->id=="Demand / Supply_BULL_1795763400")guard=p;
    }
    for(int z=0;z<ctx.ind->m_zones.Total();z++){
     auto p=(CInducementZone*)ctx.ind->m_zones.At(z);
     if(p->id=="Demand / Supply_BULL_1795763400")entry=p;
    }
    assert(guard&&entry&&guard!=entry);
    assert(guard->touchCount==2&&guard->isInducement==(guardTouches==2)&&!guard->structureRejected&&guard->isMitigated);
    assert((guard->qualifiedTime==1795764300LL)==(guardTouches==2));assert(guard->mitigationTime==t);
    assert(entry->isInducement==(touches==2));
    assert((entry->qualifiedTime>0)==(touches==2));inspected=true;
   }
   if(t==1795766400LL){
    string linked;
    assert(!ctx.OpposingIndMitigation(false,t,t+60,3653.25,3666.73,t+59,linked));
    blocked=ctx.OpposingIndMitigation(false,t,t+60,3653.25,3666.73,t+60,linked);
    if(guardTouches==2)assert(blocked);
    if(guardTouches>2)assert(linked!="Demand / Supply_BULL_1795763400");
    std::cout<<"Entry min="<<touches<<" guard min="<<guardTouches<<" blocked="<<blocked<<" by "<<linked<<"\n";
   }
  }
  assert(inspected);delete zz;
 }
 std::cout<<"Gold configurable guard qualification, timing and entry isolation passed\n";
}
'''
with tempfile.TemporaryDirectory(prefix='gold_two_touch_') as folder:
    cpp, exe = Path(folder)/'test.cpp', Path(folder)/'test.exe'
    cpp.write_text(mock + compiled['source'] + main)
    subprocess.run(['C:/MinGW/bin/g++.exe', '-std=c++17', '-O2', '-fmax-errors=3', str(cpp), '-o', str(exe)], check=True)
    subprocess.run([str(exe), str(root/'Tests/Marcotrades/_review/gold_ind_link_20261127_m1.csv')], check=True)
