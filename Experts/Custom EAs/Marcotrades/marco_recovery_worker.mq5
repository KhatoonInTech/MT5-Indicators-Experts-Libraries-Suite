#property strict
#property version "1.03"
#property description "Non-trading missed-entry reconstruction. Attach once to a separate chart."
#define MARCO_RECOVERY_WORKER
#include <Custom\Marcotrades\recovery_history.mqh>
#include <Custom\Marcotrades\ind_distance_engine.mqh>
#include <Custom\Marcotrades\marco_backtest.mqh>
#include <Custom\Marcotrades\recovery_config.mqh>
#include <Custom\Marcotrades\recovery_wire.mqh>
input long InpLiveChartID=0; // 0: discover the single active live EA; otherwise its chart ID
SMarcoRecoveryConfig worker_cfg;
CMarcoBacktestInstance *worker_items[];
SMarcoSimulationConfig worker_simConfig;
string worker_symbols[];
string worker_published[];
int worker_first[],worker_ends[];
datetime worker_refreshed[],worker_covered[];
SMarcoRecoveryRow worker_records[];
SMarcoTPPlan worker_tickPlans[];
datetime worker_planCoverage[];
long worker_parent=0,worker_stamp=0;
int worker_cursor=0;
int worker_lease=INVALID_HANDLE;
bool worker_loaded=false;

void ReleaseWorker()
  {
   for(int i=0;i<ArraySize(worker_items);i++)if(CheckPointer(worker_items[i])==POINTER_DYNAMIC)delete worker_items[i];
   ArrayResize(worker_items,0);ArrayResize(worker_records,0);ArrayResize(worker_tickPlans,0);ArrayResize(worker_planCoverage,0);
   g_marcoCalculations.Clear();CMarcoBacktestInstance::ResetGlobalTrades();
   if(worker_lease!=INVALID_HANDLE){FileClose(worker_lease);worker_lease=INVALID_HANDLE;}
   worker_loaded=false;worker_parent=0;worker_stamp=0;
  }
bool ParentPresent(long id)
  {
   for(long c=ChartFirst();c>=0;c=ChartNext(c))if(c==id)return true;
   return false;
  }
