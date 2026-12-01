"""Read-only trace of the marked Nov 23 IND zones using production context."""
from pathlib import Path
import subprocess,tempfile
root=Path(__file__).resolve().parents[2]
adapter=root/'Tests/Marcotrades/run_gold_sweep_link_tests.py'
scope={'__file__':str(adapter)}
exec(compile(adapter.read_text().split("support = r'''",1)[0],str(adapter),'exec'),scope)
env=scope['env']
main=r'''
bool selected(CInducementZone* z){
 return z->id=="Demand / Supply_BULL_1795389180" || z->id=="Swing POI_BEAR_1795396620" ||
 z->id=="Swing POI_BULL_1795417200" || z->id=="Swing POI_BEAR_1795419900" ||
 (z->isBullish && z->zoneLow>3608 && z->zoneLow<3612);
}
int main(int argc,char**argv){
 std::ifstream f(argv[1]);string line;std::getline(f,line);
 CMarketStructure::ConfigureConfirmation((ENUM_MS_CONFIRMATION_MODE)2);
 Settings* settings=new Settings(.001,1,0,false,false,false,false,"Absolute");settings->draw=false;
 ZigZag* zz=newInstance(settings);CMarcoM1LBContext ctx(1);
 ctx.Init(true,true,4,1,true,true,5,false,true,true, true,false,false,.001,true,1);
 int i=0;datetime lastLow=0;
 while(std::getline(f,line)){
  std::replace(line.begin(),line.end(),',',' ');std::istringstream row(line);
  datetime t;double o,h,l,c;long volume;row>>t>>o>>h>>l>>c>>volume;
  zz->update(h,l,t,volume,i++,true,false);ctx.Update(t,o,h,l,c,zz,.1);
  for(int n=0;n<ctx.ind->m_zones.Total();n++){
   auto z=(CInducementZone*)ctx.ind->m_zones.At(n);if(!selected(z)||!z->isInducement)continue;
   if(z->mitigationTime==t || z->qualifiedTime==t+60){
    std::cout<<"ZONE now="<<TimeToString(t+60)<<" id="<<z->id<<" bounds="<<z->zoneLow<<".."<<z->zoneHigh
     <<" touches="<<z->touchCount<<" qualified="<<TimeToString(z->qualifiedTime)<<" mitigation="<<TimeToString(z->mitigationTime)<<std::endl;
    if(z->mitigationTime==t){
     for(int b=0;b<ctx.ind->m_zones.Total();b++){
      auto other=(CInducementZone*)ctx.ind->m_zones.At(b);
      if(other==z||other->isBullish!=z->isBullish||!other->isInducement||other->structureRejected||other->qualifiedTime>t+60||other->createdTime<t-t%86400)continue;
      bool deeper=z->isBullish?(other->zoneLow<z->zoneLow&&other->zoneHigh<z->zoneHigh):(other->zoneLow>z->zoneLow&&other->zoneHigh>z->zoneHigh);
      if(deeper&&(!other->isMitigated||other->mitigationTime>=t))std::cout<<" STACK blocker="<<other->id<<" bounds="<<other->zoneLow<<".."<<other->zoneHigh<<" qualified="<<TimeToString(other->qualifiedTime)<<std::endl;
     }
    }
   }
  }
  if(t>=1795419000LL&&t<1795421400LL){
   for(int p=zz->pivots->Total()-1;p>=0;p--){
    auto pv=(Pivot*)zz->pivots->At(p);if(pv==zz->projection||pv->isHigh||pv->end->time==lastLow)continue;
    if(pv->end->time<lastLow)break;lastLow=pv->end->time;
    std::cout<<"LOW at="<<TimeToString(lastLow)<<" price="<<pv->end->price<<" known="<<TimeToString(t+60)<<std::endl;break;
   }
  }
  if(t>=1795439700LL&&t<=1795442100LL&&l<3613)std::cout<<"TOUCH bar="<<TimeToString(t)<<" low="<<l<<std::endl;
 }
 for(int n=0;n<ctx.ind->m_zones.Total();n++){
  auto z=(CInducementZone*)ctx.ind->m_zones.At(n);if(!selected(z)||!z->isInducement)continue;
  std::cout<<"FINAL "<<z->id<<" bounds="<<z->zoneLow<<".."<<z->zoneHigh<<" touches="<<z->touchCount
   <<" qualified="<<TimeToString(z->qualifiedTime)<<" mitigation="<<TimeToString(z->mitigationTime)<<std::endl;
 }
 for(int n=0;n<ctx.goldGuardInd.m_zones.Total();n++){
  auto z=(CInducementZone*)ctx.goldGuardInd.m_zones.At(n);
  if(z->id!="Demand / Supply_BULL_1795413360"&&z->id!="Demand / Supply_BULL_1795427400")continue;
  std::cout<<"OPPOSITE "<<z->id<<" bounds="<<z->zoneLow<<".."<<z->zoneHigh<<" touches="<<z->touchCount
   <<" qualified="<<TimeToString(z->qualifiedTime)<<" mitigation="<<TimeToString(z->mitigationTime)<<std::endl;
 }
}
'''
with tempfile.TemporaryDirectory(prefix='gold_nov23_ind_') as folder:
 cpp,exe=Path(folder)/'replay.cpp',Path(folder)/'replay.exe'
 cpp.write_text(env['mock']+env['source']+main)
 subprocess.run(['C:/MinGW/bin/g++.exe','-std=c++17','-O2','-fmax-errors=3',str(cpp),'-o',str(exe)],check=True)
 subprocess.run([str(exe),str(root/'Tests/Marcotrades/_review/gold_ind_zones_20261123_m1.csv')],check=True)
