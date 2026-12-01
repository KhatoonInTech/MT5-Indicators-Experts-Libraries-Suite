"""Read-only trace of the Nov 25 afternoon SSL-Swept entry."""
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
 int i=0;SGoldSweepSignal pending{};
 while(std::getline(f,line)){
  std::replace(line.begin(),line.end(),',',' ');std::istringstream row(line);
  datetime t;double o,h,l,c;long volume;row>>t>>o>>h>>l>>c>>volume;
  if(t>=1795617720LL)break;
  zz->update(h,l,t,volume,i++,true,false);ctx.Update(t,o,h,l,c,zz,.1);
  if(t<1795611600LL)continue;
  datetime event=0;int direction=0;double close=0;
  if(ctx.GoldStructureAtClose(t+60,event,direction,close))
   std::cout<<"STRUCTURE "<<TimeToString(event)<<" known="<<TimeToString(t+60)<<" side="<<direction<<std::endl;
  SGoldSweepSignal s;
  if(ctx.GoldSweepAtClose(t+60,s)){
   string id;bool blocked=ctx.GoldSweepOpposingInd(s,t+60,id);
   std::cout<<std::fixed<<std::setprecision(3)<<"SWEEP source="<<TimeToString(s.time)<<" known="<<TimeToString(s.available)
    <<" side="<<s.direction<<" leg="<<TimeToString(s.legStart)<<" pivot="<<TimeToString(s.pivotTime)<<"/"<<s.pivotPrice
    <<" activeIND="<<ctx.GoldSweepBeyondActiveInd(s,t+60)<<" blocked="<<blocked<<" id="<<id<<std::endl;
   pending=s;
  }
  if(t+60==1795617660LL){
   std::cout<<"14:41 pending="<<TimeToString(pending.time)<<" anchor="<<pending.pivotPrice<<" valid="<<ctx.GoldSweepStillValid(pending,t+60)<<std::endl;
   for(int e=0;e<ctx.rejectionHistory.EventCount();e++){
    SRejectionEvent q;if(!ctx.rejectionHistory.EventAt(e,t+60,q)||q.time<1795608000LL)continue;
    std::cout<<q.name<<" "<<TimeToString(q.time)<<" known="<<TimeToString(q.available)<<" pivot="<<TimeToString(q.originTime)<<"/"<<q.originPrice<<std::endl;
   }
  }
 }
}
'''
with tempfile.TemporaryDirectory(prefix='gold_sell_nov25_') as folder:
 cpp,exe=Path(folder)/'replay.cpp',Path(folder)/'replay.exe'
 cpp.write_text(env['mock']+env['source']+main)
 subprocess.run(['C:/MinGW/bin/g++.exe','-std=c++17','-O2','-fmax-errors=3',str(cpp),'-o',str(exe)],check=True)
 subprocess.run([str(exe),str(root/'Tests/Marcotrades/_review/gold_sell_20261125_m1.csv')],check=True)
