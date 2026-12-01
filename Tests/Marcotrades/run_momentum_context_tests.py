"""Production intermediate-TF engines: closed bars, catch-up and missing history.

Runs the real ZigZag, structure, IND and LB pipeline offline; no terminal/orders.
"""
from pathlib import Path
import re, subprocess, tempfile
root=Path(__file__).resolve().parents[2]
adapter=root/'Tests/Marcotrades/replay_us30_context.py'
env={'__file__':str(adapter)}
exec(compile(adapter.read_text().split("main = r'''",1)[0],str(adapter),'exec'),env)
source=(root/'Include/Custom/Marcotrades/momentum_context.mqh').read_text(encoding='utf-8-sig')
source=re.sub(r'^#include.*$','',source,flags=re.M).replace('private:','public:')
source=source.replace('datetime times[], start, sessionStart, checkedThrough;',
                      'std::vector<datetime> times; datetime start, sessionStart, checkedThrough;')
source=source.replace('double opens[], highs[], lows[], closes[], pip;',
                      'std::vector<double> opens, highs, lows, closes; double pip;')
source=source.replace('CMarcoMomentumContext *contexts[];','std::vector<CMarcoMomentumContext*> contexts;')
source=source.replace('ENUM_TIMEFRAMES &result[]','std::vector<ENUM_TIMEFRAMES> &result')
source=re.sub(r'(\w+)\s+(\w+)\[\]',r'std::vector<\1> \2',source)
for pointer in ('ms','ds','sp','ob','fz','bb','ind','lbs','zz','settings','context'):
    source=re.sub(r'\b'+pointer+r'\.',pointer+'->',source)
source=re.sub(r'(contexts\[[^]]+\])\.',r'\1->',source)
mock=env['mock']
mock=mock.replace('datetime TimeCurrent(){return 1794528000;}','datetime TimeCurrent(){return 1795478400+86400*4;}')
mock+=r'''
const int clrNONE=0,SYMBOL_POINT=9999;
struct MqlDateTime {int year,mon,day,hour,min,sec;};
bool TimeToStruct(datetime t,MqlDateTime &out){time_t stamp=t;auto v=*gmtime(&stamp);out={v.tm_year+1900,v.tm_mon+1,v.tm_mday,v.tm_hour,v.tm_min,v.tm_sec};return true;}
datetime StructToTime(MqlDateTime v){std::tm t{};t.tm_year=v.year-1900;t.tm_mon=v.mon-1;t.tm_mday=v.day;t.tm_hour=v.hour;t.tm_min=v.min;t.tm_sec=v.sec;return std::mktime(&t);}
'''
minutes={'M2':2,'M3':3,'M4':4,'M5':5,'M6':6,'M10':10,'M12':12,'M15':15,
         'M20':20,'M30':30,'H1':60,'H2':120,'H3':180,'H4':240,'H6':360,'H8':480,'H12':720,'D1':1440,'W1':10080}
for name,value in minutes.items():
    token='PERIOD_'+name
    if token in env['tokens']:mock=mock.replace(token+'=0',token+'='+str(value))
    else:mock+='\nconst int '+token+'='+str(value)+';'