bool Discover()
  {
   long found=0;int matches=0;
   for(int i=0;i<GlobalVariablesTotal();i++){
    string name=GlobalVariableName(i);if(StringFind(name,"MRR.job.")!=0)continue;
    long id=StringToInteger(StringSubstr(name,8));
    if(id<=0 || (InpLiveChartID!=0 && id!=InpLiveChartID) || !ParentPresent(id))continue;
    if(!GlobalVariableCheck("MRR.hb."+(string)id) || TimeLocal()-(datetime)GlobalVariableGet("MRR.hb."+(string)id)>30)continue;
    found=id;matches++;
   }
   if(matches!=1){Comment("Recovery helper: waiting for one live EA. For multiple live EAs, set InpLiveChartID.");return false;}
   long version=(long)GlobalVariableGet("MRR.job."+(string)found);
   string token=(string)found+"_"+(string)version;
   if(!CMarcoRecoveryConfig::Load(CMarcoRecoveryWire::Base(token)+".job",worker_cfg))return false;
   if(worker_cfg.parent!=found || worker_cfg.token!=token)return false;
   // Hold an exclusive OS file handle. Chart IDs are 64-bit and cannot safely
   // be stored as floating-point terminal global-variable values.
   worker_lease=FileOpen(CMarcoRecoveryWire::Base(token)+".worker.lock",FILE_READ|FILE_WRITE|FILE_BIN);
   if(worker_lease==INVALID_HANDLE)return false;
   worker_parent=found;worker_stamp=version;
   CMarketStructure::ConfigureConfirmation((ENUM_MS_CONFIRMATION_MODE)worker_cfg.InpMSConfirmationMode);
   CLiquidityBlockLogic::ConfigureRegistration(worker_cfg.InpApplySameRuleOnBothTypeOfLBs);
   CMarcoLBStack::Configure(worker_cfg.InpWaitForOutermostLBTouch);
   if(!CMarcoIndDistances::Configure((ENUM_MARCO_IND_DISTANCE_MODE)worker_cfg.InpProximityMode,
                                    worker_cfg.InpProximityPercent,worker_cfg.InpProximityPips,
                                    (ENUM_MARCO_IND_DISTANCE_MODE)worker_cfg.InpClusterToleranceMode,
                                    worker_cfg.InpClusterTolerancePercent,worker_cfg.InpClusterTolerancePips) ||
      !CMarcoRiskCapital::Configure((ENUM_MARCO_RISK_CAPITAL)worker_cfg.InpRiskCapital) ||
      !CMarcoSymbolUnits::Configure(worker_cfg.InpPipSizeOverrides) ||
      !CMarcoSLBuffer::Configure((ENUM_MARCO_SL_BUFFER_MODE)worker_cfg.InpSLBufferMode,worker_cfg.InpSLBufferPercent) ||
      !CMarcoTPVicinity::Configure((ENUM_MARCO_TP_VICINITY_MODE)worker_cfg.InpTPVicinityMode,worker_cfg.InpTPVicinityPercent,worker_cfg.InpTPVicinityPips)){
       ReleaseWorker();return false;
   }
   CMarcoIndEntryFilter::Configure((ENUM_MARCO_IND_ENTRY_FILTER)worker_cfg.InpM1IndEntryFilter);
   CMarcoOpposingLBEntryFilter::Configure((ENUM_MARCO_OPPOSING_LB_ENTRY_FILTER)worker_cfg.InpOpposingLBEntryFilter);
   CMarcoPivotEntry::Configure((ENUM_MARCO_ENTRY_TIMING)worker_cfg.InpEntryTiming);
   CMarcoLBTFPreference::Configure(worker_cfg.InpPreferLowerTFLB);
   int groups=StringSplit(worker_cfg.symbols,',',worker_symbols),count=ArraySize(worker_cfg.timeframes);
   if(groups<1){ReleaseWorker();return false;}
   ArrayResize(worker_first,groups);ArrayResize(worker_ends,groups);ArrayResize(worker_refreshed,groups);ArrayResize(worker_covered,groups);
   ArrayResize(worker_published,groups);for(int g=0;g<groups;g++)worker_published[g]="";
   ArrayInitialize(worker_refreshed,0);ArrayInitialize(worker_covered,0);ArrayResize(worker_items,groups*count);
   for(int j=0;j<ArraySize(worker_items);j++)worker_items[j]=NULL;
   datetime day=worker_cfg.started-worker_cfg.started%86400;
   datetime start=(datetime)((long)day+3600*StringToInteger(StringSubstr(worker_cfg.InpStartTime,0,2))+
                          60*StringToInteger(StringSubstr(worker_cfg.InpStartTime,3,2)));
   for(int g=0;g<groups;g++){
    worker_first[g]=g*count;worker_ends[g]=(g+1)*count;SymbolSelect(worker_symbols[g],true);
    for(int j=worker_first[g];j<worker_ends[g];j++){
     worker_items[j]=new CMarcoBacktestInstance();
     worker_items[j].Init(worker_symbols[g],(ENUM_TIMEFRAMES)worker_cfg.timeframes[j-worker_first[g]],PERIOD_M1,worker_cfg.capital,worker_cfg.InpMaxRiskPercent,
       worker_cfg.InpSLBufferPips,worker_cfg.InpDepth,worker_cfg.InpDeviation,start,TimeCurrent(),worker_cfg.InpRequireZZConfirmation,worker_cfg.InpRiskyMode,
       worker_cfg.InpUseFallbackTP,worker_cfg.InpFallbackRR,worker_cfg.InpPriceDiff,worker_cfg.InpBlockLessRR,(ENUM_TP_PRIORITY)worker_cfg.InpTPPriority1,
       worker_cfg.InpAllowOverlappingTrades,(ENUM_SL_LOCATION)worker_cfg.InpSLlocation,worker_cfg.InpAdjustTPForSpread,worker_cfg.InpEnableVicinityExit,
       worker_cfg.InpTPVicinityPips,(ENUM_MARCO_ENTRY_TF)worker_cfg.InpEntryTF,(ENUM_TIMEFRAMES)worker_cfg.InpTPVicinityTF,
       worker_cfg.InpApplyEntryLBPolicyToPreventionExits,worker_cfg.InpApplySameRuleOnBothTypeOfLBs);
     CMarcoBacktestInstance::RegisterReplayOwner(worker_items[j]);
    }
   }
   worker_simConfig.sweeps=worker_cfg.InpTrackSweepsAnywhere;worker_simConfig.postInd=worker_cfg.InpTrackPostInducementCHoCH;
   worker_simConfig.touches=worker_cfg.InpMinTouches;worker_simConfig.proximity=worker_cfg.InpProximityPips;
   worker_simConfig.strictOrigin=worker_cfg.InpStrictOriginPivots;worker_simConfig.merge=worker_cfg.InpMergeClusteredZones;
   worker_simConfig.tolerance=worker_cfg.InpClusterTolerancePips;worker_simConfig.expand=worker_cfg.InpMergeExpandBounds;
   worker_simConfig.ds=worker_cfg.InpCheckDemandSupply;worker_simConfig.ob=worker_cfg.InpCheckOrderBlocks;worker_simConfig.sp=worker_cfg.InpCheckSwingPOIs;
   worker_simConfig.fz=worker_cfg.InpCheckFlipZones;worker_simConfig.bb=worker_cfg.InpCheckBreakers;
   worker_loaded=true;worker_cursor=0;return true;
  }

