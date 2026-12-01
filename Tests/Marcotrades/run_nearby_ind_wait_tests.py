"""Nearby same-direction IND gate: production histories, policy and live/replay resolvers."""
from pathlib import Path
import re, subprocess, tempfile
root=Path(__file__).resolve().parents[2]
base=root/'Tests/Marcotrades/run_opposing_entry_wait_tests.py'
prefix=base.read_text().split("parts.append(r'"+"''\nint checks=",1)[0]
env={'__file__':str(base)};exec(compile(prefix,str(base),'exec'),env);parts=env['parts']
sl=(root/'Include/Custom/Marcotrades/sl_buffer.mqh').read_text(encoding='utf-8-sig')
sl=re.sub(r'^#include.*$','',sl,flags=re.M)
units=r"""
struct SMarcoSymbolUnits{double pip=1;};
struct CMarcoSymbolUnits{
 static bool Buffer(double p,double pip,double &d){d=p*pip;return d>=0;}
 static bool Load(string,SMarcoSymbolUnits&){return true;}
 static bool RoundStop(double p,bool,SMarcoSymbolUnits&,double &o){o=p;return true;}
 static bool BufferedStop(string,double p,double b,bool buy,double &o){o=p+(buy?-b:b);return true;}
};
"""
parts=[units+sl if s.startswith('struct CMarcoSLBuffer') else s for s in parts]

clusters=(root/'Include/Custom/Marcotrades/lb_entry_clusters.mqh').read_text(encoding='utf-8-sig')
clusters=re.sub(r'^#include.*$','',clusters,flags=re.M)
clusters=re.sub(r'\b(\w+)\s+(\w+)\[\];',r'std::vector<\1> \2;',clusters)
parts.append(clusters)
parts=[s.replace('bool sourceActive=true','datetime createdTime=600,opposingRejectedAt=0;bool sourceActive=true') for s in parts]
parts.append(r"""
enum{LB_TRIGGER_BL_IND=1,LB_TRIGGER_BR_IND=2};
struct CLiquidityBlock{string id="setup";bool isBullish=true,isMitigated=true;int triggerType=0;double zoneLow=100,zoneHigh=110;datetime createdTime=600,causalChochTime=600;};
struct ClusterSources{std::vector<CLiquidityBlock*> v;int Total(){return v.size();}CLiquidityBlock* At(int i){return v.at(i);}};
struct CLiquidityBlockLogic{ClusterSources m_candidates;};
""")
for name,cls in [('marco_live_auto.mqh','LiveCluster'),('marco_backtest.mqh','BacktestCluster')]:
 source=(root/'Include/Custom/Marcotrades'/name).read_text(encoding='utf-8-sig')
 start=source.index('   void ObserveEntryClusters(');end=source.index('{',start)+1;depth=1
 while depth:depth+=(source[end]=='{')-(source[end]=='}');end+=1
 method=source[start:end].replace('logic.','logic->').replace('lb.','lb->')
 # The replay engine owns the book, while live receives a locked account book.
 if cls=='BacktestCluster': method=method.replace('void ObserveEntryClusters(datetime','void ObserveEntryClusters(CMarcoLBEntryClusters &s_clusters,datetime')
 parts.append('class '+cls+r""" {public:
 TestLB m_htf_lbs[1];int m_htf_lb_count=1,m_tradeTF=3,m_htf_bars_count=1;string m_symbol="TEST";
 std::vector<datetime> m_htf_time{660};std::vector<double> m_htf_low{90},m_htf_high{120};
 struct{int nextHtf=1;std::vector<datetime> htf_time{660};std::vector<double> htf_low{90},htf_high{120};}m_sim;
 CTradeRejectionHistory m_htfRawExit;
 bool NearbyPending(int k){return CMarcoNearbyIndWait::Pending(m_htf_lbs[k].opposingWait,m_htf_lbs[k].touchCount);}
 """+method+'\n};')

