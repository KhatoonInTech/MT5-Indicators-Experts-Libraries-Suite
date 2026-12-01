"""Exercise production sweep renaming, including the adjacent BOS variants."""
from pathlib import Path
import subprocess
import tempfile

ROOT = Path(__file__).resolve().parents[2]
adapter = ROOT / 'Tests/Marcotrades/replay_us30_context.py'
env = {'__file__': str(adapter)}
exec(compile(adapter.read_text().split("main = r'''", 1)[0], str(adapter), 'exec'), env)
mock = env['mock'].replace(
    'template<class...A>void ObjectSetString(A...){}',
    'std::vector<std::pair<string,string>> labels; '
    'void ObjectSetString(int,string id,int,string value){labels.push_back({id,value});}')
mock += r'''
struct MqlDateTime {int year,mon,day,hour,min,sec;};
bool TimeToStruct(datetime t,MqlDateTime &v){time_t n=t;auto a=*gmtime(&n);v={a.tm_year+1900,a.tm_mon+1,a.tm_mday,a.tm_hour,a.tm_min,a.tm_sec};return true;}
datetime StructToTime(MqlDateTime v){std::tm t{};t.tm_year=v.year-1900;t.tm_mon=v.mon-1;t.tm_mday=v.day;t.tm_hour=v.hour;t.tm_min=v.min;t.tm_sec=v.sec;return std::mktime(&t);}
'''
main = r'''
int checks=0;
void checked(bool ok,int line){++checks;if(!ok){std::cerr<<"Failed check "<<checks<<" at line "<<line<<"\n";std::exit(1);}}
#define check(x) checked((x),__LINE__)
void add(CMarketStructure& m,int t,string n){m.AddEvent(t,n,t-10,t,100);m.ProcessRenamingRules();}
int main(){
 for(int tf:{1,3,15}) for(bool draw:{false,true}) for(bool bull:{false,true}){
  string bos=bull?"BL-BOS":"BR-BOS",choch=bull?"BL-CHoCH":"BR-CHoCH";
  string other=bull?"BR-CHoCH":"BL-CHoCH",swept=bull?"BSL-Swept":"SSL-Swept";
  string oppositeSweep=bull?"SSL-Swept":"BSL-Swept",oppositeBos=bull?"BR-BOS":"BL-BOS";
  // The original rules must still recognize a sweep only on the third event.
  CMarketStructure base;base.Init(draw,false,tf);labels.clear();
  add(base,100,bos);add(base,200,other);
  check(base.all_event_names.At(1)==other);
  check(base.swept_bsl_times.Total()+base.swept_ssl_times.Total()==0);
  add(base,300,choch);
  check(base.all_event_names.At(0)==bos);check(base.all_event_names.At(1)==swept);
  check(base.all_event_names.At(2)==choch);check(base.GetSweepConfirmingChochTime(200,!bull)==300);
  // Both variants use the same registry/history/chart update transaction.
  for(string middle:{choch,bos}){
   CMarketStructure m;m.Init(draw,false,tf);labels.clear();
   add(m,100,swept);
   if(bull)m.RegisterBSLSweep(100,90,100,200);else m.RegisterSSLSweep(100,90,100,200);
   add(m,200,middle);
   check(m.all_event_names.At(0)==swept);check(m.all_event_names.At(1)==middle);
   check(m.GetSweepConfirmingChochTime(200,bull)==0);
   add(m,300,other);
   check(m.all_event_names.At(0)==other);check(m.all_event_names.At(1)==oppositeSweep);
   check(m.all_event_names.At(2)==oppositeBos);
   check(m.m_events[2].name==other);check(m.m_events[3].name==oppositeSweep);
   check(m.m_events[4].name==oppositeBos);check(m.ev1_name==oppositeBos);check(m.ev2_name==oppositeSweep);
   check(m.GetSweepConfirmingChochTime(100,!bull)==0);
   check(m.GetSweepConfirmingChochTime(200,bull)==300);
   auto &removed=bull?m.swept_bsl_times:m.swept_ssl_times;
   auto &removedStart=bull?m.swept_bsl_start_times:m.swept_ssl_start_times;
   auto &removedEnd=bull?m.swept_bsl_end_times:m.swept_ssl_end_times;
   auto &removedConfirm=bull?m.swept_bsl_choch_times:m.swept_ssl_choch_times;
   check(removed.Total()==0&&removedStart.Total()==0&&removedEnd.Total()==0&&removedConfirm.Total()==0);
   auto &added=bull?m.swept_ssl_times:m.swept_bsl_times;
   auto &start=bull?m.swept_ssl_start_times:m.swept_bsl_start_times;
   auto &end=bull?m.swept_ssl_end_times:m.swept_bsl_end_times;
   check(added.Total()==1&&added.At(0)==200&&start.At(0)==190&&end.At(0)==200);
   check(m.all_event_times.At(0)==100&&m.all_event_times.At(1)==200&&m.all_event_times.At(2)==300);
   if(draw){check(labels.size()==3);check(labels[0].second==m.tf_str()+"-"+oppositeSweep);
    check(labels[1].second==m.tf_str()+"-"+oppositeBos);check(labels[2].second==m.tf_str()+"-"+other);
   }else check(labels.empty());
   m.ProcessRenamingRules();check(added.Total()==1); // Reprocessing is idempotent.
  }
  // A same-direction continuation must not confirm the opposite sweep.
  CMarketStructure noMatch;noMatch.Init(draw,false,tf);
  add(noMatch,100,swept);add(noMatch,200,bos);add(noMatch,300,bos);
  check(noMatch.all_event_names.At(0)==swept&&noMatch.all_event_names.At(1)==bos);
  check(noMatch.swept_bsl_times.Total()+noMatch.swept_ssl_times.Total()==0);
 }
 std::cout<<checks<<" sweep renaming checks passed\n";
}
'''
out = Path(tempfile.mkdtemp(prefix='marco_sweep_renaming_tests_'))
cpp, exe = out / 'sweep_renaming.cpp', out / 'sweep_renaming.exe'
cpp.write_text(mock + env['source'] + main, encoding='utf-8')
result = subprocess.run([r'C:\MinGW\bin\g++.exe', '-std=c++17', '-O1', str(cpp), '-o', str(exe)], capture_output=True, text=True)
if result.returncode:
    raise SystemExit(result.stderr)
result = subprocess.run([str(exe)], capture_output=True, text=True)
print(result.stdout + result.stderr, end='')
raise SystemExit(result.returncode)
