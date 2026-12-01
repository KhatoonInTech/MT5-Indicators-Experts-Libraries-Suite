"""Execute Gold's production IND touch/cluster paths in both distance modes."""
from pathlib import Path
import subprocess
import tempfile

root = Path(__file__).resolve().parents[2]
adapter = root/'Tests/Marcotrades/run_gold_sweep_link_tests.py'
scope = {'__file__': str(adapter)}
exec(compile(adapter.read_text().split('def method(name):', 1)[0], str(adapter), 'exec'), scope)
env = scope['env']

# Verify harvesting, mitigation and touch detection still differ only in distance units.
# Qualification intentionally uses the new fixed two-touch structural decision.
inc = root/'Include/Custom/Marcotrades'
shared = (inc/'Inducements.mqh').read_text(encoding='utf-8-sig')
gold = (inc/'gold_deVanci_inducements.mqh').read_text()
gold = gold[gold.index('//+------------------------------------------------------------------+') :]
gold = gold.replace('double clusterTol = CGoldIndDistances::Cluster(m_clusterTolerancePips,pipSize,zLow,zHigh);',
                    'double clusterTol = m_clusterTolerancePips * pipSize;')
gold = gold.replace('      int p_total = zz.pivots.Total();',
                    '      int p_total = zz.pivots.Total();\n      double prox = m_proximityPips * pipSize;')
gold = gold.replace('         double prox = CGoldIndDistances::Proximity(m_proximityPips,pipSize,zone.zoneLow,zone.zoneHigh);\n\n','')
# Exclude the separately tested qualification state and policy from this distance comparison.
gold=gold.replace('   datetime          structureCheckedTime; // Structural decision frozen at two confirmed touches.\n   datetime          displayKnownTime;     // Includes historical-only recognition after mitigation.\n','')
gold=gold.replace('      structureCheckedTime = 0;\n      displayKnownTime   = 0;\n','')
a,b=gold.index('   void QualifyZone('),gold.index('   // --- STEP 4:')
gold=gold[:a]+shared[shared.index('   void QualifyZone('):shared.index('   // --- STEP 4:')]+gold[b:]
# Gold has an independently tested mitigation dropdown; normalize only that policy.
a,b=gold.index('enum ENUM_GOLD_IND_MITIGATION'),gold.index('//+------------------------------------------------------------------+',gold.index('enum ENUM_GOLD_IND_MITIGATION'))
gold=gold[:a]+gold[b:]
a,b=gold.index('   void              UpdateMitigations('),gold.index('   // --- STEP 3:')
gold=gold[:a]+shared[shared.index('   void              UpdateMitigations('):shared.index('   // --- STEP 3:')]+gold[b:]
gold=gold.replace('UpdateMitigations(current_i, time, high, low, close);','UpdateMitigations(current_i, time, high, low);')
assert gold == shared, 'Detection changes extend beyond distances and qualification'


