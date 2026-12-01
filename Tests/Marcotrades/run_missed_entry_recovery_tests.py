"""Deterministic missed-entry policy tests; no terminal, orders or network."""
from pathlib import Path
import re, subprocess, tempfile

root=Path(__file__).resolve().parents[2]
source=(root/'Include/Custom/Marcotrades/missed_entry_recovery.mqh').read_text(encoding='utf-8-sig')
source=re.sub(r'\blong\b','long long',source)
live=(root/'Include/Custom/Marcotrades/marco_live_auto.mqh').read_text(encoding='utf-8-sig')
pivot=live[live.index('   bool RecoveryPivotCurrent('):live.index('   static bool       EntryVolumeRejected(')]
pivot=pivot.replace('zz.','zz->').replace('pivot.','pivot->').replace('pivot->end.','pivot->end->')
source+='''
#include <vector>
using datetime=long long;
struct Point{datetime time;double price;};
struct Pivot{Point *end=nullptr;string ln;};
struct PivotList{std::vector<Pivot*> v;int Total(){return v.size();}Pivot* At(int i){return v.at(i);}};
struct ZigZag{PivotList pivots;Pivot *projection=nullptr;};
int StringFind(string text,string part){auto p=text.find(part);return p==string::npos?-1:(int)p;}
'''+pivot
prefix=r'''
#include <cmath>
#include <iostream>
#include <string>
#include <cstdlib>
using string=std::string;
bool MathIsValidNumber(double x){return std::isfinite(x);}
template<class T>void ZeroMemory(T &v){v=T{};}
int checks=0;
#define CHECK(x) do{++checks;if(!(x)){std::cerr<<"Failure at line "<<__LINE__<<": "<<#x<<"\n";std::abort();}}while(0)
'''
cases=r'''
SMarcoMissedEntry begin(int direction){
 SMarcoMissedEntry s{};
 CHECK(CMarcoMissedEntryRecovery::Begin(s,"original-LB",direction,100000,100,100,100));
 return s;
}
void quote(SMarcoMissedEntry &s,long long at,double price){CHECK(CMarcoMissedEntryRecovery::Observe(s,at,price,price));}
int main(){
 Point point{100,99},later{200,105};Pivot original{&point,"pivot"},next{&later,"pivot"},projection{&later,"ZZ_Proj"};ZigZag zz;
 CHECK(!RecoveryPivotCurrent(nullptr,100,99));CHECK(!RecoveryPivotCurrent(&zz,100,99));
 zz.pivots.v={&original};CHECK(RecoveryPivotCurrent(&zz,100,99));
 zz.pivots.v.push_back(&projection);zz.projection=&projection;CHECK(RecoveryPivotCurrent(&zz,100,99));
 zz.pivots.v.insert(zz.pivots.v.begin()+1,&next);CHECK(!RecoveryPivotCurrent(&zz,100,99)); // historical leg cannot authorize the return
 CHECK(RecoveryPivotCurrent(&zz,200,105));CHECK(!RecoveryPivotCurrent(&zz,200,104));
 for(int d:{-1,1}){
  for(int good=0;good<=100;good++){
   auto s=begin(d);
   quote(s,100000,100+d);
   quote(s,100000+good*1000,100-d);
   quote(s,200000,100);
   CHECK(s.profitMsc==good*1000);CHECK(s.lossMsc==(100-good)*1000);
   CHECK(CMarcoMissedEntryRecovery::Evaluate(s,200000,true,true,true)==(good>50?RECOVERY_ALLOW:RECOVERY_SKIP));
   CHECK(s.retired==(good<=50));
  }
  for(int mask=0;mask<8;mask++){
   auto s=begin(d);quote(s,100000,100+d);quote(s,200000,100);
   auto decision=CMarcoMissedEntryRecovery::Evaluate(s,200000,mask&1,mask&2,mask&4);
   CHECK(decision==(mask==7?RECOVERY_ALLOW:RECOVERY_WAIT));CHECK(!s.retired);
  }
  // Neutral time is part of elapsed time; 40% profit + 60% neutral is not a majority.
  auto s=begin(d);quote(s,100000,100+d);quote(s,140000,100);quote(s,200000,100);
  CHECK(CMarcoMissedEntryRecovery::Evaluate(s,200000,true,true,true)==RECOVERY_SKIP);
  // A newer signal cannot overwrite the original entry or discard adverse history.
  s=begin(d);quote(s,100000,100-d);quote(s,180000,100+d);
  CHECK(!CMarcoMissedEntryRecovery::Begin(s,"later-CHoCH",d,180000,101,101,101));
  CHECK(s.entryMsc==100000 && s.entryPrice==100 && s.lossMsc==80000);
  quote(s,200000,100);CHECK(CMarcoMissedEntryRecovery::Evaluate(s,200000,true,true,true)==RECOVERY_SKIP);
  // Once skipped, a subsequently favorable excursion cannot resurrect the setup.
  quote(s,200000,100+d);quote(s,1000000,100);
  CHECK(CMarcoMissedEntryRecovery::Evaluate(s,1000000,true,true,true)==RECOVERY_SKIP);
  // Missing or stale history never authorizes an entry.
  s=begin(d);quote(s,100000,100+d);quote(s,200000,100);
  CHECK(CMarcoMissedEntryRecovery::Evaluate(s,200001,true,true,true)==RECOVERY_WAIT);
  s.completeHistory=false;CHECK(CMarcoMissedEntryRecovery::Evaluate(s,200000,true,true,true)==RECOVERY_WAIT);
  // A completed virtual trade or an already executed recovery is never revived.
  for(int closed=0;closed<2;closed++){
   s=begin(d);quote(s,100000,100+d);quote(s,200000,100);
   s.virtualClosed=closed;s.entered=!closed;
   CHECK(CMarcoMissedEntryRecovery::Evaluate(s,200000,true,true,true)==RECOVERY_SKIP);
  }
  // Tick frequency must not distort time dominance.
  s=begin(d);quote(s,100000,100+d);
  for(int i=1;i<800;i++)quote(s,100000+i*100,100+d);
  quote(s,180000,100-d);quote(s,200000,100);
  CHECK(s.profitMsc==80000 && s.lossMsc==20000);
  CHECK(CMarcoMissedEntryRecovery::Evaluate(s,200000,true,true,true)==RECOVERY_ALLOW);
 }
 auto s=begin(1);CHECK(!CMarcoMissedEntryRecovery::Observe(s,99999,100,100));CHECK(!s.completeHistory);
 s=begin(1);CHECK(!CMarcoMissedEntryRecovery::Observe(s,100001,101,100));CHECK(!s.completeHistory);
 std::cout<<checks<<" missed-entry recovery policy assertions passed\n";
}
'''
with tempfile.TemporaryDirectory(prefix='marco_missed_entry_') as tmp:
    cpp=Path(tmp)/'test.cpp';exe=Path(tmp)/'test.exe'
    cpp.write_text(prefix+source+cases,encoding='utf8')
    subprocess.run([r'C:\MinGW\bin\g++.exe','-std=c++17','-O2',str(cpp),'-o',str(exe)],check=True)
    subprocess.run([str(exe)],check=True)
