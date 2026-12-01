"""Gold repeated-sweep waits with production history, renaming and protected pivots."""
from pathlib import Path
import subprocess,tempfile
root=Path(__file__).resolve().parents[2]
adapter=root/'Tests/Marcotrades/run_gold_sweep_link_tests.py'
scope={'__file__':str(adapter)}
exec(compile(adapter.read_text().split('support = r'+chr(39)*3,1)[0],str(adapter),'exec'),scope)
env=scope['env']
cases = r'''

int checks=0;
#define CHECK(x) do{++checks;if(!(x)){std::cerr<<"Failed "<<__LINE__<<": "<<#x<<"\n";std::exit(1);}}while(0)
int main(){
 for(int d:{-1,1})for(int count=0;count<=4;count++)for(bool blocked:{false,true})for(bool convert:{false,true}){
  CMarcoM1LBContext c(1);auto &h=c.rejectionHistory;SGoldSweepRepeat state{};
  string sw=d==1?"BSL-Swept":"SSL-Swept",bos=d==1?"BL-BOS":"BR-BOS";
  string osw=d==1?"SSL-Swept":"BSL-Swept",obos=d==1?"BR-BOS":"BL-BOS",och=d==1?"BR-CHoCH":"BL-CHoCH";
  h.Observe(sw,600,720,500,100);
  for(int j=0;j<count;j++)h.Observe(bos,660+j*120,720+j*120,600+j*120,d==1?80:120);
  SGoldSweepSignal first={600,720,600,d==1?80.:120.,d};if(blocked)CGoldRepeatedSweep::Block(state,first);
  h.Observe(sw,1440,1560,1400,100);
  h.Observe(bos,1500,1560,1440,d==1?95:105);
  c.times={1500};c.goldStructureEvents={1500};c.goldStructureDirections={d};c.closes={100};c.lows={90};c.highs={110};
  SGoldSweepSignal fresh{};CHECK(c.GoldSweepAtClose(1560,fresh));
  bool expected=blocked&&count<3;
  CHECK(c.GoldSweepRepeatRequired(state,fresh)==expected);
  c.ResolveGoldSweepRepeat(state,1560);CHECK(state.held==expected&&state.waiting==expected);
  if(!expected){CHECK(state.result.time==1440);continue;}
  CHECK(state.pending.pivotTime==1440&&state.pending.pivotPrice==(d==1?95:105));
  CHECK(state.confirmingEvent==1500);
  c.ResolveGoldSweepRepeat(state,1560);CHECK(state.held&&!state.released);
  c.ResolveGoldSweepRepeat(state,1620);CHECK(state.held&&!state.released);
  if(convert){h.Observe(och,1440,1740,1400,100);h.Observe(osw,1500,1740,1440,100);}
  h.Observe(convert?obos:bos,1680,1740,1650,convert?(d==1?108:92):(d==1?97:103));
  c.times.push_back(1680);c.goldStructureEvents.push_back(1680);c.goldStructureDirections.push_back(convert?-d:d);c.closes.push_back(100);c.lows.push_back(90);c.highs.push_back(110);
  c.ResolveGoldSweepRepeat(state,1740);
  CHECK(!state.held&&!state.waiting&&state.released);
  CHECK(state.result.direction==(convert?-d:d));CHECK(state.result.time==(convert?1500:1440));
  CHECK(state.result.pivotPrice==(convert?(d==1?108:92):(d==1?95:105)));
  c.ResolveGoldSweepRepeat(state,1800);CHECK(!state.released&&state.result.time==0);
 }
 // Historical labels are frozen at discovery; a counter structure or intervening
 // sweep ends the short same-side link. Independent states never borrow blocks.
 for(int d:{-1,1})for(int mode=0;mode<5;mode++){
  CMarcoM1LBContext c(1);auto &h=c.rejectionHistory;SGoldSweepRepeat entry{},exit{};
  string sw=d==1?"BSL-Swept":"SSL-Swept",bos=d==1?"BL-BOS":"BR-BOS",other=d==1?"BR-BOS":"BL-BOS";
  SGoldSweepSignal first={600,720,600,100.,d},second={1440,1560,1440,100.,d};
  h.Observe(sw,600,720,500,100);h.Observe(bos,660,720,600,100);
  h.Observe(mode==0?other:mode==1?sw:bos,900,960,840,100);
  if(mode==2)h.Observe(other,900,1800,840,100); // Future rename must not break the link.
  if(mode==3)h.Observe(other,900,1500,840,100); // Known before discovery does break it.
  if(mode==4)first.available=0;
  CGoldRepeatedSweep::Block(entry,first);
  CHECK(c.GoldSweepRepeatRequired(entry,second)==(mode==2));
  CHECK(!c.GoldSweepRepeatRequired(exit,second));
 }
 // Day expiry and an opposite structure without a verified conversion cannot execute.
 for(int d:{-1,1})for(bool day:{false,true}){
  SGoldSweepRepeat s{};s.waiting=true;s.pending={1440,1560,1440,100.,d};s.confirmingEvent=1500;
  SGoldSweepSignal empty{};
  CGoldRepeatedSweep::Step(s,empty,day?86400:1740,day?0:1680,-d,false,false,false,0,0);
  CHECK(!s.waiting&&!s.held&&!s.released&&s.result.time==0);
 }
 std::cout<<checks<<" repeated sweep history/confirmation checks passed\n";
}
'''

with tempfile.TemporaryDirectory(prefix='gold_repeat_sweep_test_') as tmp:
 cpp,exe=Path(tmp)/'test.cpp',Path(tmp)/'test.exe'
 cpp.write_text(env['mock']+env['source']+cases)
 subprocess.run(['C:/MinGW/bin/g++.exe','-std=c++17','-O2','-fmax-errors=3',str(cpp),'-o',str(exe)],check=True)
 subprocess.run([str(exe)],check=True)