cases = r'''
int checks=0;
#define CHECK(x) do{++checks;if(!(x)){std::cerr<<"Failed "<<__LINE__<<": "<<#x<<"\n";std::exit(1);}}while(0)
bool near(double a,double b){return std::abs(a-b)<1e-9;}
void init(CInducementLogic &ind,bool merge=true,bool expand=false){
 ind.Init(2,1,true,true,true,false,false,false,merge,5,expand);
}
int touches(bool bull,double midpoint,double gap,double pip){
 CInducementLogic ind;init(ind);
 ind.RegisterZone("test",bull,midpoint+1,midpoint-1,10,0,nullptr,pip);
 double price=bull?midpoint+1+gap:midpoint-1-gap;
 ZigZag zz(new Settings());
 zz.pivots->Add(new Pivot("","",!bull,0,new chart_point(10,0,price),new chart_point(20,1,price)));
 zz.pivots->Add(new Pivot("","",bull,0,new chart_point(20,1,price),new chart_point(30,2,price)));
 std::vector<datetime> times{10,20,30};std::vector<double> prices{price,price,price};
 ind.UpdateTouches(2,times,prices,prices,prices,prices,&zz,pip);
 auto zone=(CInducementZone*)ind.m_zones->At(0);
 int count=zone->touchCount;
 ind.UpdateTouches(2,times,prices,prices,prices,prices,&zz,pip);
 CHECK(zone->touchCount==count); // Same pivot cannot count twice.
 return count;
}
int clusters(bool bull,double midpoint,double gap,double pip,bool merge=true,bool expand=false){
 CInducementLogic ind;init(ind,merge,expand);
 ind.RegisterZone("first",bull,midpoint-1-gap,midpoint-3-gap,10,0,nullptr,pip);
 ind.RegisterZone("second",bull,midpoint+1,midpoint-1,20,1,nullptr,pip);
 if(ind.m_zones->Total()==1 && expand){
  auto zone=(CInducementZone*)ind.m_zones->At(0);CHECK(near(zone->zoneHigh,midpoint+1));
 }
 return ind.m_zones->Total();
}
int main(){
 auto pips=GOLD_IND_DISTANCE_PIPS,percent=GOLD_IND_DISTANCE_PRICE_PERCENT;
 for(bool bull:{false,true})for(double pip:{.01,.1,1.0}){
  CHECK(CGoldIndDistances::Configure(pips,.01,1,pips,.01,5));
  for(double mid:{100.0,3500.0,35000.0}){
   CHECK(near(CGoldIndDistances::Proximity(1,pip,mid-1,mid+1),pip));
   CHECK(touches(bull,mid,pip*.9,pip)==1);
   CHECK(touches(bull,mid,pip*1.1,pip)==0);
   CHECK(clusters(bull,mid,5*pip*.9,pip)==1);
   CHECK(clusters(bull,mid,5*pip*1.1,pip)==2);
  }
  CHECK(CGoldIndDistances::Configure(percent,.01,1,percent,.02,5));
  for(double mid:{100.0,3500.0,35000.0}){
   double touch=mid*.0001,cluster=mid*.0002;
   CHECK(near(CGoldIndDistances::Proximity(1,pip,mid-1,mid+1),touch));
   CHECK(near(CGoldIndDistances::Cluster(5,pip,mid-1,mid+1),cluster));
   CHECK(touches(bull,mid,touch*.9,pip)==1);
   CHECK(touches(bull,mid,touch*1.1,pip)==0);
   CHECK(clusters(bull,mid,cluster*.9,pip)==1);
   CHECK(clusters(bull,mid,cluster*1.1,pip)==2);
   CHECK(clusters(bull,mid,cluster*.9,pip,false)==2);
   CHECK(clusters(bull,mid,cluster*.9,pip,true,true)==1);
  }
 }
 // Independent selectors; inactive settings do not affect the selected units.
 CHECK(CGoldIndDistances::Configure(percent,.01,999,pips,99,5));
 CHECK(near(CGoldIndDistances::Proximity(999,.1,3499,3501),.35));
 CHECK(near(CGoldIndDistances::Cluster(5,.1,3499,3501),.5));
 CHECK(CGoldIndDistances::Configure(pips,99,1,percent,.01,999));
 CHECK(near(CGoldIndDistances::Proximity(1,.1,3499,3501),.1));
 CHECK(near(CGoldIndDistances::Cluster(999,.1,3499,3501),.35));
 CHECK(CGoldIndDistances::Configure(percent,0,1,percent,0,5));
 CHECK(touches(true,3500,0,.1)==1);CHECK(touches(false,3500,.001,.1)==0);
 CHECK(clusters(true,3500,0,.1)==1);CHECK(clusters(false,3500,.001,.1)==2);
 for(double bad:{-1.0,100.0,INFINITY*1.0,NAN*1.0}){
  CHECK(!CGoldIndDistances::Configure(percent,bad,1,pips,0,5));
  CHECK(!CGoldIndDistances::Configure(pips,0,1,percent,bad,5));
 }
 CHECK(!CGoldIndDistances::Configure(pips,0,-1,pips,0,5));
 CHECK(!CGoldIndDistances::Configure(pips,0,1,pips,0,-1));
 CHECK(!CGoldIndDistances::Configure((ENUM_GOLD_IND_DISTANCE_MODE)5,0,1,pips,0,5));
 std::cout<<checks<<" Gold IND distance checks passed\n";
}
'''
with tempfile.TemporaryDirectory(prefix='gold_ind_distances_') as folder:
    cpp, exe = Path(folder)/'test.cpp', Path(folder)/'test.exe'
    cpp.write_text(env['mock']+env['source']+cases)
    subprocess.run(['C:/MinGW/bin/g++.exe','-std=c++17','-O0','-fmax-errors=3',str(cpp),'-o',str(exe)],check=True)
    subprocess.run([str(exe)],check=True)
