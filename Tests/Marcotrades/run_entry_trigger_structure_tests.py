"""Offline checks for trigger-specific, entry-only LB gates."""
from pathlib import Path
import re
import subprocess
import tempfile

ROOT=Path(__file__).resolve().parents[2]
adapter=ROOT/'Tests/Marcotrades/replay_us30_context.py'
env={'__file__':str(adapter)}
exec(compile(adapter.read_text().split("main = r'''",1)[0],str(adapter),'exec'),env)

shared=(ROOT/'Include/Custom/Marcotrades/liquidity_blocks.mqh').read_text(encoding='utf-8-sig')
back=(ROOT/'Include/Custom/Marcotrades/marco_backtest.mqh').read_text(encoding='utf-8-sig')
live=(ROOT/'Include/Custom/Marcotrades/marco_live_auto.mqh').read_text(encoding='utf-8-sig')
def method(text,name):
    start=re.search(r'^\s*(?:void|bool|double|datetime)\s+'+name+r'\(',text,re.M).start()
    opening=text.index('{',start);end=opening+1;depth=1
    while depth:
        depth+=(text[end]=='{')-(text[end]=='}');end+=1
    return text[start:end]

# Raw candidates remain available separately. Prevention and position management
# switch between raw and entry-qualified LB histories through the new input.
assert 'EntryTriggerStructureTime' not in method(shared,'RegisterLiquidityBlock')
for source in (back,live):
    capture=method(source,'CaptureRejectionContext')
    assert 'm_applyEntryPolicyToPreventionExits' in capture
    assert 'entryTriggerTime>0' in capture
    assert 'm_exit_sources' in capture
    assert 'GuardSourceReady(source,inducements,ms,' in capture
    assert 'GuardSourceReady(source,ind,ms,barTime,available,applyEntryPolicyToPreventionExits)' in source
    assert 'entryTriggerTime' not in method(source,'ExtendFromNewLB')
    assert 'EntryPolicyReady(lb,barTime,available)' in source
    opposing=method(source,'FindOpposingOrigin')
    assert 'applyEntryPolicyToPreventionExits' in opposing
    assert 'entryPolicyTimes[policy]' in opposing
    assert source.count('entryTriggerTime') >= 10
assert 'entryTriggerTime' not in method(back,'ApplyStructureExits')
assert 'entryTriggerTime <= 0' in method(back,'FeedM1EntryBar')
assert 'entryTriggerTime <= 0' in method(live,'FeedM1EntryBar')
# The extra sweep gate must precede planning/submission, without altering the
# qualification anchor, touch handling, M1 protection or exit-context policies.
assert 'SetupSweepEntryReady' not in method(back,'CaptureRejectionContext')
assert 'SetupSweepEntryReady' not in method(live,'CaptureRejectionContext')
assert 'SetupSweepEntryReady' not in method(shared,'GuardSourceReady')
for source,owner,clock in ((back,'m_sim.lbLogicHtf','m_sim.run_time[i]'),
                           (live,'lbLogicHtf','entryTick.time')):
    call=source.index(owner+'.SetupSweepEntryReady(isBull,m_htf_lbs[k].triggerType,')
    assert source.index('CMarcoStagedTP::Build(plan',call)>call
    assert clock+'-PeriodSeconds(m_tradeTF)' in source[call:call+240]
    assert source[call:call+240].count('continue;')==1

# IND gate stays at execution, after valid touch and before trade planning.
for source,owner,clock in ((back,'m_sim.lbLogicHtf','m_sim.run_time[i]'),(live,'lbLogicHtf','entryTick.time')):
    call=source.index(owner+'.SetupIndEntryReady(isBull,m_htf_lbs[k].triggerType,')
    assert 'm_htf_lbs[k].causalChochTime' in source[call:call+260]
    assert clock+'-PeriodSeconds(m_tradeTF)' in source[call:call+260]
    assert source.index('CMarcoStagedTP::Build(plan',call)>call
    assert 'SetupIndEntryReady' not in method(source,'CaptureRejectionContext')
    assert 'causalChochTime = src.causalChochTime;' in source
assert 'SetupIndEntryReady' not in method(shared,'GuardSourceReady')
for source in (back,live):
    assert 'm_applySameRuleOnBothTypeOfLBs = false;' in source
    assert 'm_applySameRuleOnBothTypeOfLBs = applySameRuleOnBothTypeOfLBs;' in source
    call=source.index('.SetupIndEntryReady(')
    assert 'm_applySameRuleOnBothTypeOfLBs' in source[call:call+350]
    assert 'm_applySameRuleOnBothTypeOfLBs' not in method(source,'CaptureRejectionContext')
