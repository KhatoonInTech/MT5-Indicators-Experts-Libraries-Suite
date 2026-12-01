"""Read-only production-context trace for the Nov 25 active IND sweep reference."""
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
 CMarketStructure::ConfigureConfirmation((ENUM_MS_CONFIRMATION_MODE)std::atoi(argv[2]));
 Settings* settings=new Settings(.001,1,0,false,false,false,false,"Absolute");settings->draw=false;
 ZigZag* zz=newInstance(settings);CMarcoM1LBContext ctx(1);
 ctx.Init(true,true,4,1,true,true,5,false,true,true,true,false,false,.001,true,1);
 int i=0;
 while(std::getline(f,line)){
  std::replace(line.begin(),line.end(),',',' ');std::istringstream row(line);
  datetime t;double o,h,l,c;long volume;row>>t>>o>>h>>l>>c>>volume;
  zz->update(h,l,t,volume,i++,true,false);ctx.Update(t,o,h,l,c,zz,.1);
  if(t<1795602600LL || t>1795606200LL)continue; // Nov 25 10:30--11:30 broker bars.
  datetime event=0;int direction=0;double close=0;
  if(ctx.GoldStructureAtClose(t+60,event,direction,close))
   std::cout<<"mode="<<argv[2]<<" STRUCTURE known="<<TimeToString(t+60)<<" event="<<TimeToString(event)<<" direction="<<direction<<std::endl;
  SGoldSweepSignal s;if(!ctx.GoldSweepAtClose(t+60,s))continue;
  string id;bool blocked=ctx.GoldSweepOpposingInd(s,t+60,id);
  std::cout<<"SWEEP known="<<TimeToString(s.available)<<" direction="<<s.direction<<" source="<<TimeToString(s.time)
   <<" line="<<s.sweepPrice<<" protected="<<TimeToString(s.pivotTime)<<"/"<<s.pivotPrice
   <<" activeIND="<<ctx.GoldSweepBeyondActiveInd(s,t+60)<<" linked="<<blocked<<" IND="<<id<<std::endl;
  for(int z=0;z<ctx.ind->m_zones.Total();z++){
   auto zone=(CInducementZone*)ctx.ind->m_zones.At(z);
   if(!zone->isInducement || zone->isMitigated || zone->isBullish!=(s.direction==1))continue;
   std::cout<<"ACTIVE "<<zone->id<<" touches="<<zone->touchCount<<" bounds="<<zone->zoneLow<<".."<<zone->zoneHigh<<std::endl;
  }
 }
}
'''
with tempfile.TemporaryDirectory(prefix='gold_active_ind_nov25_') as folder:
 cpp,exe=Path(folder)/'replay.cpp',Path(folder)/'replay.exe'
 cpp.write_text(env['mock']+env['source']+main)
 subprocess.run(['C:/MinGW/bin/g++.exe','-std=c++17','-O2','-fmax-errors=3',str(cpp),'-o',str(exe)],check=True)
 for mode in ('0','2'):
  subprocess.run([str(exe),str(root/'Tests/Marcotrades/_review/gold_sweep_20261125_m1.csv'),mode],check=True)