bool Advance(int group,ulong deadline)
  {
   datetime now=TimeCurrent(),bar=iTime(worker_symbols[group],PERIOD_M1,0);
   if(bar<=0)return false;
   for(int i=worker_first[group];i<worker_ends[group];i++){
    if(worker_items[i].m_sim==NULL){
     worker_items[i].m_endWindow=now;
     if(now<=worker_items[i].m_startWindow || !worker_items[i].HistoryReady())return false;
     if(!CMarcoSimulationBatch::Run(worker_items[i],worker_simConfig,0,true)){ReleaseWorker();return false;}
    }
   }
   if(worker_refreshed[group]!=bar){
    for(int i=worker_first[group];i<worker_ends[group];i++)if(!worker_items[i].RecoveryExtend(now))return false;
    worker_refreshed[group]=bar;
   }
   while(GetTickCount64()<deadline){
    datetime next=0;
    for(int i=worker_first[group];i<worker_ends[group];i++){
     CMarcoSimulationState *s=worker_items[i].m_sim;
     if(s.nextBar<s.run_copy && (next==0 || s.run_time[s.nextBar]<next))next=s.run_time[s.nextBar];
    }
    if(next==0 || next>bar){worker_covered[group]=bar;return true;}
    for(int i=worker_first[group];i<worker_ends[group];i++)
     if(worker_items[i].m_sim.nextBar<worker_items[i].m_sim.run_copy && worker_items[i].m_sim.run_time[worker_items[i].m_sim.nextBar]==next)
      if(!CMarcoSimulationBatch::Run(worker_items[i],worker_simConfig,next,false,true))return false;
    // All TF exits/context have now seen the same closed candles.
    // Intrabar edge fills require the completed entry candle, as in bar replay.
    // Hold its prepared context; do not read a future candle or re-warm history.
    if(CMarcoPivotEntry::Enabled()){
     bool forming=false;
     for(int i=worker_first[group];i<worker_ends[group];i++)
      if(worker_items[i].m_sim.nextBar<worker_items[i].m_sim.run_copy &&
         worker_items[i].m_sim.run_time[worker_items[i].m_sim.nextBar]==next &&
         next+PeriodSeconds(worker_items[i].EntryFrame())>now) forming=true;
     if(forming){worker_covered[group]=bar;return true;}
    }
    CMarcoBacktestInstance::s_clusters.RetireCompleted();
    for(int i=worker_first[group];i<worker_ends[group];i++)worker_items[i].RegisterPreparedClusters(next);
    for(int i=worker_first[group];i<worker_ends[group];i++)worker_items[i].RegisterPreparedTFPreferences(next);
    for(int i=worker_first[group];i<worker_ends[group];i++)
     if(worker_items[i].m_sim.nextBar<worker_items[i].m_sim.run_copy && worker_items[i].m_sim.run_time[worker_items[i].m_sim.nextBar]==next)
      if(!CMarcoSimulationBatch::Run(worker_items[i],worker_simConfig,next))return false;
    worker_covered[group]=next;
   }
   return false;
  }