parts.append(r"""
int checks=0;
void checkAt(bool ok,int line){checks++;if(!ok){std::cerr<<"failed line "<<line<<" check "<<checks<<"\n";std::exit(1);}}
#define check(x) checkAt((x),__LINE__)
void eq(double a,double b){check(std::abs(a-b)<1e-8);}
void event(CTradeRejectionHistory &h,bool bull,int time,int origin=0,double price=105){
 h.Observe(bull?"BL-CHoCH":"BR-CHoCH",time,time+60,origin?origin:time-60,price,105);
}
void zone(CTradeRejectionHistory &h,bool bull,string id,int at=600,double gap=1){
 h.ObserveIndZone(id,bull,bull?97:110+gap,bull?100-gap:113,at,false);
}
void status(CTradeRejectionHistory &h,bool bull,int touch,int now,int want,int waiting,int last){
 int matches=0,pending=0;datetime at=0;
 h.NearbyIndStatus(bull,bull?100:110,2,touch,now,matches,pending,at);
 check(matches==want);check(pending==waiting);check(at==last);
}
void history(bool bull){
 CTradeRejectionHistory h;zone(h,bull,"near");zone(h,bull,"far",600,3);zone(h,!bull,"wrong");
 zone(h,bull,"future",960);status(h,bull,900,900,1,1,0);
 // Geometry is frozen at the touch, not expanded retrospectively.
 h.ObserveIndZone("near",bull,bull?95:111,bull?99:115,960,false);status(h,bull,900,1000,1,1,0);
 h.ObserveIndZone("near",bull,95,115,1080,true);status(h,bull,900,1079,1,1,0);status(h,bull,900,1080,1,0,1080);
 h.ObserveIndZone("late-recognition",bull,97,99,1200,true);status(h,bull,900,1260,1,0,1080);
 // Exact distance is inclusive; beyond it is excluded.
 CTradeRejectionHistory edge;zone(edge,bull,"edge",600,2);status(edge,bull,900,900,1,1,0);
 // Overlapping/crossing the outer LB boundary is not a zone beyond it.
 CTradeRejectionHistory overlap;overlap.ObserveIndZone("cross",bull,bull?99:109,bull?101:111,600,false);
 status(overlap,bull,900,900,0,0,0);
}
void pair(bool bull){
 CTradeRejectionHistory h;SRejectionEvent first,second;event(h,bull,840,600);event(h,bull,1020,700);
 check(!CMarcoNearbyIndWait::Pair(h,bull,900,1080,first,second));
 // Shared earlier origin is deliberately allowed for two M1 structures.
 event(h,bull,1140,700);check(CMarcoNearbyIndWait::Pair(h,bull,900,1200,first,second));
 check(first.time==1020 && second.time==1140);
 event(h,!bull,1260,1200);check(!CMarcoNearbyIndWait::Pair(h,bull,900,1320,first,second));
 event(h,bull,1380,1300);check(!CMarcoNearbyIndWait::Pair(h,bull,900,1440,first,second));
 event(h,bull,1500,1300);check(CMarcoNearbyIndWait::Pair(h,bull,900,1560,first,second));
 // Equal confirmation availability cannot count twice.
 CTradeRejectionHistory simultaneous;simultaneous.Observe(bull?"BL-BOS":"BR-BOS",1020,1200,700,105);
 simultaneous.Observe(bull?"BL-BOS":"BR-BOS",1140,1200,700,105);
 check(!CMarcoNearbyIndWait::Pair(simultaneous,bull,900,1200,first,second));
}
template<class E> void engine(bool bull){
 CMarcoSLBuffer::Configure(SL_BUFFER_PIP_SIZE,0);
 E e;e.m_tradeTF=5;e.m_slBufferPips=2;e.m_htf_lbs[0].isBullish=bull;
 CMarcoMomentumContext intermediate;intermediate.tf=4;e.m_momentumContexts.v.push_back(&intermediate);
 zone(e.context.rawExitHistory,bull,"m1");zone(e.m_htfRawExit,bull,"setup");zone(intermediate.history,bull,"m4");
 e.ObserveSetupTouch(0,900,100,110,900);check(e.NearbyPending(0));check(e.m_htf_lbs[0].opposingWait.required);
 check(e.CaptureEntryMomentum(0,900));
 SRejectionEvent out;check(!e.ResolveOpposingEntry(0,960,105,out));
 e.context.rawExitHistory.ObserveIndZone("m1",bull,97,113,1020,true);
 e.m_htfRawExit.ObserveIndZone("setup",bull,97,113,1080,true);
 check(e.ObserveNearbyInd(0,1080));check(e.m_htf_lbs[0].opposingWait.nearbyMitigated==0); // M4 still pending
 // Original LB becomes mitigated/absent. Only this pending attempt survives.
 e.m_htf_lbs[0].sourceActive=false;e.m_htf_lbs[0].isMitigated=true;
 check(!e.EntryUnavailable(0));check(e.m_htf_lbs[0].touchCount==0);
 intermediate.history.ObserveIndZone("m4",bull,97,113,1140,true);
 check(e.ObserveNearbyInd(0,1140));check(e.m_htf_lbs[0].opposingWait.nearbyMitigated==1140);
 event(e.context.rawExitHistory,bull,1200,1080,bull?96:114);e.m_last_entry_bar=1200;
 Point pt{1080,bull?96.:114.};Pivot pivot{!bull,&pt,"locked"};e.zz.pivots.v.push_back(&pivot);
 check(!e.ResolveOpposingEntry(0,1260,105,out));
 event(e.context.rawExitHistory,bull,1320,1080,bull?96:114);e.m_last_entry_bar=1320;
 check(e.ResolveOpposingEntry(0,1380,105,out));check(out.originTime==1080);
 check(CMarcoOpposingEntryWait::EntryAvailable(e.m_htf_lbs[0].opposingWait,out)==1380);
 check(!e.ResolveOpposingEntry(0,1440,105,out)); // no stale second-candle entry
 e.m_htf_lbs[0].touchCount=1;check(e.EntryUnavailable(0));check(!e.ResolveOpposingEntry(0,1380,105,out));
 E ordinary;ordinary.m_htf_lbs[0].isMitigated=true;check(ordinary.EntryUnavailable(0));check(!ordinary.NearbyPending(0));
}
template<class E> void percentage(bool bull){
 CMarcoSLBuffer::Configure(SL_BUFFER_PRICE_PERCENTAGE,0.2);
 E e;e.m_tradeTF=3;e.m_slBufferPips=999;e.m_htf_lbs[0].isBullish=bull;
 e.m_htf_lbs[0].zoneLow=50000;e.m_htf_lbs[0].zoneHigh=50100;
 double boundary=bull?50000:50100;
 e.context.rawExitHistory.ObserveIndZone("near",bull,bull?49890:50200,bull?49900:50210,600,false);
 e.ObserveSetupTouch(0,900,50000,50100,900);check(e.NearbyPending(0));
 eq(e.m_htf_lbs[0].opposingWait.nearbyDistance,boundary*.002); // boundary, not current quote or future entry
}
void momentum(bool bull){
 CTradeRejectionHistory m1,ht;SMarcoOpposingEntryWait s{};SRejectionEvent out;
 check(CMarcoNearbyIndWait::Arm(s,900,100,2,1));s.nearbyMitigated=1080;s.since=1080;s.waiting=true;s.momentumCount=4;s.momentumTF=3;
 event(m1,bull,1140,1080);event(m1,bull,1260,1080);
 check(!CMarcoNearbyIndWait::Ready(s,m1,ht,3,bull,1320,out)); // two M1 alone cannot bypass HTF gate
 ht.Observe(bull?"BL-CHoCH":"BR-CHoCH",1260,1440,1200,105,105);
 check(!CMarcoNearbyIndWait::Ready(s,m1,ht,3,bull,1440,out));
 event(m1,bull,1500,1440);check(CMarcoNearbyIndWait::Ready(s,m1,ht,3,bull,1560,out));
 check(out.time==1260 && CMarcoOpposingEntryWait::ConfirmationTF(s)==3);
 // A qualifying formation on M1 still needs only two adjacent M1 events,
 // with no extra origin non-overlap test between events on that same TF.
 SMarcoOpposingEntryWait same{};CTradeRejectionHistory h;
 check(CMarcoNearbyIndWait::Arm(same,900,100,2,1));same.nearbyMitigated=1080;same.since=1080;
 same.momentumCount=4;same.momentumTF=1;
 event(h,bull,1140,1000);event(h,bull,1260,1000);
 check(CMarcoNearbyIndWait::Ready(same,h,h,1,bull,1320,out));check(out.time==1140);
 check(CMarcoOpposingEntryWait::EntryBar(same,out)==1260);
 check(CMarcoOpposingEntryWait::EntryAvailable(same,out)==1320);
}
void mitigationGuard(bool bull){
 CTradeRejectionHistory m1;SMarcoOpposingEntryWait s{};SRejectionEvent out;
 check(CMarcoNearbyIndWait::Arm(s,900,100,2,1));s.nearbyMitigated=1080;s.since=1080;s.waiting=true;
 event(m1,bull,1140,1080);event(m1,bull,1260,1080);m1.ObserveIndMitigation(!bull,1120,1140);
 check(!CMarcoNearbyIndWait::Ready(s,m1,m1,1,bull,1320,out));check(s.indGuardActive);
 event(m1,bull,1380,1320);check(CMarcoNearbyIndWait::Ready(s,m1,m1,1,bull,1440,out));
 check(out.time==1140);check(CMarcoOpposingEntryWait::EntryAvailable(s,out)==1440);
 check(CMarcoNearbyIndWait::KeepAfterRemoval(s,true));check(!s.nearbyFailed);
 check(!CMarcoNearbyIndWait::KeepAfterRemoval(s,false));check(s.nearbyFailed);
}

template<class E>void clusters(){
 E e;CMarcoLBEntryClusters book;CLiquidityBlock lb;CLiquidityBlockLogic logic;logic.m_candidates.v.push_back(&lb);
 book.Observe("TEST",3,"setup",1,100,110,600,false,600);
 auto &state=e.m_htf_lbs[0].opposingWait;check(CMarcoNearbyIndWait::Arm(state,900,100,2,1));
 e.m_htf_lbs[0].sourceActive=false;e.m_htf_lbs[0].isMitigated=true;
 e.ObserveEntryClusters(book,960,&logic,0);book.RetireCompleted();check(book.Eligible("TEST",3,"setup",960));
 logic.m_candidates.v.clear();e.ObserveEntryClusters(book,1020,&logic,0);book.RetireCompleted();check(book.Eligible("TEST",3,"setup",1020));
 // The pending exception does not erase actual usage by an overlapping setup.
 book.Observe("TEST",2,"other",1,105,115,1020,false,1000);check(book.Consume("TEST",2,"other",1020));
 string source;datetime used=0;check(book.Blocked("TEST",3,"setup",1020,source,used));check(!book.Consume("TEST",3,"setup",1020));
 // Cancellation releases the hold; no fresh entry from this mitigated source.
 state.nearbyFailed=true;e.ObserveEntryClusters(book,1080,&logic,0);check(!book.Eligible("TEST",3,"setup",1080));
 book.nodes[book.Find("TEST",2,"other",0)].mitigated=true;book.RetireCompleted();
 state.nearbyFailed=false;e.ObserveEntryClusters(book,1140,&logic,0);check(!book.Eligible("TEST",3,"setup",1140)); // never resurrect
 E ordinary;CMarcoLBEntryClusters original;original.Observe("TEST",3,"setup",1,100,110,600,false,600);
 logic.m_candidates.v.push_back(&lb);ordinary.ObserveEntryClusters(original,960,&logic,0);original.RetireCompleted();check(!original.Eligible("TEST",3,"setup",960));
}

int main(){clusters<LiveCluster>();clusters<BacktestCluster>();for(bool bull:{false,true}){history(bull);pair(bull);engine<LiveWait>(bull);engine<BacktestWait>(bull);percentage<LiveWait>(bull);percentage<BacktestWait>(bull);momentum(bull);mitigationGuard(bull);}std::cout<<checks<<" nearby IND wait assertions passed\n";}
""")
with tempfile.TemporaryDirectory(prefix='nearby_ind_wait_') as tmp:
 cpp=Path(tmp)/'test.cpp';exe=Path(tmp)/'test.exe';cpp.write_text('\n'.join(parts),encoding='utf-8')
 subprocess.run([r'C:\MinGW\bin\g++.exe','-std=c++17','-O2',str(cpp),'-o',str(exe)],check=True)
 subprocess.run([str(exe)],check=True)