assert 'applyEntryPolicyToPreventionExits,applySameRuleOnBothTypeOfLBs);' in live
for path in ('Experts/Custom EAs/Backtesting/marco_backtest_ea.mq5',
             'Experts/Custom EAs/Marcotrades/marco_live_auto_ea.mq5',
             'Indicators/Custom/Marcotrades/marco_backtest_trades.mq5'):
    program=(ROOT/path).read_text(encoding='utf-8-sig')
    assert re.search(r'input bool\s+InpApplySameRuleOnBothTypeOfLBs = false;',program)
    assert 'InpApplyEntryLBPolicyToPreventionExits, InpApplySameRuleOnBothTypeOfLBs' in program


env['mock']+=r'''
struct MqlDateTime {int year,mon,day,hour,min,sec;};
bool TimeToStruct(datetime t,MqlDateTime &v){time_t n=t;auto a=*gmtime(&n);v={a.tm_year+1900,a.tm_mon+1,a.tm_mday,a.tm_hour,a.tm_min,a.tm_sec};return true;}
datetime StructToTime(MqlDateTime v){std::tm t{};t.tm_year=v.year-1900;t.tm_mon=v.mon-1;t.tm_mday=v.day;return std::mktime(&t);}
'''
main=r'''
int checks=0;
void checked(bool ok,int line){++checks;if(!ok){std::cerr<<"failure at "<<line<<" check "<<checks<<"\n";std::exit(1);}}
#define check(x) checked((x),__LINE__)
void event(CMarketStructure&ms,datetime t,string name){ms.all_event_times.Add(t);ms.all_event_names.Add(name);}
void sweep(CMarketStructure&ms,bool bull,datetime at,datetime confirmed){
 if(bull)ms.RegisterBSLSweep(at,at-10,at,confirmed);
 else ms.RegisterSSLSweep(at,at-10,at,confirmed);
}
CInducementZone* ind(CInducementLogic&logic,bool bull,datetime mitigation,bool valid=true){
 auto z=new CInducementZone();z->isBullish=bull;z->createdTime=10;z->qualifiedTime=50;
 z->id="test-source";z->isInducement=valid;z->structureRejected=false;z->isMitigated=true;z->mitigationTime=mitigation;
 logic.m_zones.Add(z);return z;
}
int main(){
 for(bool bull:{false,true}){
  string one=bull?"BL-CHoCH":"BR-CHoCH",two=bull?"BL-BOS":"BR-BOS";
  string sameSweep=bull?"BSL-Swept":"SSL-Swept";
  string oppositeSweep=bull?"SSL-Swept":"BSL-Swept";
  string opposite=bull?"BR-BOS":"BL-BOS";
  ENUM_LB_TRIGGER indTrigger=bull?LB_TRIGGER_BL_IND:LB_TRIGGER_BR_IND;
  ENUM_LB_TRIGGER sweepTrigger=bull?LB_TRIGGER_BL_BSL:LB_TRIGGER_BR_SSL;
  ENUM_LB_TRIGGER combinedTrigger=bull?LB_TRIGGER_BL_IND_BSL:LB_TRIGGER_BR_IND_SSL;
  CLiquidityBlockLogic lbs;CInducementLogic zones;CMarketStructure ms;
  ind(zones,bull,100);
  check(lbs.EntryTriggerStructureTime(bull,indTrigger,0,&zones,&ms,500)==0);
  event(ms,150,one);check(lbs.EntryTriggerStructureTime(bull,indTrigger,0,&zones,&ms,500)==0);
  event(ms,200,two);check(lbs.EntryTriggerStructureTime(bull,indTrigger,0,&zones,&ms,500)==200);
  check(lbs.EntryTriggerStructureTime(bull,indTrigger,0,&zones,&ms,175)==0); // No future event.

  // An IND-overlap veto cannot erase a structurally qualified guard source.
  // Reported M2 BUY/M1 bearish chain, plus the bullish mirror.
  lbs.RecordExitSource(bull,indTrigger,120,110,120,0,150,150,"test-source",50,100);
  auto guard=(CLiquidityBlock*)lbs.m_exit_sources.At(0);
  check(guard!=NULL && lbs.m_liquidity_blocks.Total()==0);
  check(!lbs.GuardSourceReady(guard,&zones,&ms,150,210,true));
  check(guard->guardQualifiedTime==0);
  check(lbs.GuardSourceReady(guard,&zones,&ms,200,260,true));
  check(guard->guardQualifiedTime==260);
  check(!lbs.GuardSourceReady(guard,&zones,&ms,150,210,true));
  CTradeRejectionHistory history;
  history.Observe(one,150,210,120,115);
  history.Observe(two,200,260,180,105); // Continuation originates outside the LB.
  history.BeginZones();
  history.Zone(guard->id,bull,110,120,120,0,150,260,true);
  history.EndZones(260);
  check(history.OpposingChoch(!bull,280,290,295,300,1,0).action==TRADE_RETIRE_ZONE);
  history.Observe(opposite,275,335,270,105);
  check(history.OpposingChoch(!bull,280,340,345,350,1,0).action==TRADE_ALLOW);
  check(lbs.m_liquidity_blocks.Total()==0); // Guard never becomes an entry setup.
  CInducementLogic newer;ind(newer,bull,300);
  check(lbs.GuardSourceReady(guard,&newer,&ms,300,360,true)); // Keep readiness latched.
  CLiquidityBlock invalidGuard;invalidGuard.isBullish=bull;invalidGuard.triggerType=indTrigger;
  CInducementLogic noInd;
  check(!lbs.GuardSourceReady(&invalidGuard,&noInd,&ms,200,260,true));
  check(lbs.GuardSourceReady(&invalidGuard,&noInd,&ms,200,260,false));
  check(invalidGuard.guardQualifiedTime==0);

  CMarketStructure broken;event(broken,150,one);event(broken,175,opposite);event(broken,200,two);
  check(lbs.EntryTriggerStructureTime(bull,indTrigger,0,&zones,&broken,500)==0);
  event(broken,250,one);check(lbs.EntryTriggerStructureTime(bull,indTrigger,0,&zones,&broken,500)==250);
  event(broken,300,two);check(lbs.EntryTriggerStructureTime(bull,indTrigger,0,&zones,&broken,500)==250);
  // CHoCH or BOS can start the IND pair; a sweep still cannot start it.
  CMarketStructure bosOnly;event(bosOnly,150,two);event(bosOnly,200,two);
  check(lbs.EntryTriggerStructureTime(bull,indTrigger,0,&zones,&bosOnly,500)==200);
  event(bosOnly,250,one);check(lbs.EntryTriggerStructureTime(bull,indTrigger,0,&zones,&bosOnly,500)==200);
  event(bosOnly,300,sameSweep);check(lbs.EntryTriggerStructureTime(bull,indTrigger,0,&zones,&bosOnly,500)==200);
  CMarketStructure staleChoch;event(staleChoch,99,one);event(staleChoch,150,two);event(staleChoch,200,two);
  check(lbs.EntryTriggerStructureTime(bull,indTrigger,0,&zones,&staleChoch,500)==200);
  CMarketStructure sweepFirst;event(sweepFirst,150,sameSweep);event(sweepFirst,200,two);
  check(lbs.EntryTriggerStructureTime(bull,indTrigger,0,&zones,&sweepFirst,500)==0);


  // Every allowed first/second pair: valid IND + matching CHoCH/BOS + adjacent structure.
  for(string first:{one,two})for(string second:{one,two,sameSweep}){
   CMarketStructure pair;event(pair,150,first);event(pair,200,second);
   check(lbs.EntryTriggerStructureTime(bull,indTrigger,0,&zones,&pair,149)==0);
   check(lbs.EntryTriggerStructureTime(bull,indTrigger,0,&zones,&pair,199)==0);
   check(lbs.EntryTriggerStructureTime(bull,indTrigger,0,&zones,&pair,200)==200);
   CLiquidityBlockLogic guards;
   guards.RecordExitSource(bull,indTrigger,120,110,120,0,150,150,"test-source",50,100);
   guards.RefreshExitSources(&pair,200,119,111);
   check(guards.m_exit_sources.Total()==1);
   auto g=(CLiquidityBlock*)guards.m_exit_sources.At(0);
   check(!guards.GuardSourceReady(g,&zones,&pair,199,259,true));
   check(guards.GuardSourceReady(g,&zones,&pair,200,260,true));
   check(g->guardQualifiedTime==260);
   CTradeRejectionHistory h;h.Observe(first,150,210,120,115);
   h.Observe(second,200,260,180,105);
   h.BeginZones();h.Zone(g->id,bull,110,120,120,0,150,260,true);h.EndZones(260);
   check(h.OpposingChoch(!bull,220,230,240,259,1,0).action==TRADE_ALLOW);
   check(h.OpposingChoch(!bull,280,290,295,300,1,0).action==TRADE_RETIRE_ZONE);
   pair.UpdateHistoricalEventName(150,two);guards.RefreshExitSources(&pair,210,119,111);
   check(guards.m_exit_sources.Total()==1); // Same-direction renamed BOS retains the IND source.
   pair.UpdateHistoricalEventName(150,oppositeSweep);guards.RefreshExitSources(&pair,220,119,111);
   check(guards.m_exit_sources.Total()==0); // An opposite sweep still invalidates it.
  }
  // Sweeps retain their existing causal-validation behavior (scope boundary).
  {CLiquidityBlockLogic guard;CMarketStructure cause;event(cause,150,two);
   guard.RecordExitSource(bull,sweepTrigger,120,110,120,0,100,150);
   guard.RefreshExitSources(&cause,200,119,111);check(guard.m_exit_sources.Total()==0);}
  // Actual post-IND registration: BOS must save its cause for both tradable and vetoed sources.
  for(bool veto:{false,true}){
   CLiquidityBlockLogic formed;CInducementLogic origin;CMarketStructure structure;
   ind(origin,bull,100);
   if(veto){auto blocker=ind(origin,bull,0);blocker->id="active-blocker";blocker->createdTime=110;
    blocker->isMitigated=false;blocker->zoneLow=110;blocker->zoneHigh=120;}
   formed.SyncInducementMitigations(&origin);
   structure.trend=bull?1:-1;structure.last_breakout_time=150;structure.ev1_name=two;
   structure.protected_level_time=120;structure.protected_level_price=115;event(structure,150,two);
   std::vector<datetime> times{120,150};std::vector<double> highs{120,119},lows{110,111};
   formed.ProcessPostInducementCHoCH(1,times,highs,lows,&structure,NULL,&origin);
   check((veto?formed.m_exit_sources.Total():formed.m_candidates.Total())==1);
   auto source=(CLiquidityBlock*)(veto?formed.m_exit_sources.At(0):formed.m_candidates.At(0));
   check(source->causalChochTime==150);check(source->triggerType==indTrigger);
   formed.RefreshExitSources(&structure,150,119,111);
   if(veto)check(formed.m_exit_sources.Total()==1);
  }

  // Same-side sweeps count as bullish/bearish structures for an IND trigger.
  CMarketStructure swept;event(swept,150,one);event(swept,175,sameSweep);
  check(lbs.EntryTriggerStructureTime(bull,indTrigger,0,&zones,&swept,500)==175);
  swept.UpdateHistoricalEventName(150,oppositeSweep);
  check(lbs.EntryTriggerStructureTime(bull,indTrigger,0,&zones,&swept,500)==0);

  CMarketStructure duplicate;event(duplicate,150,one);event(duplicate,150,two);
  check(lbs.EntryTriggerStructureTime(bull,indTrigger,0,&zones,&duplicate,500)==0);
  event(duplicate,200,two);check(lbs.EntryTriggerStructureTime(bull,indTrigger,0,&zones,&duplicate,500)==200);

  CInducementLogic invalid;
  auto a=ind(invalid,bull,100,false);event(ms,250,one);event(ms,300,two);
  check(lbs.EntryTriggerStructureTime(bull,indTrigger,0,&invalid,&ms,500)==0);
  a->isInducement=true;a->structureRejected=true;
  check(lbs.EntryTriggerStructureTime(bull,indTrigger,0,&invalid,&ms,500)==0);
  a->structureRejected=false;a->isMitigated=false;
  check(lbs.EntryTriggerStructureTime(bull,indTrigger,0,&invalid,&ms,500)==0);
  a->isMitigated=true;a->qualifiedTime=600;
  check(lbs.EntryTriggerStructureTime(bull,indTrigger,0,&invalid,&ms,500)==0);

  // A newer same-side mitigation starts a fresh entry sequence.
  CInducementLogic latest;ind(latest,bull,100);ind(latest,bull,225);
  check(lbs.EntryTriggerStructureTime(bull,indTrigger,0,&latest,&ms,500)==300);
  CMarketStructure stale;event(stale,150,one);event(stale,200,two);
  check(lbs.EntryTriggerStructureTime(bull,indTrigger,0,&latest,&stale,500)==0);

  // Opposite-side IND cannot arm this entry direction.
  CInducementLogic wrong;ind(wrong,!bull,100);
  check(lbs.EntryTriggerStructureTime(bull,indTrigger,0,&wrong,&ms,500)==0);

  // A verified sweep and its adjacent recognition structure are the pair.
  // Both CHoCH and its valid renamed BOS form qualify without a third event.
  for(string recognition:{one,two}){
   CMarketStructure sweepOk;event(sweepOk,50,two);event(sweepOk,100,sameSweep);event(sweepOk,150,recognition);sweep(sweepOk,bull,100,150);
   check(lbs.EntryTriggerStructureTime(bull,sweepTrigger,100,NULL,&sweepOk,149)==0);
   check(lbs.EntryTriggerStructureTime(bull,sweepTrigger,100,NULL,&sweepOk,150)==150);
   check(lbs.EntryTriggerStructureTime(bull,combinedTrigger,100,NULL,&sweepOk,150)==150);
   CLiquidityBlock sweepGuard;sweepGuard.isBullish=bull;sweepGuard.triggerType=sweepTrigger;sweepGuard.sweepLineTime=100;
   check(!lbs.GuardSourceReady(&sweepGuard,NULL,&sweepOk,149,209,true));
   check(!lbs.GuardSourceReady(&sweepGuard,NULL,&sweepOk,150,210,true));
   check(sweepGuard.guardQualifiedTime==0);
   check(!lbs.GuardSourceReady(&sweepGuard,NULL,&sweepOk,149,209,true));
   event(sweepOk,200,two);
   check(lbs.GuardSourceReady(&sweepGuard,NULL,&sweepOk,200,260,true));
   check(lbs.EntryTriggerStructureTime(bull,sweepTrigger,100,NULL,&sweepOk,200)==150);
  }
  // IND: origin CHoCH OR BOS + two additional adjacent matching structures.
  for(string cause:{one,two})for(string follow:{one,two,sameSweep}){
   CMarketStructure entry;event(entry,150,cause);
   check(!lbs.SetupIndEntryReady(bull,indTrigger,150,&entry,500,true));
   event(entry,175,follow);
   check(lbs.EntryTriggerStructureTime(bull,indTrigger,0,&zones,&entry,500)==175);
   check(!lbs.SetupIndEntryReady(bull,indTrigger,150,&entry,500,true));
   event(entry,175,follow);event(entry,180,"SWING_HIGH");
   check(!lbs.SetupIndEntryReady(bull,indTrigger,150,&entry,500,true));
   event(entry,200,two);
   check(!lbs.SetupIndEntryReady(bull,indTrigger,150,&entry,199,true));
   check(lbs.SetupIndEntryReady(bull,indTrigger,150,&entry,200,true));
   check(!lbs.SetupIndEntryReady(!bull,indTrigger,150,&entry,200,true));
   event(entry,225,opposite);
   check(lbs.SetupIndEntryReady(bull,indTrigger,150,&entry,500,true));
   entry.UpdateHistoricalEventName(150,two); // Valid CHoCH -> BOS rename.
   check(lbs.SetupIndEntryReady(bull,indTrigger,150,&entry,500,true));
   entry.UpdateHistoricalEventName(150,oppositeSweep);
   check(!lbs.SetupIndEntryReady(bull,indTrigger,150,&entry,500,true));
  }
  for(string middle:{opposite,oppositeSweep})for(int interrupt:{1,2}){
   CMarketStructure entry;event(entry,150,one);
   event(entry,175,interrupt==1?middle:two);event(entry,200,interrupt==2?middle:two);
   event(entry,250,two);event(entry,300,two);
   check(!lbs.SetupIndEntryReady(bull,indTrigger,150,&entry,500,true));
  }
  check(!lbs.SetupIndEntryReady(bull,indTrigger,150,NULL,500,true));
  CMarketStructure missing;
  check(!lbs.SetupIndEntryReady(bull,indTrigger,0,&missing,500,true));
  event(missing,175,one);event(missing,200,two);event(missing,250,two);
  check(!lbs.SetupIndEntryReady(bull,indTrigger,150,&missing,500,true)); // Other origin cannot substitute.
  for(auto trigger:{sweepTrigger,combinedTrigger})check(lbs.SetupIndEntryReady(bull,trigger,0,NULL,0,true));
  for(int seconds:{60,120,180,300,900})for(string cause:{one,two}){
   datetime at=seconds*10,first=at+seconds,second=first+seconds;
   CMarketStructure setup,other;event(setup,at,cause);event(setup,first,two);
   event(other,at,cause);event(other,first,two);event(other,second,two);
   check(lbs.SetupIndEntryReady(bull,indTrigger,at,&other,second,true));
   check(!lbs.SetupIndEntryReady(bull,indTrigger,at,&setup,second,true));
   event(setup,second,two);
   check(!lbs.SetupIndEntryReady(bull,indTrigger,at,&setup,second+seconds-1-seconds,true));
   check(lbs.SetupIndEntryReady(bull,indTrigger,at,&setup,second+seconds-seconds,true));
  }
  // The input changes only the extra IND count, for both directions and origin names.
  for(bool sameRule:{false,true})for(string cause:{one,two}){
   CMarketStructure entry;event(entry,150,cause);
   check(!lbs.SetupIndEntryReady(bull,indTrigger,150,&entry,500,sameRule));
   event(entry,175,two);
   check(!lbs.SetupIndEntryReady(bull,indTrigger,150,&entry,174,sameRule));
   check(lbs.SetupIndEntryReady(bull,indTrigger,150,&entry,175,sameRule)==!sameRule);
   check(lbs.SetupIndEntryReady(bull,indTrigger,150,&entry,175)); // Default false.
   event(entry,175,two);event(entry,180,"SWING_HIGH");
   check(lbs.SetupIndEntryReady(bull,indTrigger,150,&entry,199,sameRule)==!sameRule);
   event(entry,200,two);
   check(lbs.SetupIndEntryReady(bull,indTrigger,150,&entry,200,sameRule));
   CMarketStructure interrupted;event(interrupted,150,cause);event(interrupted,175,opposite);event(interrupted,200,two);
   check(!lbs.SetupIndEntryReady(bull,indTrigger,150,&interrupted,500,sameRule));
   entry.UpdateHistoricalEventName(150,oppositeSweep);
   check(!lbs.SetupIndEntryReady(bull,indTrigger,150,&entry,500,sameRule));
   // Combined IND/sweep LBs retain the two-after-sweep gate under either input.
   for(auto trigger:{sweepTrigger,combinedTrigger}){
    CMarketStructure sw;event(sw,100,sameSweep);event(sw,150,one);sweep(sw,bull,100,150);
    check(lbs.SetupIndEntryReady(bull,trigger,150,&sw,500,sameRule));
    check(!lbs.SetupSweepEntryReady(bull,trigger,100,&sw,500));
    event(sw,200,two);
    check(lbs.SetupSweepEntryReady(bull,trigger,100,&sw,200));
   }
  }
  // Entry now needs TWO structures AFTER the sweep; protection still arms
  // on recognition alone. Both pure sweep and merged IND-sweep setups wait.
  for(auto trigger:{sweepTrigger,combinedTrigger})for(string recognition:{one,two}){
   CMarketStructure entry;event(entry,50,two);event(entry,100,sameSweep);
   event(entry,150,recognition);sweep(entry,bull,100,150);
   check(!lbs.SetupSweepEntryReady(bull,trigger,100,&entry,150));
   check(!lbs.SetupSweepEntryReady(bull,trigger,100,&entry,500));
   event(entry,150,two); // Same timestamp cannot count twice.
   check(!lbs.SetupSweepEntryReady(bull,trigger,100,&entry,500));
   event(entry,175,"SWING_HIGH"); // Non-structure annotations do not count.
   check(!lbs.SetupSweepEntryReady(bull,trigger,100,&entry,500));
   event(entry,200,two);
   check(!lbs.SetupSweepEntryReady(bull,trigger,100,&entry,199));
   check(lbs.SetupSweepEntryReady(bull,trigger,100,&entry,200));
   check(lbs.EntryTriggerStructureTime(bull,trigger,100,NULL,&entry,200)==150);
   event(entry,250,opposite); // Later reversal does not undo the completed pair.
   check(lbs.SetupSweepEntryReady(bull,trigger,100,&entry,300));
   check(!lbs.SetupSweepEntryReady(!bull,trigger,100,&entry,300));
   entry.UpdateHistoricalEventName(100,opposite); // Source relabelled away.
   check(!lbs.SetupSweepEntryReady(bull,trigger,100,&entry,300));
  }
  for(string middle:{opposite,oppositeSweep}){
   CMarketStructure interrupted;event(interrupted,100,sameSweep);sweep(interrupted,bull,100,150);
   event(interrupted,150,one);event(interrupted,175,middle);event(interrupted,200,two);event(interrupted,250,two);
   check(!lbs.SetupSweepEntryReady(bull,sweepTrigger,100,&interrupted,500));
  }
  check(lbs.SetupSweepEntryReady(bull,indTrigger,0,NULL,0)); // Pure IND path unchanged.
  check(!lbs.SetupSweepEntryReady(bull,sweepTrigger,100,NULL,500));
  // Setup TF alone supplies the evidence. Permit only once candle two closes,
  // including M1, M2, M3 and larger setup TFs. Replay/live pass now - TF seconds.
  for(int seconds:{60,120,180,300,900})for(string recognition:{one,two}){
   datetime at=seconds*10,first=at+seconds,second=first+seconds;
   CMarketStructure setup,other;event(setup,at,sameSweep);event(setup,first,recognition);sweep(setup,bull,at,first);
   event(other,at,sameSweep);event(other,first,recognition);event(other,second,two);sweep(other,bull,at,first);
   check(lbs.SetupSweepEntryReady(bull,sweepTrigger,at,&other,second));
   check(!lbs.SetupSweepEntryReady(bull,sweepTrigger,at,&setup,second));
   event(setup,second,two);
   check(!lbs.SetupSweepEntryReady(bull,sweepTrigger,at,&setup,second+seconds-1-seconds));
   check(lbs.SetupSweepEntryReady(bull,sweepTrigger,at,&setup,second+seconds-seconds));
  }
  // Never skip an intervening opposing structure to find a later matching one.
  CMarketStructure sweepBad;event(sweepBad,100,sameSweep);event(sweepBad,125,opposite);event(sweepBad,150,one);sweep(sweepBad,bull,100,150);
  event(sweepBad,200,two);
  check(lbs.EntryTriggerStructureTime(bull,sweepTrigger,100,NULL,&sweepBad,500)==0);
  CMarketStructure sweepMissing;event(sweepMissing,100,oppositeSweep);event(sweepMissing,150,one);
  check(lbs.EntryTriggerStructureTime(bull,sweepTrigger,100,NULL,&sweepMissing,500)==0);
  CMarketStructure unregistered;event(unregistered,100,sameSweep);event(unregistered,150,one);
  check(lbs.EntryTriggerStructureTime(bull,sweepTrigger,100,NULL,&unregistered,500)==0);
  sweep(unregistered,bull,100,600);
  check(lbs.EntryTriggerStructureTime(bull,sweepTrigger,100,NULL,&unregistered,500)==0);
  // A later invalidation must remove the registry link, without hindsight at recognition.
  CMarketStructure renamed;renamed.Init(false,false,1);
  renamed.AddEvent(50,two,40,50,100);renamed.ProcessRenamingRules();
  renamed.AddEvent(100,bull?"BR-CHoCH":"BL-CHoCH",90,100,100);renamed.ProcessRenamingRules();
  renamed.AddEvent(150,one,140,150,100);renamed.ProcessRenamingRules();
  check(renamed.GetSweepConfirmingChochTime(100,!bull)==150);
  check(lbs.EntryTriggerStructureTime(bull,sweepTrigger,100,NULL,&renamed,150)==150);
  renamed.AddEvent(200,bull?"BR-CHoCH":"BL-CHoCH",190,200,100);renamed.ProcessRenamingRules();
  check(renamed.GetSweepConfirmingChochTime(100,!bull)==0);
  check(lbs.EntryTriggerStructureTime(bull,sweepTrigger,100,NULL,&renamed,200)==0);

  // Production M1 policy plus production full-exit evaluation, in both directions.
  for(bool strict:{false,true}){
   CMarcoM1LBContext ctx;
   ctx.Init(true,true,2,1,true,true,5,false,true,true,true,false,false,.001,strict);
   ctx.ms->AddEvent(50,two,40,50,100);ctx.ms->ProcessRenamingRules();
   ctx.ms->AddEvent(100,bull?"BR-CHoCH":"BL-CHoCH",90,100,100);ctx.ms->ProcessRenamingRules();
   ctx.ms->AddEvent(150,one,140,150,100);ctx.ms->ProcessRenamingRules();
   auto lb=new CLiquidityBlock();lb->id="sweep-exit";lb->isBullish=bull;lb->triggerType=sweepTrigger;
   lb->createdTime=120;lb->sweepLineTime=100;lb->causalChochTime=150;
   lb->zoneLow=bull?101:98;lb->zoneHigh=bull?102:99;
   ctx.lbs->m_candidates.Add(lb);
   SMarcoTPPlan plan{};plan.direction=bull?-1:1;plan.entry=100;plan.initialSL=bull?110:90;plan.remaining=1;
   ctx.rejectionHistory.Observe(one,150,160,120,bull?101:99,bull?103:97);
   auto capture=[&](datetime cutoff,datetime available){
    ctx.rejectionHistory.BeginZones();
    if(ctx.EntryPolicyReady(lb,cutoff,available))
     ctx.rejectionHistory.Zone(lb->id,bull,lb->zoneLow,lb->zoneHigh,120,0,150,available);
    ctx.rejectionHistory.EndZones(available);
   };
   capture(150,160);
   check(CMarcoStructureExit::Evaluate(ctx.rejectionHistory,plan,140,160,1).action==(strict?0:2));
   check(ctx.EntryPolicyReady(lb,150,160)==!strict);
   ctx.ms->AddEvent(200,two,190,200,100);ctx.ms->ProcessRenamingRules();
   capture(200,210);
   check(ctx.EntryPolicyReady(lb,200,210));
   check(CMarcoStructureExit::Evaluate(ctx.rejectionHistory,plan,140,210,1).action==2);
  }
 }
 std::cout<<checks<<" entry-trigger structure assertions passed\n";
}
'''
out=Path(tempfile.mkdtemp(prefix='marco_entry_qualification_tests_'))
cpp,exe=out/'entry_trigger_structure.cpp',out/'entry_trigger_structure.exe'
cpp.write_text(env['mock']+env['source']+main,encoding='utf-8')
result=subprocess.run([r'C:\MinGW\bin\g++.exe','-std=c++17','-O2','-fmax-errors=5',str(cpp),'-o',str(exe)],capture_output=True,text=True)
if result.returncode:raise SystemExit(result.stderr)
result=subprocess.run([str(exe)],capture_output=True,text=True)
(out/'entry_trigger_structure_results.txt').write_text(result.stdout+result.stderr,encoding='utf-8')
print(result.stdout,end='')
if result.returncode:raise SystemExit(result.stderr or str(result.returncode))