int RecordIndex(string symbol,int tf,string id)
  {
   for(int i=0;i<ArraySize(worker_records);i++)if(worker_records[i].symbol==symbol && worker_records[i].tf==tf && worker_records[i].state.setupId==id)return i;
   return -1;
  }
void Collect(int group)
  {
   for(int i=worker_first[group];i<worker_ends[group];i++)for(int t=0;t<ArraySize(worker_items[i].m_trades);t++){
    SSimulatedTrade trade=worker_items[i].m_trades[t];int n=RecordIndex(trade.symbol,(int)worker_items[i].m_tradeTF,trade.recoveryLB);
    if(n<0){
     long original=(long)trade.openTime*1000;
     bool entryVerified=true;
     if(trade.edgeIntrabar){
      MqlTick entryTicks[];ResetLastError();
      int copied=CopyTicksRange(trade.symbol,entryTicks,COPY_TICKS_ALL,(ulong)original,(ulong)(original+(long)PeriodSeconds(worker_items[i].EntryFrame())*1000-1));
      bool available=copied>0 && GetLastError()==0;
      bool crossed=false;
      for(int q=0;available && q<copied;q++)if(CMarcoPivotEntry::Passed(trade.direction==1,entryTicks[q].bid,trade.edgeBid))
        {original=entryTicks[q].time_msc;crossed=true;break;}
      entryVerified=crossed;
     }
     n=ArraySize(worker_records);ArrayResize(worker_records,n+1);ZeroMemory(worker_records[n]);
     ArrayResize(worker_tickPlans,n+1);ArrayResize(worker_planCoverage,n+1);worker_planCoverage[n]=0;
     worker_records[n].symbol=trade.symbol;worker_records[n].tf=(int)worker_items[i].m_tradeTF;
     worker_records[n].state.setupId=trade.recoveryLB;worker_records[n].state.direction=trade.direction;
     worker_records[n].state.entryMsc=original;worker_records[n].state.entryPrice=trade.openPrice;
     // Retain the identity even when an intrabar fill cannot be verified. Its
     // incomplete history must block a later signal from looking like a fresh LB.
     worker_records[n].state.retired=!entryVerified;
     // observedMsc=0 means the tick-history prefix has not been reconstructed yet.
    }
    if(worker_planCoverage[n]!=worker_covered[group]){
     worker_tickPlans[n]=trade.tpPlan;worker_planCoverage[n]=worker_covered[group];
    }
    worker_records[n].coverage=worker_covered[group];worker_records[n].stop=CMarcoStagedTP::Stop(worker_tickPlans[n]);
    worker_records[n].finalTP=CMarcoStagedTP::Farthest(trade.tpPlan);
    if(!trade.isOpen || trade.tpPlan.remaining<=0)worker_records[n].state.virtualClosed=true;
   }
  }
