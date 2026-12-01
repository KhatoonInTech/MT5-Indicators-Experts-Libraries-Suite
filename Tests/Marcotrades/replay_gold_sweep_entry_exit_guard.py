"""Read-only replay of the Nov 27 13:13 sweep entry versus later exit veto."""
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
 ctx.Init(true,true,4,1,true,true,5,false,true,true,true,false,false,.001,true,1);
 int i=0;SGoldSweepSignal signal{};
 while(std::getline(f,line)){
  std::replace(line.begin(),line.end(),',',' ');std::istringstream row(line);
  datetime t;double o,h,l,c;long volume;row>>t>>o>>h>>l>>c>>volume;
  if(t>1795786500LL)break;
  zz->update(h,l,t,volume,i++,true,false);ctx.Update(t,o,h,l,c,zz,.1);
  SGoldSweepSignal current;if(ctx.GoldSweepAtClose(t+60,current)&&current.time==1795784100LL)signal=current;
  if(t<1795784940LL||signal.time==0)continue;
  string id;bool blocked=ctx.GoldSweepOpposingInd(signal,t+60,id);
  datetime prior=0,from=signal.time;
  for(int e=0;e<ctx.rejectionHistory.EventCount();e++){
   SRejectionEvent ev;if(ctx.rejectionHistory.EventAt(e,signal.available,ev)&&ev.time<signal.time&&ev.time>prior&&
    (ev.name=="BR-BOS"||ev.name=="BR-CHoCH"))prior=ev.time;
  }
  datetime first=prior?prior:signal.time;from=first;
  for(int b=0;b<ctx.times.size();b++)if(ctx.times[b]+60>first&&ctx.times[b]+60<=t+60&&ctx.goldLowStarts[b]>0)
   from=std::min(from,ctx.goldLowStarts[b]);
  datetime ev=0;int d=0;double price=0;bool structure=ctx.GoldStructureAtClose(t+60,ev,d,price);
  std::cout<<"now="<<TimeToString(t+60)<<" sweep="<<TimeToString(signal.time)<<" previous="<<TimeToString(prior)
   <<" from="<<TimeToString(from)<<" lowScan="<<TimeToString(ctx.goldLowStarts.back())<<" blocked="<<blocked
   <<" id="<<id<<" structure="<<structure<<" dir="<<d<<std::endl;
  for(int n=0;n<ctx.goldGuardInd.m_zones.Total();n++){
   auto z=(CInducementZone*)ctx.goldGuardInd.m_zones.At(n);
   if(z->id!="Demand / Supply_BULL_1795762620")continue;
   std::cout<<" zone recognised="<<z->isInducement<<" rejected="<<z->structureRejected<<" touches="<<z->touchCount
    <<" qualified="<<TimeToString(z->qualifiedTime)<<" mitigated="<<z->isMitigated<<" at="<<TimeToString(z->mitigationTime)<<std::endl;
  }
 }
}
'''
with tempfile.TemporaryDirectory(prefix='gold_guard_trace_') as folder:
 cpp,exe=Path(folder)/'replay.cpp',Path(folder)/'replay.exe'
 cpp.write_text(env['mock']+env['source']+main)
 subprocess.run(['C:/MinGW/bin/g++.exe','-std=c++17','-O0','-fmax-errors=3',str(cpp),'-o',str(exe)],check=True)
 subprocess.run([str(exe),str(root/'Tests/Marcotrades/_review/gold_sweep_sl_20261127_m1.csv')],check=True)
