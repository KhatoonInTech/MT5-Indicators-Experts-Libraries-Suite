"""Worker tick reconstruction and append-only candle refresh, using production methods."""
from pathlib import Path
import re,subprocess,tempfile
root=Path(__file__).resolve().parents[2]
adapter=root/'Tests/Marcotrades/run_recovery_bridge_tests.py'
env={'__file__':str(adapter)}
exec(compile(adapter.read_text().split("cases=r'''")[0],str(adapter),'exec'),env)
worker=(root/'Experts/Custom EAs/Marcotrades/marco_recovery_worker.mq5').read_text()
def function(text,name):
 start=text.index(name);a=text.index('{',start);depth=1;i=a+1
 while depth:
  if text[i]=='{':depth+=1
  elif text[i]=='}':depth-=1
  i+=1
 return text[start:i]
ticks=function(worker,'void Ticks(')
history=(root/'Include/Custom/Marcotrades/recovery_history.mqh').read_text()
policy=(root/'Include/Custom/Marcotrades/staged_tp.mqh').read_text(encoding='utf-8-sig')
def convert(s):
 s=re.sub(r'\b(\w+)\s+&(\w+)\[\]',r'std::vector<\1> &\2',s)
 s=re.sub(r'\b(\w+)\s+(\w+)\[\]',r'std::vector<\1> \2',s)
 return re.sub(r'\blong\b','long long',s)
prefix=env['prefix'].replace('bool SymbolInfoTick(string,MqlTick &q){q={clockNow,100,100,clockNow*1000};return true;}',
 'std::vector<MqlTick> feed;bool SymbolInfoTick(string,MqlTick &q){if(feed.empty())return false;q=feed.back();return true;}')