void Ticks(int group,ulong deadline)
  {
   MqlTick latest;if(!SymbolInfoTick(worker_symbols[group],latest) || latest.time_msc<=0)return;
   for(int i=0;i<ArraySize(worker_records) && GetTickCount64()<deadline;i++){
    if(worker_records[i].symbol!=worker_symbols[group])continue;
    SMarcoMissedEntry s=worker_records[i].state;
    if(s.virtualClosed || s.retired)continue;
    if(s.observedMsc==0){
     // Seed from the last quote at/before entry, never a future quote.
     MqlTick prefix[];ResetLastError();
     int count=CopyTicksRange(worker_symbols[group],prefix,COPY_TICKS_ALL,(ulong)(s.entryMsc-60000),(ulong)s.entryMsc);
     if(count<=0 || GetLastError()!=0 || !CMarcoMissedEntryRecovery::QuoteValid(prefix[count-1].bid,prefix[count-1].ask))continue;
     s.observedMsc=s.entryMsc;s.lastBid=prefix[count-1].bid;s.lastAsk=prefix[count-1].ask;s.completeHistory=true;
    }
    while(s.observedMsc<latest.time_msc && GetTickCount64()<deadline){
    long from=s.observedMsc+1;
    long through=(long)MathMin((double)latest.time_msc,(double)(from+60000));
    MqlTick ticks[];ResetLastError();int n=CopyTicksRange(worker_symbols[group],ticks,COPY_TICKS_ALL,(ulong)from,(ulong)through);
    if(n<0 || GetLastError()!=0)break; // Partial/unsynchronized reads never certify coverage.
    for(int q=0;q<n;q++){
     if(!CMarcoMissedEntryRecovery::Observe(s,ticks[q].time_msc,ticks[q].bid,ticks[q].ask))break;
     // The replay supplies the stop valid at its coverage boundary. Never apply
     // today's moved stop retrospectively to the older tick prefix.
     if(ticks[q].time_msc>=(long)worker_records[i].coverage*1000){
      double price=s.direction==1?ticks[q].bid:ticks[q].ask;
      double lastExit=0;
      // Reuse the staged-exit policy on each actual quote in the forming bar.
      // This includes partial TP -> breakeven -> full close before bar close.
      CMarcoStagedTP::Bar(worker_tickPlans[i],ticks[q].time,price,price,price,price,false,0,false,0,lastExit);
      worker_records[i].stop=CMarcoStagedTP::Stop(worker_tickPlans[i]);
      if(worker_tickPlans[i].remaining<=1e-9)s.virtualClosed=true;
     }
    }
    if(s.completeHistory)CMarcoMissedEntryRecovery::Observe(s,through,s.lastBid,s.lastAsk);
    if(!s.completeHistory || s.virtualClosed)break;
    }
    worker_records[i].state=s;
   }
  }
void Publish(int group)
  {
   if(worker_covered[group]<=0)return;SMarcoRecoveryRow rows[];
   string revision=(string)worker_covered[group];
   for(int i=0;i<ArraySize(worker_records);i++)if(worker_records[i].symbol==worker_symbols[group]){
    int n=ArraySize(rows);ArrayResize(rows,n+1);rows[n]=worker_records[i];
    // Unfinished history remains non-actionable, but its original identity is useful.
    if(rows[n].state.observedMsc==0){rows[n].state.observedMsc=rows[n].state.entryMsc;rows[n].state.completeHistory=false;}
    revision+="|"+rows[n].state.setupId+":"+(string)rows[n].tf+":"+(string)rows[n].state.observedMsc+":"+
       (string)rows[n].state.completeHistory+":"+(string)rows[n].state.virtualClosed+":"+
       DoubleToString(rows[n].state.lastBid,16)+":"+DoubleToString(rows[n].state.lastAsk,16);
   }
   if(revision==worker_published[group])return;
   if(CMarcoRecoveryWire::Save(worker_cfg.token,group,worker_symbols[group],worker_covered[group],rows)){
    worker_published[group]=revision;EventChartCustom(worker_parent,MARCO_RECOVERY_EVENT,group,0,worker_cfg.token);
   }
  }
int OnInit(){return EventSetMillisecondTimer(100)?INIT_SUCCEEDED:INIT_FAILED;}
void OnDeinit(const int reason){EventKillTimer();ReleaseWorker();Comment("");}
void OnTimer()
  {
   if(worker_loaded && (!ParentPresent(worker_parent) || !GlobalVariableCheck("MRR.job."+(string)worker_parent) ||
      (long)GlobalVariableGet("MRR.job."+(string)worker_parent)!=worker_stamp ||
      TimeLocal()-(datetime)GlobalVariableGet("MRR.hb."+(string)worker_parent)>30 ||
      worker_cfg.account!=AccountInfoInteger(ACCOUNT_LOGIN) || worker_cfg.server!=AccountInfoString(ACCOUNT_SERVER)))ReleaseWorker();
   if(!worker_loaded && !Discover())return;
   g_marcoCalculations.BeginCycle();ulong deadline=GetTickCount64()+50;
   int group=worker_cursor++;if(worker_cursor>=ArraySize(worker_symbols))worker_cursor=0;
   if(Advance(group,deadline)){Collect(group);Ticks(group,GetTickCount64()+25);Publish(group);}
   if(!worker_loaded)return;
   Comment("Recovery helper (NO TRADING) | ",worker_symbols[group]," | replay through ",TimeToString(worker_covered[group],TIME_DATE|TIME_SECONDS),
           "\nLive chart: ",worker_parent," | original trades: ",ArraySize(worker_records));
  }
