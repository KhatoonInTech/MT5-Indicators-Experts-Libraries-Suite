"""Entry-TF routing and non-M1 candle boundaries using production policies. No orders."""
from pathlib import Path
import re, subprocess, tempfile

root = Path(__file__).resolve().parents[2]
base = root / 'Tests/Marcotrades/run_opposing_entry_wait_tests.py'
env = {'__file__': str(base)}
exec(compile(base.read_text().split("parts.append(r'''\nint checks=", 1)[0], str(base), 'exec'), env)
parts = env['parts']

# Use the actual resolver from each engine, including LB-TF resolution per instance.
for name, cls in [('marco_backtest.mqh', 'BacktestFrame'),
                  ('marco_live_auto.mqh', 'LiveFrame'),
                  ('gold_deVanci_backtest.mqh', 'GoldFrame')]:
    source = (root / 'Include/Custom/Marcotrades' / name).read_text(encoding='utf-8-sig')
    method = re.search(r'ENUM_TIMEFRAMES EntryFrame\(\) \{[^}]+\}', source).group()
    parts.append('class ' + cls + ' {public: int m_entryTF=1,m_tradeTF=5; ' + method + '};')
    assert 'm_tpVicinityTF           = EntryFrame();' in source
    assert 'm_tpTF                   = entryTF==ENTRY_TF_LB ? trdTF : (ENUM_TIMEFRAMES)entryTF;' in source
    assert 'CMarcoOpposingEntryWait::CaptureMomentum' in source
    assert 'ENTRY_TF_M3 = PERIOD_M3' in source
    assert 'ENTRY_TF_M5 = PERIOD_M5' in source
    assert 'ENTRY_TF_LB = 0' in source