support=r'''
const int COPY_TICKS_ALL=0,PERIOD_M1=1,SERIES_SYNCHRONIZED=1;using ENUM_TIMEFRAMES=int;
string IntegerToString(int x){return std::to_string(x);}
double MathMin(double a,double b){return std::min(a,b);}
double MathFloor(double x){return std::floor(x);}double MathCeil(double x){return std::ceil(x);}double MathRound(double x){return std::round(x);}
double NormalizeDouble(double x,int d){double scale=std::pow(10.,d);return std::round(x*scale)/scale;}
int errorCode=0,partialAfter=0,copyCalls=0;bool prefixFailure=false;
void ResetLastError(){errorCode=0;}int GetLastError(){return errorCode;}
int CopyTicksRange(string,std::vector<MqlTick>&out,int,ulong from,ulong through){
 ++copyCalls;out.clear();if(prefixFailure){errorCode=4401;return -1;}
 for(auto q:feed)if((ulong)q.time_msc>=from && (ulong)q.time_msc<=through)out.push_back(q);
 if(partialAfter>0 && copyCalls>=partialAfter)errorCode=4401;return out.size();
}
std::vector<SMarcoRecoveryRow> worker_records;std::vector<string> worker_symbols={"TEST"};
struct MqlRates{datetime time;double open,high,low,close;long long tick_volume;};std::vector<MqlRates> candles;bool synchronized=true;
bool SeriesInfoInteger(string,int,int){return synchronized;}
int CopyRates(string,int,datetime from,datetime through,std::vector<MqlRates>&out){out.clear();for(auto r:candles)if(r.time>=from && r.time<=through)out.push_back(r);return out.size();}
template<class T>void ArrayResize(std::vector<T>&v,int n,int){v.resize(n);}
template<class T>void ArrayCopy(std::vector<T>&a,std::vector<T>&b,int start){std::copy(b.begin(),b.end(),a.begin()+start);}
'''
cases=r'''
void reset(int dir=1){
 errorCode=partialAfter=copyCalls=0;prefixFailure=false;feed.clear();worker_records.assign(1,{});
 auto &r=worker_records[0];r.symbol="TEST";r.tf=3;r.coverage=200;r.stop=dir==1?90:110;r.finalTP=dir==1?120:80;
 r.state.setupId="ORIGINAL";r.state.entryMsc=100000;r.state.entryPrice=100;r.state.direction=dir;
 worker_tickPlans.assign(1,{});auto &p=worker_tickPlans[0];p.direction=dir;p.entry=100;p.initialSL=r.stop;p.remaining=1;
 p.count=2;p.price[0]=dir==1?110:90;p.price[1]=dir==1?120:80;p.fraction[0]=.75;p.fraction[1]=.25;
}
void tick(long long at,double price){feed.push_back({at/1000,price,price,at});}
int main(){
 for(int d:{-1,1}){
  reset(d);tick(99000,100+d);tick(180000,100-d);tick(200000,100);Ticks(0,100000);
  auto s=worker_records[0].state;CHECK(s.completeHistory && s.observedMsc==200000);CHECK(s.profitMsc==80000 && s.lossMsc==20000);
  CHECK(CMarcoMissedEntryRecovery::Evaluate(s,200000,true,true,true)==RECOVERY_ALLOW);
  int calls=copyCalls;Ticks(0,100000);CHECK(copyCalls==calls); // no repeated prefix/day replay
  tick(205000,100);Ticks(0,100000);CHECK(worker_records[0].state.profitMsc==80000 && worker_records[0].state.neutralMsc==5000);
  reset(d);tick(150000,100+d);tick(200000,100);Ticks(0,100000);
  CHECK(!worker_records[0].state.completeHistory); // no future quote seed before entry
  reset(d);tick(99000,100+d);tick(200000,100);prefixFailure=true;Ticks(0,100000);CHECK(worker_records[0].state.observedMsc==0);
  prefixFailure=false;partialAfter=copyCalls+2;Ticks(0,100000);CHECK(worker_records[0].state.observedMsc<200000);
  partialAfter=0;Ticks(0,100000);CHECK(worker_records[0].state.observedMsc==200000);
  reset(d);tick(99000,100+d);tick(120000,d==1?85:115);tick(200000,100);Ticks(0,100000);
  CHECK(!worker_records[0].state.virtualClosed); // newer moved stop is not applied retrospectively
  tick(200001,d==1?89:111);Ticks(0,100000);CHECK(worker_records[0].state.virtualClosed);
  reset(d);tick(99000,100+d);tick(200000,d==1?121:79);Ticks(0,100000);CHECK(worker_records[0].state.virtualClosed);
  reset(d);tick(99000,100+d);tick(200000,d==1?111:89);Ticks(0,100000);
  CHECK(!worker_records[0].state.virtualClosed);CHECK(worker_tickPlans[0].remaining==.25);CHECK(worker_records[0].stop==100);
  tick(200001,100);Ticks(0,100000);CHECK(worker_records[0].state.virtualClosed); // partial TP then BE, same candle
  reset(d);tick(99000,100+d);tick(200000,100);worker_records[0].state.retired=true;Ticks(0,100000);CHECK(copyCalls==0);
  reset(d);tick(99000,100+d);tick(150000,0);tick(200000,100);Ticks(0,100000);CHECK(!worker_records[0].state.completeHistory);
 }
 // Refresh the former forming bar, append its successor, preserve every older bar.
 std::vector<datetime> times{60,120};std::vector<double> o{1,2},h{2,3},l{.5,1.5},c{1.5,2.5};std::vector<long long> v{10,20};int count=2;
 candles={{60,99,99,99,99,999},{120,2,4,1,3,25},{180,3,5,2,4,30}};
 CHECK(CMarcoRecoveryHistory::Columns("TEST",1,180,count,times,o,h,l,c,v));
 CHECK(count==3 && times[2]==180 && h[1]==4 && c[1]==3 && v[1]==25);CHECK(o[0]==1 && v[0]==10);
 auto before=times;synchronized=false;CHECK(!CMarcoRecoveryHistory::Columns("TEST",1,240,count,times,o,h,l,c,v));CHECK(times==before && count==3);
 synchronized=true;candles={{240,4,5,3,4,10}};CHECK(!CMarcoRecoveryHistory::Columns("TEST",1,240,count,times,o,h,l,c,v));CHECK(times==before);
 std::cout<<checks<<" worker history assertions passed; no future seeding, partial reads, current exits, incremental bars\n";
}
'''
with tempfile.TemporaryDirectory(prefix='marco_recovery_worker_') as tmp:
 cpp=Path(tmp)/'test.cpp';exe=Path(tmp)/'test.exe'
 cpp.write_text(prefix+'\n'.join(env['parts'][:3])+support+policy+'\nstd::vector<SMarcoTPPlan> worker_tickPlans;\n'+convert(ticks)+'\n'+convert(history)+cases,encoding='utf8')
 subprocess.run([r'C:\MinGW\bin\g++.exe','-std=c++17','-O2',str(cpp),'-o',str(exe)],check=True)
 subprocess.run([str(exe)],check=True)
