"""Read-only Gold context trace for the Nov 24 sweep screenshot."""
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
  SGoldSweepSignal s;if(t<1795478400LL || !ctx.GoldSweepAtClose(t+60,s))continue;
  string id;bool blocked=ctx.GoldSweepOpposingInd(s,t+60,id);
  std::cout<<"mode="<<argv[2]<<" known="<<TimeToString(s.available)<<" side="<<s.direction
    <<" sweep="<<TimeToString(s.time)<<" line="<<std::fixed<<std::setprecision(3)<<s.sweepPrice
    <<" protected="<<TimeToString(s.pivotTime)<<"/"<<s.pivotPrice<<" linked="<<blocked<<" IND="<<id<<std::endl;
  for(int z=0;z<ctx.goldGuardInd.m_zones.Total();z++){
   auto zone=(CInducementZone*)ctx.goldGuardInd.m_zones.At(z);if(zone->id!=id)continue;
   std::cout<<"blocking zone "<<zone->id<<" touches="<<zone->touchCount<<" qualified="<<TimeToString(zone->qualifiedTime)
    <<" mitigation="<<TimeToString(zone->mitigationTime)<<" bounds="<<zone->zoneLow<<".."<<zone->zoneHigh<<std::endl;
  }
 }
 for(int e=0;e<ctx.rejectionHistory.EventCount();e++){
  SRejectionEvent event;if(!ctx.rejectionHistory.EventAt(e,1795492800LL,event)||event.time<1795478400LL)continue;
  std::cout<<"FINAL "<<TimeToString(event.time)<<" "<<event.name<<" level="<<event.linePrice<<" known="<<TimeToString(event.available)<<std::endl;
 }
}
'''
with tempfile.TemporaryDirectory(prefix='gold_nov24_sweep_') as folder:
 cpp,exe=Path(folder)/'replay.cpp',Path(folder)/'replay.exe'
 cpp.write_text(env['mock']+env['source']+main)
 subprocess.run(['C:/MinGW/bin/g++.exe','-std=c++17','-O2','-fmax-errors=3',str(cpp),'-o',str(exe)],check=True)
 for mode in ('0','2'):
  subprocess.run([str(exe),str(root/'Tests/Marcotrades/_review/gold_sweep_20261124_m1.csv'),mode],check=True)
