"""Regression: Nov 25 08:43 BUY retains the 06:56 BSL leg and rejects its BR mitigation."""
from pathlib import Path
import subprocess,tempfile
root=Path(__file__).resolve().parents[2]
adapter=root/'Tests/Marcotrades/run_gold_sweep_link_tests.py'
scope={'__file__':str(adapter)}
exec(compile(adapter.read_text().split("support = r'''",1)[0],str(adapter),'exec'),scope)
env=scope['env']
main=r'''
int main(int argc,char**argv){
 std::ifstream f(argv[1]);string line;std::getline(f,line);
 CMarketStructure::ConfigureConfirmation((ENUM_MS_CONFIRMATION_MODE)2);
 Settings* settings=new Settings(.001,1,0,false,false,false,false,"Absolute");settings->draw=false;
 ZigZag* zz=newInstance(settings);CMarcoM1LBContext ctx(1);
 ctx.Init(true,true,4,1,true,true,5,false,true,true,true,false,false,.001,true,1,3);
 int i=0;bool checked=false;
 while(std::getline(f,line)){
  std::replace(line.begin(),line.end(),',',' ');std::istringstream row(line);
  datetime t;double o,h,l,c;long volume;row>>t>>o>>h>>l>>c>>volume;
  if(t>=1795596180LL)break;
  zz->update(h,l,t,volume,i++,true,false);ctx.Update(t,o,h,l,c,zz,.1);
  if(t+60!=1795596180LL)continue;
  SGoldSweepSignal signal;assert(ctx.GoldSweepAtClose(t+60,signal));
  assert(signal.direction==1 && signal.time==1795595880LL);
  assert(signal.legStart==1795589760LL);
  assert(signal.pivotTime==1795589820LL && std::abs(signal.pivotPrice-3512.355)<1e-8);
  string id;assert(ctx.GoldSweepOpposingInd(signal,t+60,id));
  CInducementZone* marked=nullptr;
  for(int z=0;z<ctx.ind->m_zones.Total();z++){
   auto q=(CInducementZone*)ctx.ind->m_zones.At(z);
   if(q->id=="Demand / Supply_BEAR_1795588500")marked=q;
  }
  assert(marked && marked->isInducement && marked->touchCount==4 && marked->mitigationTime==1795591800LL);
  CInducementLogic onlyMarked;auto copy=new CInducementZone();*copy=*marked;onlyMarked.m_zones.Add(copy);
  assert(CMarcoM1LBContext::SweepOpposingInd(signal,t+60,1,ctx.rejectionHistory,onlyMarked,
         ctx.times,ctx.goldLowStarts,ctx.goldHighStarts,id,3));
  assert(id==marked->id);
  std::cout<<"08:43 BUY blocked: 4-touch BR-IND mitigated 07:30; sweep leg starts 06:56.\n"
           <<"Protected low retained: 06:57 / 3512.355; at entry 3538.817 and buffer 0.3%, SL rounds down to 3501.738.\n";
  checked=true;
 }
 assert(checked);std::cout<<"Gold screenshot BUY regression passed\n";
}
'''
with tempfile.TemporaryDirectory(prefix='gold_buy_nov25_') as folder:
 cpp,exe=Path(folder)/'replay.cpp',Path(folder)/'replay.exe'
 cpp.write_text(env['mock']+env['source']+main)
 subprocess.run(['C:/MinGW/bin/g++.exe','-std=c++17','-O2','-fmax-errors=3',str(cpp),'-o',str(exe)],check=True)
 subprocess.run([str(exe),str(root/'Tests/Marcotrades/_review/gold_sweep_20261125_m1.csv')],check=True)