support=r'''
const int SERIES_SYNCHRONIZED=999;
const datetime startDay=1795478400;
bool synchronized=true,failCopy=false,onlyCurrentDay=false;
int requests=0;
struct MqlRates {datetime time;double open,high,low,close;long tick_volume;};
bool SeriesInfoInteger(string,int,int){return synchronized;}
struct Pool {
 int Rates(string,int tf,datetime from,datetime through,std::vector<MqlRates>&out){
  requests++;out.clear();if(failCopy)return -1;
  int seconds=PeriodSeconds(tf);
  datetime first=from+(seconds-from%seconds)%seconds;
  for(datetime t=first;t<=through;t+=seconds){
   if(onlyCurrentDay&&t<startDay+86400)continue;
   double k=double((t-startDay)/seconds),p=100+10*std::sin(k*.48)+k*.6;
   out.push_back({t,p,p+2,p-2,p+std::sin(k),100});
  }
  return out.size();
 }
} g_marcoCalculations;
class CMarcoHistoryContext {public:static bool HasPriorContext(datetime bar,datetime session){return bar>0&&bar<session-session%86400;}};
'''
cases=r'''
int checks=0;
#define check(x) do{checks++;if(!(x)){std::cerr<<"context assertion "<<checks<<" line "<<__LINE__<<"\n";std::exit(1);}}while(0)
void init(CMarcoMomentumContext &c,int tf){c.Init("TEST",tf,startDay,startDay+86400,.1,.001,1,"Absolute",true,true,2,0,false,true,0,false,true,true,true,true,true);}
string snapshot(CMarcoMomentumContext &c){
 std::ostringstream out;out<<std::setprecision(17);
 out<<c.ms->trend<<' '<<c.ms->protected_level_time<<' '<<c.ms->protected_level_price<<' '<<c.ms->target_level_time<<' '<<c.ms->target_level_price;
 for(int i=0;i<c.history.EventCount();i++){SRejectionEvent e;if(c.history.EventAt(i,startDay+86400*3,e))out<<e.name<<' '<<e.time<<' '<<e.available<<' '<<e.originTime<<' '<<e.originPrice;}
 for(int i=0;i<c.history.ZoneCount();i++){SRejectionLB z;c.history.ZoneAt(i,z);out<<z.id<<' '<<z.available<<' '<<z.until;}
 return out.str();
}
int main(){
 for(int mode:{0,1,2})for(int tf:{2,3,4,5,6,10,12}){
  CMarketStructure::ConfigureConfirmation((ENUM_MS_CONFIRMATION_MODE)mode);
  CMarcoMomentumContext stepped,batch;init(stepped,tf);init(batch,tf);
  int seconds=tf*60;datetime end=startDay+seconds*160;
  // A forming candle contributes no structure, LB, or ZigZag pivot.
  check(stepped.Advance(startDay+seconds-1));check(stepped.times.empty());check(stepped.history.EventCount()==0);
  for(datetime now=startDay+seconds;now<=end;now+=60){
   check(stepped.Advance(now));
   check(stepped.times.back()+seconds<=now);
   SRejectionEvent e;if(stepped.history.Latest(now,e))check(e.available<=now);
  }
  check(batch.Advance(end));check(batch.times.size()==160);check(snapshot(stepped)==snapshot(batch));
  check(batch.history.EventCount()>0);check(batch.ms->m_tf==tf);
  string frozen=snapshot(batch);int calls=requests;
  check(batch.Advance(end));check(batch.Advance(end-60));check(requests==calls);check(snapshot(batch)==frozen);
  // Historical queries cannot see an event's later revision/availability.
  for(int i=0;i<batch.history.EventCount();i++){SRejectionEvent e;
   if(batch.history.EventAt(i,end,e)){SRejectionEvent before;check(!batch.history.EventAt(i,e.available-1,before));}}
 }
 CMarcoMomentumContexts manager;std::vector<int> frames;
 // The dedicated entry context must use the same selected-TF event clock.
 for(int tf:{1,2,3,5,15}){
  CMarcoMomentumContext producer;init(producer,tf);
  datetime end=startDay+tf*60*160;check(producer.Advance(end));
  Settings *settings=new Settings(.001,1,clrNONE,true,false,false,false,"Absolute");
  settings->draw=false;ZigZag *entry=newInstance(settings);entry->zoneStartTime=startDay+86400;
  CMarcoM1LBContext ctx;
  ctx.Init(true,true,2,0,false,true,0,false,true,true,true,true,true,.01,false,tf);
  check(ctx.ms->m_tf==tf);
  for(int i=0;i<(int)producer.times.size();i++){
   entry->update(producer.highs[i],producer.lows[i],producer.times[i],1,i,true,false);
   ctx.Update(producer.times[i],producer.opens[i],producer.highs[i],producer.lows[i],producer.closes[i],entry,.1);
  }
  SRejectionEvent selected,expected;
  check(ctx.rawExitHistory.Latest(end,selected));check(producer.history.Latest(end,expected));
  check(selected.name==expected.name);check(selected.time==expected.time);
  check(selected.available==expected.available);check(selected.available>=selected.time+tf*60);
  delete entry;
 }
 CMarcoMomentumContexts::Timeframes(frames,5);check((frames==std::vector<int>{2,3,4}));
 CMarcoMomentumContexts::Timeframes(frames,15);check((frames==std::vector<int>{2,3,4,5,6,10,12}));
 CMarcoMomentumContexts::Timeframes(frames,1);check(frames.empty());
 CMarcoMomentumContexts::Timeframes(frames,2);check(frames.empty());
 CMarcoMomentumContexts::Timeframes(frames,5,3);check((frames==std::vector<int>{4}));
 CMarcoMomentumContexts::Timeframes(frames,5,5);check(frames.empty());
 CMarcoMomentumContexts::Timeframes(frames,3,5);check((frames==std::vector<int>{4}));
 CMarcoMomentumContexts::Timeframes(frames,15,5);check((frames==std::vector<int>{6,10,12}));
 manager.Init("TEST",5,startDay,startDay+86400,.1,.001,1,"Absolute",true,true,2,0,false,true,0,false,true,true,true,true,true);
 check(manager.Count()==3);check(manager.Find(4)!=nullptr);check(manager.Find(1)==nullptr);check(manager.Find(5)==nullptr);
 synchronized=false;check(!manager.Advance(startDay+600));check(manager.At(0)->times.empty());
 synchronized=true;failCopy=true;check(!manager.Advance(startDay+600));check(manager.At(0)->times.empty());
 failCopy=false;check(manager.Advance(startDay+600));check(!manager.At(0)->times.empty());
 manager.Clear();check(manager.Count()==0);check(!manager.initialized);check(!manager.Advance(startDay+600));
 CMarcoMomentumContext missing;init(missing,3);onlyCurrentDay=true;
 check(!missing.Advance(startDay+86400+600));check(missing.times.empty());
 onlyCurrentDay=false;check(missing.Advance(startDay+86400+600));check(!missing.times.empty());
 std::cout<<checks<<" intermediate-TF context assertions passed\n";
}
'''
# Enum spelling comes from the production header, not a second confirmation implementation.
enum_name=re.search(r'enum\s+(\w+)\s*\{\s*MS_CONFIRM_HIGH_LOW',
                    (root/'Include/Custom/ZigZag/market_structure.mqh').read_text(encoding='utf-8-sig')).group(1)
cases=cases.replace('ENUM_MS_CONFIRMATION_MODE',enum_name)
with tempfile.TemporaryDirectory(prefix='marco_momentum_context_') as directory:
    cpp=Path(directory)/'test.cpp';exe=Path(directory)/'test.exe'
    cpp.write_text(mock+'\n'+env['source']+'\n'+support+'\n'+source+'\n'+cases,encoding='utf8')
    subprocess.run([r'C:/MinGW/bin/g++.exe','-std=c++17','-O2',str(cpp),'-o',str(exe)],check=True)
    subprocess.run([str(exe)],check=True)