parts.append(r'''
int checks=0;
#define check(x) do{checks++;if(!(x)){std::cerr<<"entry-TF check line "<<__LINE__<<": "<<#x<<"\n";std::exit(1);}}while(0)
template<class E>void resolve(){
 E e;
 for(int setup:{1,2,3,4,5,15})for(int entry:{0,1,2,3,5,15}){
  e.m_tradeTF=setup;e.m_entryTF=entry;check(e.EntryFrame()==(entry==0?setup:entry));
 }
}
void candleRules(int tf,bool bull){
 int sec=tf*60;datetime start=sec*20,confirmed=start+sec;
 // A pivot inside the selected candle is valid, even if before its last M1 minute.
 check(CTradeRejection::M1Pivot(bull,!bull,start,105,start+sec-1,confirmed,confirmed,100,110,tf));
 check(!CTradeRejection::M1Pivot(bull,!bull,start-sec,105,start+sec-1,confirmed,confirmed,100,110,tf));
 check(!CTradeRejection::M1Pivot(bull,!bull,start,105,start+1,confirmed,confirmed-1,100,110,tf));
 check(!CTradeRejection::M1Expired(start,confirmed,tf));
 check(CTradeRejection::M1Expired(confirmed,confirmed,tf));

 CTradeRejectionHistory history;SMarcoOpposingEntryWait state{};SRejectionEvent event;
 state.entryFrame=tf;state.required=state.waiting=true;state.since=start-1;
 history.Observe(bull?"BL-CHoCH":"BR-CHoCH",start,confirmed,start-2,105,108);
 check(CMarcoOpposingEntryWait::ConfirmationTF(state)==tf);
 check(!CMarcoOpposingEntryWait::Ready(state,history,history,tf,bull,confirmed-1,100,110,0,event));
 check(CMarcoOpposingEntryWait::Ready(state,history,history,tf,bull,confirmed,100,110,0,event));
 check(CMarcoOpposingEntryWait::Ready(state,history,history,tf,bull,confirmed+sec-1,100,110,0,event));
 check(!CMarcoOpposingEntryWait::Ready(state,history,history,tf,bull,confirmed+sec,100,110,0,event));

 // Two adjacent selected-TF structures after nearby-IND mitigation.
 SMarcoOpposingEntryWait nearby{};nearby.entryFrame=tf;
 nearby.nearbyArmed=true;nearby.nearbyMitigated=start-1;
 history.Observe(bull?"BL-BOS":"BR-BOS",confirmed,confirmed+sec,start-2,105,108);
 check(!CMarcoNearbyIndWait::Ready(nearby,history,history,tf,bull,confirmed+sec-1,event));
 check(CMarcoNearbyIndWait::Ready(nearby,history,history,tf,bull,confirmed+sec,event));
 check(CMarcoNearbyIndWait::Ready(nearby,history,history,tf,bull,confirmed+2*sec-1,event));
 check(!CMarcoNearbyIndWait::Ready(nearby,history,history,tf,bull,confirmed+2*sec,event));

 // Giveback must not confirm at an intervening M1 close or use a new candle's peak.
 SMarcoTPPlan p;int d=bull?1:-1;
 check(CMarcoStagedTP::Build(p,bull,100,100-d*10,0,0,1,0,0,.01,2));
 CMarcoStagedTP::RebaseFill(p,100,3,0,.01,2);
 CMarcoStagedTP::GivebackTick(p,start+1,100+d*22,3,sec);
 CMarcoStagedTP::GivebackTick(p,start+59,100+d*11,3,sec);
 if(tf>1){CMarcoStagedTP::GivebackTick(p,start+60,100+d*11,3,sec);check(!p.giveback.pending);}
 check(!p.giveback.pending);
 CMarcoStagedTP::GivebackTick(p,start+sec,100+d*15,3,sec);
 check(p.giveback.pending);check(p.giveback.confirmed==start+sec);
 check(CMarcoStagedTP::GivebackReady(p,100+d*15,start+sec));
}
template<class E>void contextRouting(){
 E e;e.entryFrame=3;e.m_tradeTF=5;
 check(e.MomentumHistory(3)==&e.context.rawExitHistory);
 check(e.MomentumHistory(5)==&e.m_htfRawExit);
 check(e.MomentumHistory(1)==nullptr);
 SMarcoOpposingEntryWait s{};s.entryFrame=3;
 check(e.MomentumZigZag(s)==e.zzEntry);
 e.entryFrame=5;check(e.MomentumHistory(5)==&e.context.rawExitHistory);
}
int main(){
 resolve<BacktestFrame>();resolve<LiveFrame>();resolve<GoldFrame>();
 contextRouting<LiveWait>();contextRouting<BacktestWait>();
 for(int tf:{1,2,3,5,15})for(bool bull:{false,true})candleRules(tf,bull);
 // Setup == entry is scanned only once for exits.
 EntryContext ctx;LiveObserver live;BacktestObserver back;
 live.m1LBContext=&ctx;back.m1LBContext=&ctx;
 live.m_entryTF=back.m_entryTF=3;live.m_tradeTF=back.m_tradeTF=3;
 int slot=0,tf=0;
 check(live.OpposingExitHistory(0,true,slot,tf)==nullptr);
 check(back.OpposingExitHistory(0,true,slot,tf)==nullptr);
 check(live.OpposingExitHistory(1,true,slot,tf)==&live.m_htfRawExit);
 check(back.OpposingExitHistory(1,true,slot,tf)==&back.m_htfRawExit);
 std::cout<<checks<<" selected-entry-timeframe checks passed\n";
}
''')
with tempfile.TemporaryDirectory(prefix='marco_entry_tf_') as temp:
    cpp=Path(temp)/'test.cpp';exe=Path(temp)/'test.exe'
    cpp.write_text('\n'.join(parts),encoding='utf-8')
    subprocess.run([r'C:/MinGW/bin/g++.exe','-std=c++17','-O2',str(cpp),'-o',str(exe)],check=True)
    subprocess.run([str(exe)],check=True)
