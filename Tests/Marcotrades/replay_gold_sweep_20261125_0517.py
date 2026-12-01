"""Replay the Nov 25 SSL sell: the active opposing LB blocks its 05:17 entry."""
from pathlib import Path
import subprocess,tempfile
root=Path(__file__).resolve().parents[2];adapter=root/'Tests/Marcotrades/run_gold_sweep_link_tests.py'
scope={'__file__':str(adapter)}
exec(compile(adapter.read_text().split("support = r"+chr(39)*3,1)[0],str(adapter),'exec'),scope)
env=scope['env']
main=r"""
int main(int argc,char**argv){
 std::ifstream f(argv[1]);string line;std::getline(f,line);
 CMarketStructure::ConfigureConfirmation((ENUM_MS_CONFIRMATION_MODE)2);
 CMarcoIndEntryFilter::Configure(IND_ENTRY_PRICE);CMarcoOpposingLBEntryFilter::Configure(OPPOSING_LB_ENTRY_PRICE);
 Settings* settings=new Settings(.001,1,0,false,false,false,false,"Absolute");settings->draw=false;
 ZigZag* zz=newInstance(settings);CMarcoM1LBContext ctx(1);
 ctx.Init(true,true,4,1,true,true,5,false,true,true,true,false,false,.001,true,1,3);
 int i=0,checked=0;SGoldSweepSignal s{};std::cout<<std::fixed<<std::setprecision(3);
 while(std::getline(f,line)){
  std::replace(line.begin(),line.end(),',',' ');std::istringstream row(line);
  datetime t;double o,h,l,c;long volume;row>>t>>o>>h>>l>>c>>volume;
  if(t>1795585500LL)break;
  if(t>=1795579200LL && s.available==t){
   string id;SMarcoIndWait iw{};SMarcoOpposingLBWait lw{};
   bool buy=s.direction==1;double entry=o+(buy?.199:0);
   bool ind=ctx.indEntry.SkipPrice(iw,buy,s.pivotTime,s.available,t,entry,id,.199);
   std::cout<<"known="<<TimeToString(t)<<" side="<<s.direction<<" sweep="<<TimeToString(s.time)<<" protected="<<s.pivotPrice<<" entry="<<entry<<" IND="<<ind<<" zone="<<id<<"\n";
   for(auto z:ctx.indEntry.zones)if(z.id==id)std::cout<<" IND bounds="<<z.low<<".."<<z.high<<" known="<<TimeToString(z.available)<<" until="<<TimeToString(z.until)<<"\n";
   bool lb=ctx.opposingLBEntry.SkipPrice(lw,buy,s.pivotTime,s.available,t,entry,id,.199);
   std::cout<<" LB="<<lb<<" zone="<<id<<"\n";
   for(auto z:ctx.opposingLBEntry.zones)if(z.id==id)std::cout<<" LB bounds="<<z.low<<".."<<z.high<<" known="<<TimeToString(z.available)<<" until="<<TimeToString(z.until)<<"\n";
   if(s.time==1795582320LL){
    assert(t==1795583820LL && s.direction==-1 && !ind && lb);
    assert(id=="LB_BULL_1795579800" && std::abs(entry-3544.255)<1e-8);
    CMarcoOpposingLBEntryFilter::Configure(OPPOSING_LB_ENTRY_OFF);
    CMarcoOpposingLBEntryFilter::Reset(lw);
    assert(!ctx.opposingLBEntry.SkipPrice(lw,buy,s.pivotTime,s.available,t,entry,id,.199));
    CMarcoOpposingLBEntryFilter::Configure(OPPOSING_LB_ENTRY_PRICE);
    checked++;
   }
  }
  zz->update(h,l,t,volume,i++,true,false);ctx.Update(t,o,h,l,c,zz,.1);
  ctx.GoldSweepAtClose(t+60,s);
 }
 assert(checked==1);std::cout<<"Nov25 05:17 sweep opposing-LB guard regression passed\n";
}
"""
with tempfile.TemporaryDirectory(prefix='gold_nov25_0517_') as folder:
    folder=Path(folder)
    cpp=folder/'trace_sweep.cpp';exe=folder/'trace_sweep.exe';cpp.write_text(env['mock']+env['source']+main,encoding='utf-8')
    subprocess.run(['C:/MinGW/bin/g++.exe','-std=c++17','-O2','-fmax-errors=3',str(cpp),'-o',str(exe)],check=True)
    subprocess.run([str(exe),str(root/'Tests/Marcotrades/_review/gold_sweep_20261125_m1.csv')],check=True)