# Regression proof: CHoCH-only qualification must reject the new BOS-start cases.
broken=env['source'].replace('waitingForAdjacent = (name == requiredChoch || name == requiredBos);',
                             'waitingForAdjacent = (name == requiredChoch);')
assert broken!=env['source']
cpp.write_text(env['mock']+broken+main,encoding='utf-8')
result=subprocess.run([r'C:\MinGW\bin\g++.exe','-std=c++17','-O2','-fmax-errors=5',str(cpp),'-o',str(exe)],capture_output=True,text=True)
if result.returncode:raise SystemExit(result.stderr)
result=subprocess.run([str(exe)],capture_output=True,text=True)
assert result.returncode!=0 and 'failure at' in result.stderr
print('PASS: restoring CHoCH-only qualification fails the BOS regression')

# The new cases must fail if sweep recognition alone is allowed to enter again.
original='return (second>0 && secondDirection==(isBullish ? 1 : -1));'
broken=env['source'].replace(original,'return first>0;')
assert broken!=env['source']
cpp.write_text(env['mock']+broken+main,encoding='utf-8')
result=subprocess.run([r'C:\MinGW\bin\g++.exe','-std=c++17','-O2','-fmax-errors=5',str(cpp),'-o',str(exe)],capture_output=True,text=True)
if result.returncode:raise SystemExit(result.stderr)
result=subprocess.run([str(exe)],capture_output=True,text=True)
assert result.returncode!=0 and 'failure at' in result.stderr
print('PASS: allowing one post-sweep structure fails the entry regression')

# Reverting to a single extra IND structure must fail the new entry cases.
broken=env['source'].replace('int requiredAdditional=(applySameRuleOnBothTypeOfLBs ? 2 : 1);','int requiredAdditional=1;')
assert broken!=env['source']
cpp.write_text(env['mock']+broken+main,encoding='utf-8')
result=subprocess.run([r'C:\MinGW\bin\g++.exe','-std=c++17','-O2','-fmax-errors=5',str(cpp),'-o',str(exe)],capture_output=True,text=True)
if result.returncode:raise SystemExit(result.stderr)
result=subprocess.run([str(exe)],capture_output=True,text=True)
assert result.returncode!=0 and 'failure at' in result.stderr
print('PASS: allowing only one additional IND structure fails the entry regression')
