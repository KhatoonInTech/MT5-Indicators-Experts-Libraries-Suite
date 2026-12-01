"""Exercise Gold's production RR ladder and shared exit accounting, without MT5."""
from pathlib import Path
import shutil, subprocess, tempfile

root = Path(__file__).resolve().parents[2]
mock = (root/'Tests/Marcotrades/staged_tp_mocks.cpp').read_text()
policy = (root/'Include/Custom/Marcotrades/staged_tp.mqh').read_text(encoding='utf-8-sig')
tests = r'''
int checks=0;
#define CHECK(x) do { ++checks; if(!(x)){std::cerr<<"Failed line "<<__LINE__<<": "<<#x<<"\n";std::exit(1);} } while(0)
void eq(double a,double b){CHECK(std::abs(a-b)<1e-8);}
int main(){
 for(bool buy:{false,true}){
  int d=buy?1:-1;
  for(double rr:{.5,1.5,2.,2.5,3.,4.,5.,10.,256.}){
   SMarcoTPPlan p;
   CHECK(CMarcoStagedTP::Build(p,buy,10000,10000-d*10,0,0,rr,2,0,.01,2));
   int n=(int)std::ceil(rr);CHECK(p.count==n);
   CHECK(CMarcoStagedTP::Primary(p)==n-1);
   double total=0,expectedR=0;
   for(int i=0;i<n;i++){
    double r=i==n-1?rr:i+1.;
    eq(p.price[i],10000+d*r*10);eq(p.fraction[i],1./n);total+=p.fraction[i];
    expectedR+=r*p.fraction[i];
   }
   eq(total,1);
   // A changed fill must preserve every rung's own R multiple.
   CMarcoStagedTP::RebaseFill(p,10000+d,rr,0,.01,2);
   for(int i=0;i<n;i++)eq(p.price[i],10000+d+d*(i==n-1?rr:i+1.)*11);
   for(int i=0;i<n;i++){
    CHECK(CMarcoStagedTP::Next(p)==i);
    CMarcoStagedTP::Exit(p,i,p.fraction[i],p.price[i],100+i);
    eq(p.remaining,1.-double(i+1)/n);
   }
   CHECK(CMarcoStagedTP::Next(p)==-1);eq(p.realizedR,expectedR);
  }
  SMarcoTPPlan p;
  CHECK(CMarcoStagedTP::Build(p,buy,10000,10000-d*10,0,0,4,2,.25,.01,2));
  for(int i=0;i<4;i++)eq(p.price[i],10000+d*((i+1)*10-.25));
  // Existing one-R exception and structural allocations stay intact.
  CHECK(CMarcoStagedTP::Build(p,buy,10000,10000-d*10,0,0,1,2,0,.01,2));
  CHECK(p.count==2);eq(p.fraction[0],.75);eq(p.fraction[1],.25);CHECK(p.kind[1]==3);
  for(int priority=0;priority<3;priority++){
   CHECK(CMarcoStagedTP::Build(p,buy,10000,10000-d*10,10000+d*20,0,4,priority,0,.01,2));
   CHECK(p.count==2&&p.kind[0]==0&&p.kind[1]==2);
   eq(p.fraction[0],priority==2?.25:.75);
   CHECK(CMarcoStagedTP::Build(p,buy,10000,10000-d*10,10000+d*20,10000+d*30,4,priority,0,.01,2));
   CHECK(p.count==3);eq(p.fraction[priority],.5);
  }
  CHECK(!CMarcoStagedTP::Build(p,buy,10000,10000-d*10,0,0,257,2,0,.01,2));
  CHECK(CMarcoStagedTP::Build(p,buy,10000,10000-d*10,0,0,4,2,0,.01,2));
  // Gap through every target books all shares once at the open.
  double fill=10000+d*50,last=0;
  CMarcoStagedTP::Bar(p,200,fill,fill,fill,fill,false,0,false,0,last);
  eq(p.remaining,0);eq(p.realizedR,5);eq(last,fill);
  for(int i=0;i<4;i++)eq(p.closed[i],.25);
  // Existing BE rule: two completed quarter targets protect the remainder.
  CHECK(CMarcoStagedTP::Build(p,buy,10000,10000-d*10,0,0,4,2,0,.01,2));
  CMarcoStagedTP::Exit(p,0,.25,p.price[0],300);CHECK(!p.breakeven);
  CMarcoStagedTP::Exit(p,1,.25,p.price[1],301);CHECK(p.breakeven);
  CHECK(CMarcoStagedTP::Extend(p,1,4,.01,2,302));
  eq(p.price[2],10000+d*30);eq(p.price[3],10000+d*80);
 }
 std::cout<<checks<<" Gold RR ladder checks passed\n";
}
'''
with tempfile.TemporaryDirectory(prefix='gold_rr_ladder_') as folder:
    cpp, exe = Path(folder)/'test.cpp', Path(folder)/'test.exe'
    cpp.write_text(mock+'\n#define GOLD_DEVANCI_R_LADDER\n'+policy+tests)
    subprocess.run([shutil.which('g++') or 'C:/MinGW/bin/g++.exe', '-std=c++17', str(cpp), '-o', str(exe)], check=True)
    subprocess.run([str(exe)], check=True)
