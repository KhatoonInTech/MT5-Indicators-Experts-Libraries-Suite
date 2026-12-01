"""Replay the Nov 27 sweep-SL screenshot with the actual Gold context and OHLC."""
from pathlib import Path
import subprocess, tempfile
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
 int i=0;bool checked=false;
 while(std::getline(f,line)){
  std::replace(line.begin(),line.end(),',',' ');std::istringstream row(line);
  datetime t;double o,h,l,c;long volume;row>>t>>o>>h>>l>>c>>volume;
  zz->update(h,l,t,volume,i++,true,false);ctx.Update(t,o,h,l,c,zz,.1);
  SGoldSweepSignal s;if(!ctx.GoldSweepAtClose(t+60,s))continue;
  if(t>=1795788000LL && t<1795795200LL){
   std::cout<<"known="<<TimeToString(s.available)<<" side="<<s.direction<<" sweep="<<TimeToString(s.time)
            <<" protected="<<TimeToString(s.pivotTime)<<"/"<<std::fixed<<std::setprecision(3)<<s.pivotPrice<<"\n";
  }
  if(t+60==1795790220LL){ // 2026-11-27 14:37:00
   assert(s.direction==-1);assert(std::abs(s.pivotPrice-3641.545)<.00001);
   assert(s.pivotTime==1795789260LL);checked=true; // 14:21 protected HIGH, not 14:15 LOW 3632.269.
   std::cout<<"SELL regression: protected HIGH 3641.545; 0.3% entry buffer -> SL 3652.437 at tick .001\n";
  }
 }
 assert(checked);std::cout<<"Gold screenshot sweep anchor replay passed\n";
}
'''
with tempfile.TemporaryDirectory(prefix='gold_sweep_sl_') as folder:
 cpp,exe=Path(folder)/'replay.cpp',Path(folder)/'replay.exe'
 cpp.write_text(env['mock']+env['source']+main)
 subprocess.run(['C:/MinGW/bin/g++.exe','-std=c++17','-O0','-fmax-errors=3',str(cpp),'-o',str(exe)],check=True)
 subprocess.run([str(exe),str(root/'Tests/Marcotrades/_review/gold_sweep_sl_20261127_m1.csv')],check=True)
