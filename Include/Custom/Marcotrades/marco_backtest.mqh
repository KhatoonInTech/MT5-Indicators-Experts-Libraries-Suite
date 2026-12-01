//+------------------------------------------------------------------+
//|                                  marco_backtest.mqh              |
//|                 SMC Dual-Timeframe LB & Inducement Backtester    |
//|                 Strict Wave-Touch Audit & HTF ZigZag Pivot Entry |
//|                 With Opposing Leg Filter & Dynamic TP Priorities |
//|                 With 50% TP Overlap Progress & Pure Exit SL Mode |
//|                 With Spread-Inclusive TP & Vicinity Rejection    |
//+------------------------------------------------------------------+
#property copyright "Marcotrades SMC Architecture"
#property version   "2.10"

#ifndef MARCO_BACKTEST_MQH
#define MARCO_BACKTEST_MQH

#include <Custom\Marcotrades\history_context.mqh>
#include <Custom\Marcotrades\calculation_pool.mqh>
#include <Custom\Marcotrades\lb_entry_clusters.mqh>
#include <Custom\Marcotrades\risk_capital.mqh>
#include <Custom\Marcotrades\trade_rejection.mqh>
#include <Custom\Marcotrades\m1_ind_entry.mqh>
#include <Custom\Marcotrades\opposing_lb_entry.mqh>
#include <Custom\Marcotrades\pivot_entry.mqh>
#include <Custom\Marcotrades\lb_tf_preference.mqh>
#include <Custom\Marcotrades\broker_execution.mqh>
#include <Custom\Marcotrades\structure_exit.mqh>
#include <Custom\Marcotrades\opposing_sequence.mqh>
#include <Custom\Marcotrades\opposing_entry_wait.mqh>
#include <Custom\Marcotrades\nearby_ind_wait.mqh>
#include <Custom\Marcotrades\lb_stack.mqh>
#include <Custom\Marcotrades\raw_exit_context.mqh>
#include <Custom\Marcotrades\momentum_context.mqh>
#include <Custom\Marcotrades\lb_extension.mqh>
#include <Custom\Marcotrades\symbol_units.mqh>
#include <Custom\Marcotrades\sl_buffer.mqh>
#include <Custom\Marcotrades\tp_vicinity.mqh>
#include <Custom\Marcotrades\staged_tp.mqh>
#include <Custom\Marcotrades\liquidity_blocks.mqh>
#include <Custom\Marcotrades\Inducements.mqh>
#include <Custom\ZigZag\ZigZag.mqh>
#include <Custom\ZigZag\market_structure.mqh>
#include <Custom\ZigZag\demand_supply.mqh>
#include <Custom\ZigZag\swing_pois.mqh>
#include <Custom\ZigZag\order_blocks.mqh>
#include <Custom\ZigZag\flipzone.mqh>
#include <Custom\ZigZag\breaker_blocks.mqh>

// Independent M1 structure context; TP timeframe must not select the entry filter's zones.
#ifndef MARCO_M1_LB_CONTEXT_DEF
#define MARCO_M1_LB_CONTEXT_DEF
class CMarcoM1LBContext
  {
private:
   CMarketStructure* ms;
   CDemandSupplyLogic* ds;
   CSwingPOILogic* sp;
   COrderBlockLogic* ob;
   CFlipZoneLogic* fz;
   CBreakerBlockLogic* bb;
   CInducementLogic* ind;
   CLiquidityBlockLogic* lbs;
   datetime times[];
   double opens[], highs[], lows[], closes[];
   string knownIds[];
   datetime availableTimes[];
   string entryPolicyIds[];
   datetime entryPolicyTimes[];
   bool applyEntryPolicyToPreventionExits;
   ENUM_TIMEFRAMES frame;

   int KnownIndex(string id)
     {
      for(int i = 0; i < ArraySize(knownIds); i++)
         if(knownIds[i] == id)
            return i;
      return -1;
     }

   int EntryPolicyIndex(string id)
     {
      for(int i = 0; i < ArraySize(entryPolicyIds); i++)
         if(entryPolicyIds[i] == id)
            return i;
      return -1;
     }

   bool EntryPolicyReady(CLiquidityBlock* lb, datetime cutoff, datetime available)
     {
      if(!applyEntryPolicyToPreventionExits)
         return true;
      int index=EntryPolicyIndex(lb.id);
      if(index<0)
        {
         index=ArraySize(entryPolicyIds);
         ArrayResize(entryPolicyIds,index+1);
         ArrayResize(entryPolicyTimes,index+1);
         entryPolicyIds[index]=lb.id;
         entryPolicyTimes[index]=0;
        }
      if(entryPolicyTimes[index]<=0)
        {
         datetime structureTime=lbs.QualificationTime(lb,ms,cutoff);
         if(structureTime>0)
            entryPolicyTimes[index]=available;
        }
      return entryPolicyTimes[index]>0 && entryPolicyTimes[index]<=available;
     }

public:
   CTradeRejectionHistory rejectionHistory;
   CTradeRejectionHistory rawExitHistory;
   CMarcoIndEntryFilter indEntry;
   CMarcoOpposingLBEntryFilter opposingLBEntry;
   CMarcoM1LBContext()
     {
      frame=PERIOD_M1;
      ms = new CMarketStructure();
      ms.Init(false, false, PERIOD_M1);
      ds = new CDemandSupplyLogic();
      sp = new CSwingPOILogic();
      ob = new COrderBlockLogic();
      fz = new CFlipZoneLogic();
      bb = new CBreakerBlockLogic();
      ind = new CInducementLogic();
      lbs = new CLiquidityBlockLogic();
      applyEntryPolicyToPreventionExits=false;
     }

   ~CMarcoM1LBContext()
     {
      delete lbs;
      delete ind;
      delete bb;
      delete fz;
      delete ob;
      delete sp;
      delete ds;
      delete ms;
     }

   void Init(bool sweeps, bool postInd, int minTouches, double proximity,
             bool strictOrigin, bool mergeClusters, double tolerance, bool expandBounds,
             bool checkDS, bool checkOB, bool checkSP, bool checkFZ, bool checkBB, double symbolPoint,
             bool applyEntryPolicy=false, ENUM_TIMEFRAMES entryFrame=PERIOD_M1)
     {
      frame=entryFrame;
      ms.Init(false,false,frame);
      applyEntryPolicyToPreventionExits=applyEntryPolicy;
      ind.Init(minTouches, proximity, checkDS, checkOB, checkSP, checkFZ, checkBB,
               strictOrigin, mergeClusters, tolerance, expandBounds);
      lbs.Init(sweeps, postInd, symbolPoint);
     }

   void Update(datetime barTime, double open, double high, double low, double close,
               ZigZag* zz, double pipSize)
     {
      int i = ArraySize(times);
      if(zz == NULL || (i > 0 && barTime <= times[i - 1]))
         return;
      ArrayResize(times, i + 1, 2048);
      ArrayResize(opens, i + 1, 2048);
      ArrayResize(highs, i + 1, 2048);
      ArrayResize(lows, i + 1, 2048);
      ArrayResize(closes, i + 1, 2048);
      times[i] = barTime;
      opens[i] = open;
      highs[i] = high;
      lows[i] = low;
      closes[i] = close;
      ms.Update(i, times, highs, lows, closes, zz);
      ds.DetectPOIs(i, times, highs, lows, zz);
      ds.UpdateMitigation(close);
      sp.DetectPOIs(i, times, highs, lows, zz);
      sp.UpdateMitigation(close);
      ob.DetectPOIs(i, times, highs, lows, zz);
      ob.UpdateMitigation(close);
      fz.DetectFlipZones(i, times, highs, lows, closes, zz, ms, ds);
      fz.UpdateMitigation(close);
      bb.DetectBreakers(zz, ds, sp, ob, fz);
      bb.UpdateMitigation(high, low, barTime);
      ind.Process(i, times, opens, highs, lows, closes, zz, ms, ds, sp, ob, fz, bb, pipSize);
      lbs.Process(i, times, highs, lows, ms, sp, ind, zz);
      datetime available = barTime + PeriodSeconds(frame);
      opposingLBEntry.Capture(lbs,ms,available,low,high);
      indEntry.Begin(low,high);
      for(int z=0;z<ind.m_zones.Total();z++)
        {
         CInducementZone* zone=(CInducementZone*)ind.m_zones.At(z);
         if(zone!=NULL && zone.isInducement && !zone.isMitigated)
            indEntry.Zone(zone.id,zone.isBullish,zone.zoneLow,zone.zoneHigh,available);
        }
      indEntry.End(available);
      int eventCount = ms.all_event_names.Total();
      for(int e=MathMax(0,eventCount-3);e<eventCount;e++)
         indEntry.Observe(ms.all_event_names.At(e),(datetime)ms.all_event_times.At(e),available);
      // Renaming can change either of the previous two events as well as the newest one.
      for(int e=MathMax(0,eventCount-3);e<eventCount;e++)
         rejectionHistory.Observe(ms.all_event_names.At(e), (datetime)ms.all_event_times.At(e),
                                  available, (datetime)ms.all_event_origin_times.At(e), ms.all_event_origin_prices.At(e),
                                  ms.all_event_prices.At(e));
      rejectionHistory.BeginZones();
      // An IND-vetoed source can protect against opposing entries after its
      // structural gate qualifies; it remains unavailable as an entry setup.
      for(int b=0;b<lbs.m_exit_sources.Total();b++)
        {
         CLiquidityBlock* source=(CLiquidityBlock*)lbs.m_exit_sources.At(b);
         if(lbs.GuardSourceReady(source,ind,ms,barTime,available,applyEntryPolicyToPreventionExits))
            rejectionHistory.Zone(source.id,source.isBullish,source.zoneLow,source.zoneHigh,source.createdTime,
                                  source.mitigationTime,source.causalChochTime,available,true);
        }
      for(int b = 0; b < lbs.m_candidates.Total(); b++)
        {
         CLiquidityBlock* lb = (CLiquidityBlock*)lbs.m_candidates.At(b);
         if(lb != NULL && EntryPolicyReady(lb,barTime,available))
            rejectionHistory.Zone(lb.id, lb.isBullish, lb.zoneLow, lb.zoneHigh, lb.createdTime,
                                  lb.mitigationTime, lb.causalChochTime, available);
        }
      rejectionHistory.EndZones(available);
      CMarcoRawExitHistory::Capture(ms,lbs,available,rawExitHistory,ind);
      // A zone's origin can predate its confirmation. Never backdate its availability.
      for(int b = 0; b < lbs.m_candidates.Total(); b++)
        {
         CLiquidityBlock* lb = (CLiquidityBlock*)lbs.m_candidates.At(b);
         if(lb == NULL || KnownIndex(lb.id) >= 0)
            continue;
         int n = ArraySize(knownIds);
         ArrayResize(knownIds, n + 1);
         ArrayResize(availableTimes, n + 1);
         knownIds[n] = lb.id;
         availableTimes[n] = barTime + PeriodSeconds(frame);
        }
     }

   bool FindOpposingOrigin(bool candidateIsBull, datetime originTime, double originPrice,
                           datetime now, double buffer, string &opposingId)
     {
      opposingId = "";
      for(int b = 0; b < lbs.m_candidates.Total(); b++)
        {
         CLiquidityBlock* lb = (CLiquidityBlock*)lbs.m_candidates.At(b);
         if(lb == NULL || lb.isBullish == candidateIsBull)
            continue;
         int known = KnownIndex(lb.id);
         if(known < 0 || availableTimes[known] > now)
            continue;
         int policy=EntryPolicyIndex(lb.id);
         if(applyEntryPolicyToPreventionExits &&
            (policy<0 || entryPolicyTimes[policy]<=0 || entryPolicyTimes[policy]>now))
            continue;
         // Match the existing origin rule, using M1 for the mitigation candle.
         if(CTradeRejection::OriginInside(originTime, originPrice, lb.createdTime, lb.mitigationTime,
                                           PeriodSeconds(frame), lb.zoneLow, lb.zoneHigh, buffer))
           {
            opposingId = lb.id;
            return true;
           }
        }
      return false;
     }
  };
#endif

#ifndef ENUM_TP_PRIORITY_DEF
#define ENUM_TP_PRIORITY_DEF
enum ENUM_TP_PRIORITY
  {
   TP_PRIORITY_LB,       // Opposing LB (Liquidity Block)
   TP_PRIORITY_IND,      // Opposing IND (Inducement)
   TP_PRIORITY_FALLBACK  // Fallback R:R
  };
#endif

#ifndef ENUM_MARCO_ENTRY_TF_DEF
#define ENUM_MARCO_ENTRY_TF_DEF
enum ENUM_MARCO_ENTRY_TF
  {
   ENTRY_TF_M1 = 1, // M1
   ENTRY_TF_M2 = PERIOD_M2,
   ENTRY_TF_M3 = PERIOD_M3,
   ENTRY_TF_M4 = PERIOD_M4,
   ENTRY_TF_M5 = PERIOD_M5,
   ENTRY_TF_M6 = PERIOD_M6,
   ENTRY_TF_M10 = PERIOD_M10,
   ENTRY_TF_M12 = PERIOD_M12,
   ENTRY_TF_M15 = PERIOD_M15,
   ENTRY_TF_M20 = PERIOD_M20,
   ENTRY_TF_M30 = PERIOD_M30,
   ENTRY_TF_H1 = PERIOD_H1,
   ENTRY_TF_H2 = PERIOD_H2,
   ENTRY_TF_H3 = PERIOD_H3,
   ENTRY_TF_H4 = PERIOD_H4,
   ENTRY_TF_H6 = PERIOD_H6,
   ENTRY_TF_H8 = PERIOD_H8,
   ENTRY_TF_H12 = PERIOD_H12,
   ENTRY_TF_D1 = PERIOD_D1,
   ENTRY_TF_LB = 0  // LB TF
  };
#endif

#ifndef ENUM_SL_LOCATION_DEF
#define ENUM_SL_LOCATION_DEF
enum ENUM_SL_LOCATION
  {
   SL_LOCATION_LB_BOUNDARIES,     // LB boundaries
   SL_LOCATION_CONFIRM_PIVOT      // Confirmation pivot
  };
#endif

struct SSimulatedTrade
  {
#ifdef MARCO_RECOVERY_WORKER
   string recoveryLB;
#endif
   SMarcoTPPlan       tpPlan;
   SMarcoExtensionState extension;
   ulong             ticket;
   string            symbol;
   string            setupType;
   int               direction;

   datetime          openTime;
   double            openPrice;
   double            slPrice;
   double            tpPrice;

   double            lots;
   double            riskAmount;

   bool              isOpen;
   datetime          closeTime;
   double            closePrice;
   double            realizedProfit;
   string            outcome;

   // First-bar execution segment for a pivot-edge fill in OHLC replay.
   bool              edgeIntrabar;
   double            edgeBid, edgeHigh, edgeLow;

   // Vicinity Engine State
   bool              hasEnteredVicinity;
  };

// First availability of each confirmed pivot in this engine's chronological stream.
struct SBacktestPivotConfirmation
  {
   datetime pivotTime;
   double   price;
   bool     isHigh;
   datetime availableTime;
  };

struct SBacktestHTFLB
  {
   string            id;
   bool              isBullish;
   ENUM_LB_TRIGGER   triggerType;
   double            zoneHigh;
   double            zoneLow;
   datetime          createdTime;
   datetime          confirmedTime;
   datetime          entryTriggerTime; // Entry-only gate; policy depends on the LB trigger type.
   datetime          opposingRejectedAt; // Opposing-structure rejection, distinct from a filled trade.
   string            preferredLTF; // Diagnostic only; does not retire the HTF setup.
   bool              sourceActive; // Still present in the authoritative LB engine.
   datetime          firstTouchTime;
   datetime          m1TouchTime;
   SMarcoIndWait     indWait;
   SMarcoOpposingLBWait opposingLBWait;
   SMarcoPivotEntry  pivotEntry;
   SMarcoPivotWatch  pivotWatch;
   SMarcoOpposingEntryWait opposingWait;
   string            stackWaitId;
   datetime          stackBlockedThrough;
   datetime          setupTouchTime; // First sequence-valid touch, as known at observation time.
   datetime          setupTouchSampleTime; // Actual accepted contact sample, not its later availability.
   datetime          rejectionTouchTime;
   datetime          rejectionHTFTouchTime;
   datetime          m1PivotTime;
   double            m1PivotPrice;
   datetime          m1ConfirmTime;
   datetime          sweepLineTime;
   datetime          inducementOriginTime;
   datetime          causalChochTime; // Exact IND-LB origin event for the entry-only continuation gate.
   int               touchCount;
   bool              isMitigated;
   datetime          mitigationTime;
   string            nomenclature;
  };

struct SBacktestGlobalTrade
  {
   string            symbol;
   datetime          openTime;
   datetime          closeTime;
   double            openPrice;
   double            tpPrice;
   int               direction;
   int setupTF;
   ulong ticket;
  };

//+------------------------------------------------------------------+
//| Class CMarcoBacktestInstance                                     |
//+------------------------------------------------------------------+
class CMarcoSimulationState
  {
public:
   datetime startTime, endTime, htf_time[], ltf_time[], run_time[];
   double htf_open[], htf_high[], htf_low[], htf_close[], ltf_open[], ltf_high[], ltf_low[], ltf_close[], run_open[], run_high[], run_low[], run_close[], pipSize, point, spreadVal;
   long htf_vol[], ltf_vol[], run_vol[];
   int htf_copy, ltf_copy, run_copy, digits, rejectionCount, nextRejection, nextHtf, nextTp, nextBar;
   MqlRates rejectionRates[];
   ZigZag* zzHtf;
   ZigZag* zzLtf;
   CMarketStructure* msHtf;
   CMarketStructure* msLtf;
   CDemandSupplyLogic* dsHtf;
   CDemandSupplyLogic* dsLtf;
   CSwingPOILogic* spHtf;
   CSwingPOILogic* spLtf;
   COrderBlockLogic* obHtf;
   COrderBlockLogic* obLtf;
   CFlipZoneLogic* fzHtf;
   CFlipZoneLogic* fzLtf;
   CBreakerBlockLogic* bbHtf;
   CBreakerBlockLogic* bbLtf;
   CInducementLogic* indHtf;
   CInducementLogic* indLtf;
   CLiquidityBlockLogic* lbLogicHtf;
   CLiquidityBlockLogic* lbLogicLtf;
   bool prepared;
   CMarcoSimulationState() { prepared=false; zzHtf=NULL; zzLtf=NULL; msHtf=NULL; msLtf=NULL; dsHtf=NULL; dsLtf=NULL; spHtf=NULL; spLtf=NULL; obHtf=NULL; obLtf=NULL; fzHtf=NULL; fzLtf=NULL; bbHtf=NULL; bbLtf=NULL; indHtf=NULL; indLtf=NULL; lbLogicHtf=NULL; lbLogicLtf=NULL; nextBar=1; }
   ~CMarcoSimulationState() { if(CheckPointer(zzHtf)==POINTER_DYNAMIC) delete zzHtf; if(CheckPointer(zzLtf)==POINTER_DYNAMIC) delete zzLtf; if(CheckPointer(msHtf)==POINTER_DYNAMIC) delete msHtf; if(CheckPointer(msLtf)==POINTER_DYNAMIC) delete msLtf; if(CheckPointer(dsHtf)==POINTER_DYNAMIC) delete dsHtf; if(CheckPointer(dsLtf)==POINTER_DYNAMIC) delete dsLtf; if(CheckPointer(spHtf)==POINTER_DYNAMIC) delete spHtf; if(CheckPointer(spLtf)==POINTER_DYNAMIC) delete spLtf; if(CheckPointer(obHtf)==POINTER_DYNAMIC) delete obHtf; if(CheckPointer(obLtf)==POINTER_DYNAMIC) delete obLtf; if(CheckPointer(fzHtf)==POINTER_DYNAMIC) delete fzHtf; if(CheckPointer(fzLtf)==POINTER_DYNAMIC) delete fzLtf; if(CheckPointer(bbHtf)==POINTER_DYNAMIC) delete bbHtf; if(CheckPointer(bbLtf)==POINTER_DYNAMIC) delete bbLtf; if(CheckPointer(indHtf)==POINTER_DYNAMIC) delete indHtf; if(CheckPointer(indLtf)==POINTER_DYNAMIC) delete indLtf; if(CheckPointer(lbLogicHtf)==POINTER_DYNAMIC) delete lbLogicHtf; if(CheckPointer(lbLogicLtf)==POINTER_DYNAMIC) delete lbLogicLtf; }
  };

enum ENUM_MARCO_REPLAY_STATE { REPLAY_PENDING_HISTORY, REPLAY_READY, REPLAY_RUNNING, REPLAY_COMPLETE, REPLAY_SKIPPED };

class CMarcoBacktestInstance
  {
public:
   ENUM_TIMEFRAMES EntryFrame() { return m_entryTF==ENTRY_TF_LB ? m_tradeTF : (ENUM_TIMEFRAMES)m_entryTF; }

   static SBacktestGlobalTrade s_global_trades[];
   static CMarcoBacktestInstance *s_replayOwners[];
   static CMarcoLBEntryClusters s_clusters;
   CMarcoSimulationState *m_sim;
   bool m_simComplete, m_simFailed;
   ENUM_MARCO_REPLAY_STATE m_replayState;
   string m_historyDiagnostic;
   void ResetReplay()
     {
      if(CheckPointer(m_sim)==POINTER_DYNAMIC) delete m_sim;
      m_sim=NULL; m_simComplete=false; m_simFailed=false; m_replayState=REPLAY_READY;
      m_currentBalance=m_startCapital; m_ticketCounter=1000;
      m_wins=0; m_losses=0; m_totalLots=0; m_totalRewards=0; m_htf_lb_count=0;
      ArrayResize(m_trades,0); ArrayResize(m_htf_lbs,0); ArrayResize(m_pivotConfirmations,0);
      ResetM1EntryEngine();
     }
   bool HistoryReady()
     {
      datetime start=0;
      ResetLastError();
      if(!CMarcoHistoryContext::ResolveStart(m_symbol,m_startWindow,start))
        {
         int error=GetLastError();
         MqlRates previous[];
         int count=CopyRates(m_symbol,PERIOD_M1,(datetime)(CMarcoHistoryContext::DayStart(m_startWindow)-1),1,previous);
         m_historyDiagnostic=StringFormat("%s M1 previous-session before=%s count=%d synchronized=%s error=%d/%d",
            m_symbol,TimeToString(m_startWindow,TIME_DATE|TIME_SECONDS),count,
            SeriesInfoInteger(m_symbol,PERIOD_M1,SERIES_SYNCHRONIZED) ? "yes" : "no",error,GetLastError());
         return false; // A fresh check on the second pass decides readiness.
        }
      ENUM_TIMEFRAMES required[3]; required[0]=m_tradeTF; required[1]=EntryFrame(); required[2]=m_tpVicinityTF;
      for(int i=0;i<(m_enableVicinityExit ? 3 : 2);i++)
        {
         MqlRates rates[]; ResetLastError();
         int count=g_marcoCalculations.Rates(m_symbol,required[i],start,m_endWindow,rates);
         int error=GetLastError();
         bool sync=(bool)SeriesInfoInteger(m_symbol,required[i],SERIES_SYNCHRONIZED);
         int minimum=i==2 ? 0 : m_zzDepth*2;
         if(!sync || count<=minimum || !CMarcoHistoryContext::HasPriorContext(rates[0].time,m_startWindow))
           {
            m_historyDiagnostic=StringFormat("%s %s from=%s to=%s count=%d synchronized=%s error=%d",
               m_symbol,EnumToString(required[i]),TimeToString(start,TIME_DATE|TIME_SECONDS),
               TimeToString(m_endWindow,TIME_DATE|TIME_SECONDS),count,sync ? "yes" : "no",error);
            return false;
           }
        }
      if(m_applyEntryPolicyToPreventionExits)
        {
         ENUM_TIMEFRAMES intermediate[]; CMarcoMomentumContexts::Timeframes(intermediate,m_tradeTF);
         for(int i=0;i<ArraySize(intermediate);i++)
           {
            MqlRates rates[];
            int count=g_marcoCalculations.Rates(m_symbol,intermediate[i],start,m_endWindow,rates);
            if(!SeriesInfoInteger(m_symbol,intermediate[i],SERIES_SYNCHRONIZED) || count<=m_zzDepth*2 ||
               !CMarcoHistoryContext::HasPriorContext(rates[0].time,m_startWindow))
              {
               m_historyDiagnostic=StringFormat("%s %s momentum context unavailable: count=%d; replay deferred.",
                                               m_symbol,EnumToString(intermediate[i]),count);
               return false;
              }
           }
        }
      m_historyDiagnostic=""; return true;
     }
   datetime NextSimulationTime() { return m_sim==NULL || m_simComplete ? 0 : (m_sim.nextBar<m_sim.run_copy ? m_sim.run_time[m_sim.nextBar] : m_sim.endTime); }

   static void       ResetGlobalTrades()
     {
      ArrayResize(s_global_trades, 0);
      ArrayResize(s_replayOwners,0);
      s_clusters.Clear();
      CMarcoLBTFPreference::Clear();
     }

   string            m_symbol;
   ENUM_TIMEFRAMES   m_tradeTF;
   ENUM_TIMEFRAMES   m_tpTF;
   ENUM_MARCO_ENTRY_TF m_entryTF;
   ZigZag*           zzEntry;
   CMarcoM1LBContext* m1LBContext;
   CMarcoIndEntryFilter m_setupIndEntry;
   CMarcoOpposingLBEntryFilter m_setupOpposingLBEntry;
   CTradeRejectionHistory m_htfRejection;
   CTradeRejectionHistory m_htfRawExit;
   CMarcoMomentumContexts m_momentumContexts;
   int               m_entryBarCount;
   datetime          m_last_entry_bar;
   double m_last_entry_close;

   double            m_startCapital;
   double            m_currentBalance;
   double            m_riskPercent;
   double            m_slBufferPips;
   bool              m_requireZZConfirmation;
   bool              m_riskyMode;
   bool              m_applyEntryPolicyToPreventionExits;
   bool              m_applySameRuleOnBothTypeOfLBs;
   bool              m_useFallbackTP;
   double            m_fallbackRR;
   bool              m_blockLessRR;
   ENUM_TP_PRIORITY  m_tpPriority1;
   bool              m_allowOverlappingTrades;
   ENUM_SL_LOCATION  m_slLocation;

   // Take Profit Protection & Execution Controls
   bool              m_adjustTPForSpread;
   bool              m_enableVicinityExit;
   double            m_tpVicinityPips;
   ENUM_TIMEFRAMES    m_tpVicinityTF;

   int               m_zzDepth;
   double            m_zzDev;
   string            m_priceDiff;
   datetime          m_startWindow;
   datetime          m_endWindow;

   SSimulatedTrade   m_trades[];
   ulong             m_ticketCounter;

   int               m_wins;
   int               m_losses;
   double            m_totalLots;
   double            m_totalRewards;

   SBacktestHTFLB    m_htf_lbs[];
   int               m_htf_lb_count;

                     CMarcoBacktestInstance()
     {
      m_sim=NULL; m_simComplete=false; m_simFailed=false; m_replayState=REPLAY_PENDING_HISTORY;
      m_entryTF = ENTRY_TF_LB;
      zzEntry = NULL;
      m1LBContext = NULL;
      m_entryBarCount = 0;
      m_last_entry_bar = 0; m_last_entry_close=0;
      m_ticketCounter          = 1000;
      m_blockLessRR            = true;
      m_tpPriority1            = TP_PRIORITY_IND;
      m_allowOverlappingTrades = false;
      m_slLocation             = SL_LOCATION_LB_BOUNDARIES;
      m_adjustTPForSpread      = true;
      m_enableVicinityExit     = true;
      m_tpVicinityPips         = 1.0;
      m_tpVicinityTF           = PERIOD_M1;
      m_applyEntryPolicyToPreventionExits = false;
      m_applySameRuleOnBothTypeOfLBs = false;
     }

                    ~CMarcoBacktestInstance() { if(CheckPointer(m_sim)==POINTER_DYNAMIC) delete m_sim; if(CheckPointer(m1LBContext) == POINTER_DYNAMIC) delete m1LBContext; if(CheckPointer(zzEntry) == POINTER_DYNAMIC) delete zzEntry; }

   void              Init(string sym, ENUM_TIMEFRAMES trdTF, ENUM_TIMEFRAMES tpTF, double capital, double riskPct, double slPips,
                          int zzDep, double zzDev, datetime startWindow, datetime endWindow,
                          bool requireZZConf = true, bool riskyMode = false,
                          bool useFallbackTP = true, double fallbackRR = 2.0, string priceDiff = "Percent",
                          bool blockLessRR = true, ENUM_TP_PRIORITY tpPriority1 = TP_PRIORITY_IND,
                          bool allowOverlapping = false, ENUM_SL_LOCATION slLocation = SL_LOCATION_LB_BOUNDARIES,
                          bool adjustTPForSpread = true, bool enableVicinityExit = true, double tpVicinityPips = 1.0, ENUM_MARCO_ENTRY_TF entryTF = ENTRY_TF_LB,
                          ENUM_TIMEFRAMES tpVicinityTF = PERIOD_M1,
                          bool applyEntryPolicyToPreventionExits = false,
                          bool applySameRuleOnBothTypeOfLBs = false)
     {
      m_symbol                 = sym;
      m_tradeTF                = trdTF;
      m_tpTF                   = entryTF==ENTRY_TF_LB ? trdTF : (ENUM_TIMEFRAMES)entryTF; // Targets follow the entry timeframe.
      m_entryTF                = entryTF;
      m_startCapital           = capital;
      m_currentBalance         = capital;
      m_riskPercent            = riskPct;
      m_slBufferPips           = slPips;
      m_zzDepth                = zzDep;
      m_zzDev                  = zzDev;
      m_requireZZConfirmation  = requireZZConf;
      m_riskyMode              = riskyMode;
      m_applyEntryPolicyToPreventionExits = applyEntryPolicyToPreventionExits;
      m_applySameRuleOnBothTypeOfLBs = applySameRuleOnBothTypeOfLBs;
      m_useFallbackTP          = useFallbackTP;
      m_fallbackRR             = fallbackRR;
      m_blockLessRR            = blockLessRR;
      m_tpPriority1            = tpPriority1;
      m_allowOverlappingTrades = allowOverlapping;
      m_slLocation             = slLocation;
      m_priceDiff              = priceDiff;
      m_startWindow            = startWindow;
      m_endWindow              = (endWindow==0 || endWindow>TimeCurrent()) ? TimeCurrent() : endWindow;
      m_wins                   = 0;
      m_losses                 = 0;
      m_totalLots              = 0.0;
      m_totalRewards           = 0.0;
      m_htf_lb_count           = 0;

      m_adjustTPForSpread      = adjustTPForSpread;
      m_enableVicinityExit     = enableVicinityExit;
      m_tpVicinityPips         = tpVicinityPips;
      m_tpVicinityTF           = EntryFrame(); // Same candle clock as entry.
      PrintFormat("[ENTRY TIMEFRAME] %s setup=%s entry=%s; confirmation, targets, giveback and vicinity follow entry TF.",m_symbol,EnumToString(m_tradeTF),EnumToString(EntryFrame()));

      ArrayResize(m_htf_lbs, 0);
      ArrayResize(m_trades, 0);
     }

   SBacktestPivotConfirmation m_pivotConfirmations[];

   void              CapturePivotConfirmations(ZigZag* zz, datetime availableTime)
     {
      int oldSize = ArraySize(m_pivotConfirmations);
      int count = zz.pivots.Total();
      ArrayResize(m_pivotConfirmations, count);
      for(int p = 0; p < count; p++)
        {
         Pivot* pv = (Pivot*)zz.pivots.At(p);
         if(pv == NULL || pv == zz.projection || StringFind(pv.ln, "ZZ_Proj") >= 0)
           {
            m_pivotConfirmations[p].availableTime = 0;
            continue;
           }
         if(p >= oldSize || m_pivotConfirmations[p].availableTime == 0 ||
            m_pivotConfirmations[p].pivotTime != pv.end.time ||
            m_pivotConfirmations[p].price != pv.end.price ||
            m_pivotConfirmations[p].isHigh != pv.isHigh)
           {
            m_pivotConfirmations[p].pivotTime = pv.end.time;
            m_pivotConfirmations[p].price = pv.end.price;
            m_pivotConfirmations[p].isHigh = pv.isHigh;
            m_pivotConfirmations[p].availableTime = availableTime;
           }
        }
     }

   SBacktestPivotConfirmation m_m1PivotConfirmations[];

   void              CaptureM1PivotConfirmations(ZigZag* zz, datetime availableTime)
     {
      int oldSize = ArraySize(m_m1PivotConfirmations);
      int count = zz.pivots.Total();
      ArrayResize(m_m1PivotConfirmations, count);
      for(int p = 0; p < count; p++)
        {
         Pivot* pv = (Pivot*)zz.pivots.At(p);
         if(pv == NULL || pv == zz.projection || StringFind(pv.ln, "ZZ_Proj") >= 0)
           {
            m_m1PivotConfirmations[p].availableTime = 0;
            continue;
           }
         if(p >= oldSize || m_m1PivotConfirmations[p].availableTime == 0 ||
            m_m1PivotConfirmations[p].pivotTime != pv.end.time ||
            m_m1PivotConfirmations[p].price != pv.end.price ||
            m_m1PivotConfirmations[p].isHigh != pv.isHigh)
           {
            m_m1PivotConfirmations[p].pivotTime = pv.end.time;
            m_m1PivotConfirmations[p].price = pv.end.price;
            m_m1PivotConfirmations[p].isHigh = pv.isHigh;
            m_m1PivotConfirmations[p].availableTime = availableTime;
           }
        }
     }

   void              ResetM1EntryEngine()
     {
      m_htfRejection.Reset();
      m_setupIndEntry.Clear();
      m_setupOpposingLBEntry.Clear();
      m_htfRawExit.Reset();
      m_momentumContexts.Clear();
      if(CheckPointer(m1LBContext) == POINTER_DYNAMIC)
         delete m1LBContext;
      if(CheckPointer(zzEntry) == POINTER_DYNAMIC)
         delete zzEntry;
      zzEntry = NULL;
      m1LBContext = NULL;
      m_entryBarCount = 0;
      m_last_entry_bar = 0; m_last_entry_close=0;
      ArrayResize(m_m1PivotConfirmations, 0);
      // Observe M1 rejection context in both entry modes.
      Settings* entrySettings = new Settings(m_zzDev, m_zzDepth, clrNONE, false, false, false, false, m_priceDiff);
      entrySettings.draw = false;
      zzEntry = newInstance(entrySettings);
      zzEntry.zoneStartTime = m_startWindow;
     }

   void              FeedM1EntryBar(datetime barTime, double open, double high, double low, double close, long volume)
     {
      if(zzEntry == NULL || barTime <= m_last_entry_bar)
         return;
      EnsureMomentumContexts(barTime+PeriodSeconds(EntryFrame()));
      for(int k=0;k<m_htf_lb_count;k++) ObserveOpposingEntryBar(k,barTime,open,high,low,close);
      zzEntry.update(high, low, barTime, volume, m_entryBarCount++, true, false);
      if(m1LBContext != NULL)
         m1LBContext.Update(barTime, open, high, low, close, zzEntry, GetPipSize(m_symbol));
      CaptureM1PivotConfirmations(zzEntry, barTime + PeriodSeconds(EntryFrame()));
      m_last_entry_bar = barTime; m_last_entry_close=close;
      if(m_applyEntryPolicyToPreventionExits)
         for(int k=0;k<m_htf_lb_count;k++)
            ObserveOpposingEntry(k,barTime+PeriodSeconds(EntryFrame()),close,close,barTime+PeriodSeconds(EntryFrame()),EntryFrame());
      if(CMarcoPivotEntry::Enabled())
         for(int k=0;k<m_htf_lb_count;k++)
           {
            if(m_htf_lbs[k].opposingWait.required || ObservePivotEntryRange(k,barTime,low,high)) continue;
            datetime pivot=0,confirmed=0; double price=0;
            if(m_entryTF != ENTRY_TF_LB && m_htf_lbs[k].m1TouchTime>0)
               GetLatestEntryPivot(k,barTime+PeriodSeconds(EntryFrame()),zzEntry,true,pivot,price,confirmed);
           }
      if(m1LBContext != NULL)
         AuditChochTouches(barTime, low, high, barTime + PeriodSeconds(EntryFrame()), zzEntry,
                          EntryFrame(), m1LBContext.rejectionHistory);
      // Latch the first eligible pivot before a later catch-up candle can replace it.
      for(int k = 0; k < m_htf_lb_count; k++)
        {
         if(m_htf_lbs[k].entryTriggerTime <= 0)
            continue;
         if(CheckIndWaitBoundary(k,barTime+PeriodSeconds(EntryFrame()),low,high)) continue;
         if(m_entryTF == ENTRY_TF_LB) continue;
         if(m_htf_lbs[k].m1TouchTime == 0 || m_htf_lbs[k].m1ConfirmTime != 0 ||
            EntryUnavailable(k))
            continue;
         datetime pivotTime = 0, confirmTime = 0;
         double pivotPrice = 0.0;
         GetM1EntryPivot(k, barTime + PeriodSeconds(EntryFrame()), pivotTime, pivotPrice, confirmTime);
        }
     }

   void              ArmM1Entry(int k, datetime sampleTime, double sampleLow, double sampleHigh)
     {
      if(m_entryTF == ENTRY_TF_LB || m_htf_lbs[k].m1TouchTime != 0 ||
         m_htf_lbs[k].entryTriggerTime <= 0 ||
         EntryUnavailable(k) ||
         sampleTime < m_htf_lbs[k].entryTriggerTime + PeriodSeconds(m_tradeTF))
         return;
      ObserveSetupTouch(k,sampleTime,sampleLow,sampleHigh,sampleTime);
      if(!SetupTouched(k,sampleTime) ||
         sampleTime/PeriodSeconds(EntryFrame())<m_htf_lbs[k].setupTouchSampleTime/PeriodSeconds(EntryFrame())) return;
      if(!CTradeRejection::Intersects(sampleLow,sampleHigh,m_htf_lbs[k].zoneLow,m_htf_lbs[k].zoneHigh)) return;
      m_htf_lbs[k].m1TouchTime = sampleTime;
      PrintFormat("[M1 ARMED] %s %s LB=%s touch=%s zone=[%.8f, %.8f]",
                  m_symbol, EnumToString(m_tradeTF), m_htf_lbs[k].id, TimeToString(sampleTime, TIME_DATE|TIME_SECONDS),
                  m_htf_lbs[k].zoneLow, m_htf_lbs[k].zoneHigh);
     }

   void CaptureRejectionContext(CMarketStructure* ms, CLiquidityBlockLogic* lbs, CInducementLogic* inducements,
                                datetime available, CTradeRejectionHistory &history)
     {
      int n = ms.all_event_names.Total();
      for(int e=MathMax(0,n-3);e<n;e++)
         history.Observe(ms.all_event_names.At(e), (datetime)ms.all_event_times.At(e),
                         available, (datetime)ms.all_event_origin_times.At(e), ms.all_event_origin_prices.At(e),
                         ms.all_event_prices.At(e));
      history.BeginZones();
      // Structural qualification and the source's own entry veto are independent.
      for(int b=0;b<lbs.m_exit_sources.Total();b++)
        {
         CLiquidityBlock* source=(CLiquidityBlock*)lbs.m_exit_sources.At(b);
         if(lbs.GuardSourceReady(source,inducements,ms,available-PeriodSeconds(m_tradeTF),
                                 available,m_applyEntryPolicyToPreventionExits))
            history.Zone(source.id,source.isBullish,source.zoneLow,source.zoneHigh,source.createdTime,
                         source.mitigationTime,source.causalChochTime,available,true);
        }
      for(int b = 0; b < lbs.m_candidates.Total(); b++)
        {
         CLiquidityBlock* lb = (CLiquidityBlock*)lbs.m_candidates.At(b);
         int cached=(lb==NULL ? -1 : FindCachedLB(lb.id));
         if(lb != NULL && (!m_applyEntryPolicyToPreventionExits ||
                           (cached>=0 && m_htf_lbs[cached].entryTriggerTime>0 && m_htf_lbs[cached].sourceActive)))
            history.Zone(lb.id, lb.isBullish, lb.zoneLow, lb.zoneHigh, lb.createdTime,
                         lb.mitigationTime, lb.causalChochTime, available);
        }
      history.EndZones(available);
      CMarcoRawExitHistory::Capture(ms,lbs,available,m_htfRawExit,inducements);
     }

   // Keep the two existing priorities; then inspect intermediate TFs high to low.
   // Cursor slots stay in ascending context order, independent of scan priority.
   CTradeRejectionHistory *OpposingExitHistory(int pass,bool preferM1,int &slot,ENUM_TIMEFRAMES &tf)
     {
      if(pass<2)
        {
         bool m1=(pass==0 ? preferM1 : !preferM1);
         slot=m1 ? 1 : 0; tf=m1 ? EntryFrame() : m_tradeTF;
         if(m1) return m1LBContext==NULL || m_tradeTF==EntryFrame() ? NULL : GetPointer(m1LBContext.rawExitHistory);
         return GetPointer(m_htfRawExit);
        }
      int index=m_momentumContexts.Count()-1-(pass-2);
      CMarcoMomentumContext *context=m_momentumContexts.At(index);
      if(context==NULL) return NULL;
      slot=2+index; tf=context.tf;
      return slot<MARCO_OPPOSING_TF_SLOTS ? GetPointer(context.history) : NULL;
     }

   SMarcoSequenceSignal ObserveOpposingSequence(SMarcoTPPlan &plan, datetime opened, datetime now, double price)
     {
      SMarcoSequenceSignal signal; ZeroMemory(signal);
      if(FailedMomentumEntry(plan,opened,now,price,signal))
        {
         PrintFormat("[ENTRY CHOCH FAILED] entry_event=%s reversal=%s region=SL close=100%%",
                     TimeToString(plan.reversalEntryEvent,TIME_DATE|TIME_SECONDS),TimeToString(signal.eventTime,TIME_DATE|TIME_SECONDS));
         return signal;
        }
      bool preferM1=m_entryTF != ENTRY_TF_LB;
      // Full pre-entry continuations on ANY monitored TF precede ordinary partials.
      int passes=2+m_momentumContexts.Count();
      if(plan.sequence.step==0 && !plan.sequence.pending)
         for(int pass=0;pass<passes;pass++)
           {
            int slot=0; ENUM_TIMEFRAMES tf=PERIOD_CURRENT;
            CTradeRejectionHistory *history=OpposingExitHistory(pass,preferM1,slot,tf);
            if(history==NULL) continue;
            if(CMarcoOpposingSequence::PreEntryContinuation(history,slot,tf,
                  plan.direction,plan.entry,price,opened,now,plan.sequence,signal)) return signal;
           }
      for(int pass=0;pass<passes;pass++)
        {
         int slot=0; ENUM_TIMEFRAMES tf=PERIOD_CURRENT;
         CTradeRejectionHistory *history=OpposingExitHistory(pass,preferM1,slot,tf);
         if(history==NULL) continue;
         signal=CMarcoOpposingSequence::Advance(history,plan.sequence,slot,tf,
                                               plan.direction,plan.entry,price,opened,now,false);
         if(signal.step>0 || plan.sequence.step>=2) break;
        }
      return signal;
     }

   // BR: low -> high -> low. BL: high -> low -> high, on the setup TF.
   // The qualifying candle may supply pivot one. All three must already be
   // confirmed when the touch candle opens; its own pivot cannot count.
   bool SetupTouchSequenceReady(int k,datetime sampleTime)
     {
      int seconds=PeriodSeconds(m_tradeTF);
      if(seconds<=0 || m_htf_lbs[k].entryTriggerTime<=0) return false;
      datetime touchBar=sampleTime-sampleTime%seconds;
      int matched=0; datetime last=0;
      for(int p=0;p<ArraySize(m_pivotConfirmations);p++)
        {
         datetime at=m_pivotConfirmations[p].pivotTime;
         datetime available=m_pivotConfirmations[p].availableTime;
         if(at<m_htf_lbs[k].entryTriggerTime || at>=touchBar || at<=last ||
            available<=0 || available>touchBar) continue;
         bool wantHigh=(matched==1 ? !m_htf_lbs[k].isBullish : m_htf_lbs[k].isBullish);
         if(m_pivotConfirmations[p].isHigh!=wantHigh) continue;
         last=at;
         if(++matched==3) return true;
        }
      return false;
     }

   datetime SetupTouchPivotCutoff(int k)
     {
      // Exclude pivots from ignored contacts, but allow the accepted touch
      // candle to form the subsequent entry pivot under the existing rules.
      int seconds=PeriodSeconds(m_tradeTF);
      datetime sample=m_htf_lbs[k].setupTouchSampleTime;
      if(seconds<=0 || sample<=0) return m_htf_lbs[k].entryTriggerTime;
      return (datetime)MathMax(m_htf_lbs[k].entryTriggerTime,sample-sample%seconds-1);
     }

   int OutermostLB(int k,datetime now)
     {
      if(!CMarcoLBStack::enabled) return k;
      int current=k;
      double pip=GetPipSize(m_symbol),spread=EntryFilterSpread();
      for(int hop=0;hop<m_htf_lb_count;hop++)
        {
         int next=-1; double nearest=DBL_MAX;
         for(int j=0;j<m_htf_lb_count;j++)
           {
            if(j==current || m_htf_lbs[j].isBullish!=m_htf_lbs[k].isBullish ||
               !m_htf_lbs[j].sourceActive || m_htf_lbs[j].isMitigated || m_htf_lbs[j].touchCount>0 ||
               m_htf_lbs[j].entryTriggerTime<=0 ||
               m_htf_lbs[j].entryTriggerTime+PeriodSeconds(m_tradeTF)>now) continue;
            double gap=0;
            if(!CMarcoLBStack::Next(m_htf_lbs[k].isBullish,m_htf_lbs[current].zoneLow,m_htf_lbs[current].zoneHigh,
                                    m_htf_lbs[j].zoneLow,m_htf_lbs[j].zoneHigh,m_slBufferPips,pip,gap,spread)) continue;
            // Visit the nearest outward boundary first, so chained neighbours
            // remain discoverable independently of registry order.
            double step=MathAbs((m_htf_lbs[k].isBullish ? m_htf_lbs[current].zoneLow-m_htf_lbs[j].zoneLow :
                                                       m_htf_lbs[j].zoneHigh-m_htf_lbs[current].zoneHigh));
            if(step<nearest) { nearest=step; next=j; }
           }
         if(next<0) break;
         current=next;
        }
      return current;
     }

   bool StackTouchAllowed(int k,datetime sampleTime,datetime now)
     {
      if(!CMarcoLBStack::enabled) return true;
      int last=OutermostLB(k,now);
      if(last!=k)
        {
         if(m_htf_lbs[k].stackWaitId!=m_htf_lbs[last].id)
            PrintFormat("[LB STACK WAIT] %s setup=%s LB=%s side=%s outermost=%s bounds=[%.8f, %.8f]; waiting for outermost LB's own valid touch and entry conditions.",
                        m_symbol,EnumToString(m_tradeTF),m_htf_lbs[k].id,m_htf_lbs[k].isBullish ? "BUY" : "SELL",
                        m_htf_lbs[last].id,m_htf_lbs[last].zoneLow,m_htf_lbs[last].zoneHigh);
         m_htf_lbs[k].stackWaitId=m_htf_lbs[last].id;
         m_htf_lbs[k].stackBlockedThrough=MathMax(m_htf_lbs[k].stackBlockedThrough,now);
         // Cancel only the pending attempt, never consume the LB/cluster.
         m_htf_lbs[k].setupTouchTime=0; m_htf_lbs[k].setupTouchSampleTime=0;
         m_htf_lbs[k].firstTouchTime=0; m_htf_lbs[k].m1TouchTime=0;
         m_htf_lbs[k].rejectionTouchTime=0; m_htf_lbs[k].rejectionHTFTouchTime=0;
         m_htf_lbs[k].m1PivotTime=0; m_htf_lbs[k].m1PivotPrice=0; m_htf_lbs[k].m1ConfirmTime=0;
         ZeroMemory(m_htf_lbs[k].opposingWait); ZeroMemory(m_htf_lbs[k].pivotEntry); ZeroMemory(m_htf_lbs[k].pivotWatch);
         CMarcoIndEntryFilter::Reset(m_htf_lbs[k].indWait);
         CMarcoOpposingLBEntryFilter::Reset(m_htf_lbs[k].opposingLBWait);
         return false;
        }
      m_htf_lbs[k].stackWaitId="";
      return sampleTime>=m_htf_lbs[k].stackBlockedThrough;
     }

   bool SetupTouched(int k,datetime now)
     {
      return StackTouchAllowed(k,now,now) && m_htf_lbs[k].setupTouchTime>0 && m_htf_lbs[k].setupTouchTime<=now;
     }

   void ObserveSetupTouch(int k,datetime sampleTime,double low,double high,datetime knownAt)
     {
      if((!m_htf_lbs[k].sourceActive && !NearbyPending(k)) || m_htf_lbs[k].entryTriggerTime<=0 ||
         EntryUnavailable(k) ||
         sampleTime<m_htf_lbs[k].entryTriggerTime+PeriodSeconds(m_tradeTF) ||
         knownAt<sampleTime || !CTradeRejection::Intersects(low,high,m_htf_lbs[k].zoneLow,m_htf_lbs[k].zoneHigh)) return;
      if(!StackTouchAllowed(k,sampleTime,knownAt)) return;
      if(m_htf_lbs[k].setupTouchTime>0 && m_htf_lbs[k].setupTouchTime<=knownAt) return;
      if(!SetupTouchSequenceReady(k,sampleTime)) return;
      m_htf_lbs[k].setupTouchTime=knownAt;
      m_htf_lbs[k].setupTouchSampleTime=sampleTime;
      ObserveNearbyInd(k,knownAt);
      PrintFormat("[SETUP LB TOUCH] %s %s LB=%s touch=%s known=%s zone=[%.8f, %.8f]",
                  m_symbol,EnumToString(m_tradeTF),m_htf_lbs[k].id,
                  TimeToString(sampleTime,TIME_DATE|TIME_SECONDS),TimeToString(knownAt,TIME_DATE|TIME_SECONDS),
                  m_htf_lbs[k].zoneLow,m_htf_lbs[k].zoneHigh);
     }

   void ObserveRejectionTouch(int k, datetime sampleBar, double low, double high, datetime knownAt, ENUM_TIMEFRAMES tf)
     {
      if(EntryUnavailable(k) ||
         sampleBar < m_htf_lbs[k].confirmedTime + PeriodSeconds(m_tradeTF)) return;
      if(!CTradeRejection::Intersects(low, high, m_htf_lbs[k].zoneLow, m_htf_lbs[k].zoneHigh)) return;
      ObserveSetupTouch(k,sampleBar,low,high,knownAt);
      if(!SetupTouched(k,knownAt) || sampleBar<=SetupTouchPivotCutoff(k)) return;
      // Independent clocks prevent an HTF catch-up bar from hiding earlier M1 touches.
      if(tf == EntryFrame())
         m_htf_lbs[k].rejectionTouchTime = MathMax(m_htf_lbs[k].rejectionTouchTime, knownAt);
      else
         m_htf_lbs[k].rejectionHTFTouchTime = MathMax(m_htf_lbs[k].rejectionHTFTouchTime, knownAt);
     }


   bool NearbyPending(int k)
     { return CMarcoNearbyIndWait::Pending(m_htf_lbs[k].opposingWait,m_htf_lbs[k].touchCount); }

   bool EntryUnavailable(int k)
     {
      return m_htf_lbs[k].touchCount>0 || m_htf_lbs[k].opposingWait.nearbyFailed ||
             (m_htf_lbs[k].isMitigated && !NearbyPending(k));
     }

   bool ObserveNearbyInd(int k,datetime now)
     {
      if(!m_applyEntryPolicyToPreventionExits || !SetupTouched(k,now)) return true;
      SMarcoOpposingEntryWait state=m_htf_lbs[k].opposingWait;
      state.entryFrame=(int)EntryFrame();
      if(state.nearbyFailed || state.nearbyMitigated>0 || (state.nearbyChecked && !state.nearbyArmed)) return true;
      datetime closedThrough=now-now%PeriodSeconds(EntryFrame());
      if(state.nearbyChecked && state.nearbyCheckedBar==closedThrough) return true;
      if(!EnsureMomentumContexts(now) || m1LBContext==NULL) return false;
      if(!state.nearbyArmed && (!m_htf_lbs[k].sourceActive ||
         CTradeRejection::Used(m_htf_lbs[k].touchCount,m_htf_lbs[k].isMitigated))) return true;
      bool bull=m_htf_lbs[k].isBullish;
      datetime touch=state.nearbyArmed ? state.nearbyTouch : m_htf_lbs[k].setupTouchSampleTime;
      double boundary=state.nearbyArmed ? state.nearbyBoundary : (bull ? m_htf_lbs[k].zoneLow : m_htf_lbs[k].zoneHigh);
      double distance=state.nearbyDistance;
      if(!state.nearbyArmed && !CMarcoSLBuffer::Distance(m_slBufferPips,GetPipSize(m_symbol),boundary,distance)) return false;
      int matches=0,pending=0; datetime mitigated=0;
      m1LBContext.rawExitHistory.NearbyIndStatus(bull,boundary,distance,touch,now,matches,pending,mitigated);
      if(m_tradeTF!=EntryFrame())
         m_htfRawExit.NearbyIndStatus(bull,boundary,distance,touch,now,matches,pending,mitigated);
      for(int i=0;i<m_momentumContexts.Count();i++)
        {
         CMarcoMomentumContext *context=m_momentumContexts.At(i);
         context.history.NearbyIndStatus(bull,boundary,distance,touch,now,matches,pending,mitigated);
        }
      state.nearbyChecked=true; state.nearbyCheckedBar=closedThrough;
      if(CMarcoNearbyIndWait::Arm(state,touch,boundary,distance,matches))
        {
         state.since=touch;
         PrintFormat("[NEARBY LIKE IND WAIT] %s setup=%s LB=%s side=%s touch=%s boundary=%.8f distance=%.8f matching_IND=%d; mitigation then two adjacent entry-TF structures; original LB mitigation permitted for this attempt only.",
                     m_symbol,EnumToString(m_tradeTF),m_htf_lbs[k].id,bull ? "BUY" : "SELL",
                     TimeToString(touch,TIME_DATE|TIME_SECONDS),boundary,distance,matches);
        }
      if(state.nearbyArmed && matches>0 && pending==0 && mitigated>touch)
        {
         state.nearbyMitigated=mitigated; state.since=mitigated;
         state.momentumTouch=mitigated;
         ZeroMemory(state.momentumFirst); state.momentumConfirmTime=0; state.momentumConfirmAvailable=0;
         // Add any stronger opposing formation that developed during mitigation;
         // do not erase the stronger requirement already frozen at the touch.
         CMarcoOpposingEntryWait::ConsiderMomentum(state,m1LBContext.rawExitHistory,m1LBContext.rawExitHistory,EntryFrame(),bull);
         CMarcoOpposingEntryWait::ConsiderMomentum(state,m_htfRawExit,m1LBContext.rawExitHistory,m_tradeTF,bull);
         for(int i=0;i<m_momentumContexts.Count();i++)
           {
            CMarcoMomentumContext *context=m_momentumContexts.At(i);
            CMarcoOpposingEntryWait::ConsiderMomentum(state,context.history,m1LBContext.rawExitHistory,context.tf,bull);
           }
         PrintFormat("[NEARBY LIKE IND MITIGATED] %s setup=%s LB=%s available=%s; waiting for two adjacent like M1 structures.",
                     m_symbol,EnumToString(m_tradeTF),m_htf_lbs[k].id,TimeToString(mitigated,TIME_DATE|TIME_SECONDS));
        }
      m_htf_lbs[k].opposingWait=state;
      return true;
     }

   bool EnsureMomentumContexts(datetime now)
     {
      if(!m_applyEntryPolicyToPreventionExits) return true;
      return m_momentumContexts.Advance(now);
     }

   CTradeRejectionHistory *MomentumHistory(ENUM_TIMEFRAMES tf)
     {
      if(tf==EntryFrame()) return m1LBContext==NULL ? NULL : GetPointer(m1LBContext.rawExitHistory);
      if(tf==m_tradeTF) return GetPointer(m_htfRawExit);
      CMarcoMomentumContext *context=m_momentumContexts.Find(tf);
      return context==NULL ? NULL : GetPointer(context.history);
     }

   ZigZag *MomentumZigZag(const SMarcoOpposingEntryWait &state)
     {
      ENUM_TIMEFRAMES tf=CMarcoOpposingEntryWait::ConfirmationTF(state);
      if(tf==EntryFrame()) return zzEntry;
      if(tf==m_tradeTF) return m_sim.zzHtf;
      CMarcoMomentumContext *context=m_momentumContexts.Find(tf);
      return context==NULL ? NULL : context.zz;
     }

   bool CaptureEntryMomentum(int k,datetime now)
     {
      if(!EnsureMomentumContexts(now) || m1LBContext==NULL) return false;
      datetime touch=m_htf_lbs[k].setupTouchSampleTime;
      SMarcoOpposingEntryWait state=m_htf_lbs[k].opposingWait;
      state.entryFrame=(int)EntryFrame();
      if(state.nearbyMitigated>0) return true;
      if(state.nearbyMitigated>0) return true;
      if(touch<=0 || (state.momentumTouch>0 && state.momentumTouch<=touch)) return true;
      CMarcoOpposingEntryWait::CaptureMomentum(state,m1LBContext.rawExitHistory,m_htfRawExit,m_tradeTF,
                                             m_htf_lbs[k].isBullish,touch,EntryFrame());
      for(int i=0;i<m_momentumContexts.Count();i++)
        {
         CMarcoMomentumContext *context=m_momentumContexts.At(i);
         CMarcoOpposingEntryWait::ConsiderMomentum(state,context.history,m1LBContext.rawExitHistory,context.tf,m_htf_lbs[k].isBullish);
        }
      m_htf_lbs[k].opposingWait=state;
      if(state.momentumCount>3)
         PrintFormat("[MOMENTUM WAIT] %s setup=%s LB=%s touch=%s side=%s selected=%s linked_count=%d; first pro-position BOS/CHoCH on selected TF, then a later entry-TF BOS/CHoCH; SL=first protected low/high.",
                     m_symbol,EnumToString(m_tradeTF),m_htf_lbs[k].id,TimeToString(touch,TIME_DATE|TIME_SECONDS),
                     m_htf_lbs[k].isBullish ? "BUY" : "SELL",EnumToString((ENUM_TIMEFRAMES)state.momentumTF),state.momentumSelectedCount);
      return true;
     }

   bool MomentumReady(SMarcoOpposingEntryWait &state,bool bull,datetime now,double low,double high,double buffer,SRejectionEvent &event)
     {
      ENUM_TIMEFRAMES tf=CMarcoOpposingEntryWait::ConfirmationTF(state);
      CTradeRejectionHistory *history=MomentumHistory(tf);
      if(history==NULL || m1LBContext==NULL) return false;
      if(state.nearbyArmed) return CMarcoNearbyIndWait::Ready(state,m1LBContext.rawExitHistory,history,tf,bull,now,event);
      return CMarcoOpposingEntryWait::Ready(state,m1LBContext.rawExitHistory,history,tf,bull,now,low,high,buffer,event);
     }

   bool FailedMomentumEntry(SMarcoTPPlan &plan,datetime opened,datetime now,double price,SMarcoSequenceSignal &signal)
     {
      ENUM_TIMEFRAMES tf=(ENUM_TIMEFRAMES)(plan.reversalEntryTF>0 ? plan.reversalEntryTF : (int)EntryFrame());
      CTradeRejectionHistory *history=MomentumHistory(tf);
      if(history==NULL) return false;
      return CMarcoOpposingEntryWait::FailedEntry(history,plan,opened,now,price,signal,tf);
     }

   void ObserveOpposingEntry(int k,datetime sampleBar,double low,double high,datetime now,ENUM_TIMEFRAMES tf)
     {
      ObserveSetupTouch(k,sampleBar,low,high,now);
      if(!SetupTouched(k,now) || !ObserveNearbyInd(k,now)) return;
      if(!m_applyEntryPolicyToPreventionExits || (!m_htf_lbs[k].sourceActive && !NearbyPending(k)) ||
         EntryUnavailable(k) ||
         m_htf_lbs[k].entryTriggerTime<=0 ||
         sampleBar<m_htf_lbs[k].entryTriggerTime+PeriodSeconds(m_tradeTF)) return;
      double buffer=m_slBufferPips*GetPipSize(m_symbol);
      if(!CaptureEntryMomentum(k,now)) return;
      SMarcoOpposingEntryWait state=m_htf_lbs[k].opposingWait;
      state.entryFrame=(int)EntryFrame();
      if(state.waiting && now<state.since) return;
      // Observe each closed entry-TF event even when a separate entry filter is still
      // waiting. Preserve the first CHoCH pivot while its successor develops.
      if(state.waiting && m1LBContext!=NULL)
        {
         SRejectionEvent pending;
         MomentumReady(state,m_htf_lbs[k].isBullish,
               now,m_htf_lbs[k].zoneLow,m_htf_lbs[k].zoneHigh,buffer,pending);
         m_htf_lbs[k].opposingWait=state;
        }
      // A reversal may close beyond the band after its swing formed inside it.
      // Retain this wait while the setup is valid; Resolve checks that exact swing.
      if(state.waiting || !CTradeRejection::Intersects(low,high,m_htf_lbs[k].zoneLow-buffer,m_htf_lbs[k].zoneHigh+buffer)) return;
      bool armed=false;
      if(tf==EntryFrame() && m1LBContext!=NULL)
         armed=CMarcoOpposingEntryWait::Begin(state,m1LBContext.rawExitHistory,m_htf_lbs[k].isBullish,now,EntryFrame());
      else if(tf==m_tradeTF)
         armed=CMarcoOpposingEntryWait::Begin(state,m_htfRawExit,m_htf_lbs[k].isBullish,now,m_tradeTF);
      if(!armed) return;
      m_htf_lbs[k].opposingWait=state;
      ZeroMemory(m_htf_lbs[k].pivotEntry); ZeroMemory(m_htf_lbs[k].pivotWatch);
      m_htf_lbs[k].m1PivotTime=0; m_htf_lbs[k].m1PivotPrice=0; m_htf_lbs[k].m1ConfirmTime=0;
      PrintFormat("[OPPOSING LB WAIT] %s %s LB=%s source=%s opposing=%s since=%s; awaiting fresh M1 %s with swing inside setup+SL-buffer.",
                  m_symbol,EnumToString(m_tradeTF),m_htf_lbs[k].id,EnumToString((ENUM_TIMEFRAMES)state.sourceTF),
                  state.sourceId,TimeToString(now,TIME_DATE|TIME_SECONDS),m_htf_lbs[k].isBullish ? "BL-CHoCH" : "BR-CHoCH");
     }

   // Reconstruct a closed entry-TF candle using the simulator's existing OHLC path.
   // Consult pre-candle histories so a touch before its closing CHoCH is not lost.
   void ObserveOpposingEntryBar(int k,datetime barTime,double open,double high,double low,double close)
     {
      if(m_htf_lbs[k].opposingWait.since>barTime) return;
      double prices[4]; prices[0]=open; prices[1]=close>=open ? low : high;
      prices[2]=close>=open ? high : low; prices[3]=close;
      double buffer=m_slBufferPips*GetPipSize(m_symbol);
      // Follow the actual boundary crossing before enabling entry rules.
      double bottom=m_htf_lbs[k].zoneLow,top=m_htf_lbs[k].zoneHigh;
      for(int p=0;p<4;p++)
        {
         if(p>0 && (prices[p-1]<bottom || prices[p-1]>top) &&
            MathMin(prices[p-1],prices[p])<=top && MathMax(prices[p-1],prices[p])>=bottom)
           {
            double crossing=prices[p-1]<bottom ? bottom : top;
            ObserveOpposingEntry(k,barTime,crossing,crossing,barTime,m_tradeTF);
            ObserveOpposingEntry(k,barTime,crossing,crossing,barTime,EntryFrame());
           }
         ObserveOpposingEntry(k,barTime,prices[p],prices[p],barTime,m_tradeTF);
         ObserveOpposingEntry(k,barTime,prices[p],prices[p],barTime,EntryFrame());
        }
     }

   bool ResolveOpposingEntry(int k,datetime now,double executionPrice,SRejectionEvent &event)
     {
      if(!SetupTouched(k,now) || !ObserveNearbyInd(k,now)) return false;
      if(!m_applyEntryPolicyToPreventionExits || m1LBContext==NULL || zzEntry==NULL ||
         (!m_htf_lbs[k].sourceActive && !NearbyPending(k)) || EntryUnavailable(k)) return false;
      double buffer=m_slBufferPips*GetPipSize(m_symbol);
      if(!MomentumReady(m_htf_lbs[k].opposingWait,
            m_htf_lbs[k].isBullish,now,m_htf_lbs[k].zoneLow,m_htf_lbs[k].zoneHigh,buffer,event) ||
         CMarcoOpposingEntryWait::EntryBar(m_htf_lbs[k].opposingWait,event)!=m_last_entry_bar ||
         !MathIsValidNumber(executionPrice) || executionPrice<=0) return false;
      ZigZag* pivotZZ=MomentumZigZag(m_htf_lbs[k].opposingWait);
      if(pivotZZ==NULL) return false;
      // Confirm the exact swing still exists; do not enter on a replaced pivot.
      for(int p=pivotZZ.pivots.Total()-1;p>=0;p--)
        {
         Pivot* pivot=(Pivot*)pivotZZ.pivots.At(p);
         if(pivot==NULL || pivot==pivotZZ.projection || pivot.end==NULL || StringFind(pivot.ln,"ZZ_Proj")>=0) continue;
         if(pivot.isHigh==m_htf_lbs[k].isBullish || pivot.end.time!=event.originTime) continue;
         return MathAbs(pivot.end.price-event.originPrice)<=SymbolInfoDouble(m_symbol,SYMBOL_POINT)*0.1;
        }
      return false;
     }

   bool CheckChochRejection(int k, datetime now, ZigZag* zz, ENUM_TIMEFRAMES tf,
                            CTradeRejectionHistory &history, bool diagnostics = false)
     {
      if(!SetupTouched(k,now)) return false;
      if(m_applyEntryPolicyToPreventionExits && m_htf_lbs[k].opposingWait.required) return false;
      datetime touch = tf == EntryFrame() ? m_htf_lbs[k].rejectionTouchTime : m_htf_lbs[k].rejectionHTFTouchTime;
      if(zz == NULL)
        {
         if(diagnostics) Print("[CHOCH AUDIT] decision=ALLOW reason=MISSING_ZIGZAG_CONTEXT");
         return false;
        }
      if(!diagnostics && (touch == 0 ||
         EntryUnavailable(k))) return false;
      // In M1 entry mode the actual touching leg belongs to M1. The history below
      // still belongs to tf (LB TF or M1); an unconfirmed LB-TF swing must not bypass it.
      ZigZag* legZZ = (m_entryTF != ENTRY_TF_LB && zzEntry != NULL) ? zzEntry : zz;
      ENUM_TIMEFRAMES legTF = (m_entryTF != ENTRY_TF_LB && zzEntry != NULL) ? EntryFrame() : tf;
      datetime legTouch = (m_entryTF != ENTRY_TF_LB && m_htf_lbs[k].m1TouchTime > 0) ?
                          m_htf_lbs[k].m1TouchTime : touch;
      datetime selectedPivot = (m_entryTF != ENTRY_TF_LB && m_htf_lbs[k].m1ConfirmTime > 0) ?
                               m_htf_lbs[k].m1PivotTime : 0;
      datetime origin = 0, legEnd = 0;
      for(int p = legZZ.pivots.Total()-1; p >= 0; p--)
        {
         Pivot* pv = (Pivot*)legZZ.pivots.At(p);
         if(pv == NULL || pv == legZZ.projection || pv.end == NULL || StringFind(pv.ln, "ZZ_Proj") >= 0) continue;
         if(selectedPivot > 0 && pv.end.time != selectedPivot) continue;
         if(diagnostics)
            PrintFormat("[CHOCH AUDIT] source=%s leg_tf=%s latest_pivot=%s is_high=%s leg_start=%s",
                        EnumToString(tf), EnumToString(legTF), TimeToString(pv.end.time, TIME_DATE|TIME_SECONDS), pv.isHigh ? "true" : "false",
                        pv.start == NULL ? "none" : TimeToString(pv.start.time, TIME_DATE|TIME_SECONDS));
         if(pv.isHigh == m_htf_lbs[k].isBullish)
            origin = pv.end.time;
         // M1 confirmation may close several candles after the touch; retain its selected leg.
         else if(pv.start != NULL &&
                 ((m_entryTF != ENTRY_TF_LB && (selectedPivot > 0 ||
                   pv.end.time >= legTouch - legTouch % PeriodSeconds(legTF))) ||
                  (m_entryTF == ENTRY_TF_LB && pv.end.time + PeriodSeconds(tf) >= touch)))
           { origin = pv.start.time; legEnd = pv.end.time; }
         break;
        }
      STradeRejection result = history.OpposingChoch(m_htf_lbs[k].isBullish, origin, legEnd,
                        touch, now, tf, m_slBufferPips * GetPipSize(m_symbol), diagnostics);
      // Entry audit is read-only, including when the setup has already been consumed.
      if(diagnostics) return result.action == TRADE_RETIRE_ZONE;
      if(result.action != TRADE_RETIRE_ZONE) return false;
      if(m_applyEntryPolicyToPreventionExits)
        {
         m_htf_lbs[k].opposingWait.required=true; m_htf_lbs[k].opposingWait.waiting=true;
         m_htf_lbs[k].opposingWait.since=now; m_htf_lbs[k].opposingWait.sourceEvent=result.eventTime;
         m_htf_lbs[k].opposingWait.sourceTF=(int)tf; m_htf_lbs[k].opposingWait.sourceId=result.opposingId;
         ZeroMemory(m_htf_lbs[k].pivotEntry); ZeroMemory(m_htf_lbs[k].pivotWatch);
         m_htf_lbs[k].m1PivotTime=0; m_htf_lbs[k].m1PivotPrice=0; m_htf_lbs[k].m1ConfirmTime=0;
         PrintFormat("[OPPOSING LB WAIT] %s %s LB=%s opposing=%s; retirement replaced by M1 CHoCH wait.",
                     m_symbol,EnumToString(m_tradeTF),m_htf_lbs[k].id,result.opposingId);
         return true;
        }
      m_htf_lbs[k].opposingRejectedAt=now;
      s_clusters.RejectOpposing(m_symbol,(int)m_tradeTF,m_htf_lbs[k].id,now);
      CTradeRejection::Retire(m_htf_lbs[k].touchCount, m_htf_lbs[k].isMitigated, m_htf_lbs[k].mitigationTime, now);
      m_htf_lbs[k].m1PivotTime = 0; m_htf_lbs[k].m1PivotPrice = 0.0; m_htf_lbs[k].m1ConfirmTime = 0;
      PrintFormat("[TRADE REJECTED] %s %s LB=%s reason=OPPOSING_STRUCTURE_LB source=%s opposing=%s event=%s at=%s",
                  m_symbol, EnumToString(m_tradeTF), m_htf_lbs[k].id, EnumToString(result.sourceTF),
                  result.opposingId, TimeToString(result.eventTime, TIME_DATE|TIME_SECONDS), TimeToString(now, TIME_DATE|TIME_SECONDS));
      return true;
     }

   void AuditChochTouches(datetime barTime, double low, double high, datetime available,
                           ZigZag* zz, ENUM_TIMEFRAMES tf, CTradeRejectionHistory &history)
     {
      for(int k = 0; k < m_htf_lb_count; k++)
        {
         ObserveRejectionTouch(k, barTime, low, high, available, tf);
         // Policy waits are observed on the M1 path and executable quotes.
         // An HTF close processed first must not predate/overwrite an M1 touch
         // within that candle, or expose its new structure to earlier M1 bars.
         if(!m_applyEntryPolicyToPreventionExits)
            CheckChochRejection(k, available, zz, tf, history);
        }
     }

   bool              BlockM1OpposingLeg(int k, datetime now)
     {
      if(m_applyEntryPolicyToPreventionExits && m_htf_lbs[k].opposingWait.required) return true;
      if(m_entryTF == ENTRY_TF_LB || m1LBContext == NULL || zzEntry == NULL ||
         m_htf_lbs[k].m1TouchTime == 0 || now < m_htf_lbs[k].m1TouchTime)
         return false;
      if(EntryUnavailable(k))
         return true;
      datetime touchMinute = m_htf_lbs[k].m1TouchTime - m_htf_lbs[k].m1TouchTime % PeriodSeconds(EntryFrame());
      datetime originTime = 0;
      double originPrice = 0.0;
      bool isBull = m_htf_lbs[k].isBullish;
      for(int p = zzEntry.pivots.Total() - 1; p >= 0; p--)
        {
         Pivot* pv = (Pivot*)zzEntry.pivots.At(p);
         if(pv == NULL || pv == zzEntry.projection || pv.end == NULL ||
            StringFind(pv.ln, "ZZ_Proj") >= 0)
            continue;
         // If already latched, inspect that exact entry leg, not a subsequent leg.
         if(m_htf_lbs[k].m1ConfirmTime != 0 && pv.end.time != m_htf_lbs[k].m1PivotTime)
            continue;
         if(pv.isHigh == isBull)
           {
            // Incoming low/high is not confirmed yet: the latest opposite pivot is its origin.
            originTime = pv.end.time;
            originPrice = pv.end.price;
           }
         else if(pv.end.time >= touchMinute && pv.start != NULL && pv.start.time < pv.end.time)
           {
            originTime = pv.start.time;
            originPrice = pv.start.price;
           }
         break;
        }
      if(originTime == 0)
         return false;
      string opposingId;
      if(!m1LBContext.FindOpposingOrigin(isBull, originTime, originPrice, now,
                                        m_slBufferPips * GetPipSize(m_symbol), opposingId))
         return false;
      m_htf_lbs[k].opposingRejectedAt=now;
      s_clusters.RejectOpposing(m_symbol,(int)m_tradeTF,m_htf_lbs[k].id,now);
      CTradeRejection::Retire(m_htf_lbs[k].touchCount, m_htf_lbs[k].isMitigated, m_htf_lbs[k].mitigationTime, now);
      m_htf_lbs[k].m1PivotTime = 0;
      m_htf_lbs[k].m1PivotPrice = 0.0;
      m_htf_lbs[k].m1ConfirmTime = 0;
      PrintFormat("[M1 OPPOSING LB BLOCK] %s %s LB=%s opposing=%s origin=%s price=%.8f blocked=%s touches=%d",
                  m_symbol, EnumToString(m_tradeTF), m_htf_lbs[k].id, opposingId,
                  TimeToString(originTime, TIME_DATE|TIME_SECONDS), originPrice,
                  TimeToString(now, TIME_DATE|TIME_SECONDS), m_htf_lbs[k].touchCount);
      return true;
     }

   bool CheckOpposingLBWaitBoundary(int k, datetime now, double low, double high)
     {
      if(NearbyPending(k)) return false;
      if(!SetupTouched(k,now)) return false;
      if(EntryUnavailable(k)) return false;
      if(!CMarcoOpposingLBEntryFilter::Broken(m_htf_lbs[k].opposingLBWait,m_htf_lbs[k].isBullish,
                                       low,high,m_htf_lbs[k].zoneLow,m_htf_lbs[k].zoneHigh)) return false;
      CTradeRejection::Retire(m_htf_lbs[k].touchCount,m_htf_lbs[k].isMitigated,m_htf_lbs[k].mitigationTime,now);
      PrintFormat("[M1 OPPOSING LB WAIT CANCELLED] %s %s LB=%s: setup outer boundary breached.",
                  m_symbol,EnumToString(m_tradeTF),m_htf_lbs[k].id);
      return true;
     }

   bool OpposingLBEntryReady(int k, datetime pivot, double price, datetime available, datetime now)
     {
      if(!CMarcoOpposingLBEntryFilter::Enabled() || !m_htf_lbs[k].opposingLBWait.waiting) return true;
      if(m_entryTF != ENTRY_TF_LB || (m_applyEntryPolicyToPreventionExits && m_htf_lbs[k].opposingWait.required))
         return m1LBContext!=NULL && m1LBContext.opposingLBEntry.Ready(m_htf_lbs[k].opposingLBWait,
                   m_htf_lbs[k].isBullish,pivot,price,available,m_htf_lbs[k].zoneLow,m_htf_lbs[k].zoneHigh,now);
      return m_setupOpposingLBEntry.Ready(m_htf_lbs[k].opposingLBWait,m_htf_lbs[k].isBullish,
                   pivot,price,available,m_htf_lbs[k].zoneLow,m_htf_lbs[k].zoneHigh,now);
     }

   // Use the same spread model as simulated execution, never a fresh terminal quote.
   double EntryFilterSpread() { return MathMax(0.0,m_sim.spreadVal); }

   bool SkipOpposingLBPivot(int k, datetime pivot, double price, datetime available)
     {
      if(!SetupTouched(k,available)) return false;
      if(!CMarcoOpposingLBEntryFilter::CheckPivot() || pivot<=0) return false;
      bool bull=m_htf_lbs[k].isBullish, blocked=false;
      ENUM_TIMEFRAMES entryTF=(m_entryTF != ENTRY_TF_LB ||
         (m_applyEntryPolicyToPreventionExits && m_htf_lbs[k].opposingWait.required)) ? EntryFrame() : m_tradeTF;
      double spread=EntryFilterSpread();
      string id="";
      if(m_setupOpposingLBEntry.SkipPivot(m_htf_lbs[k].opposingLBWait,bull,pivot,price,available,id,entryTF,spread))
        {
         blocked=true;
         PrintFormat("[OPPOSING LB PIVOT WAIT] %s setup=%s source=%s OPPOSING LB=%s pivot=%s price=%.8f",
                     m_symbol,EnumToString(m_tradeTF),EnumToString(m_tradeTF),id,
                     TimeToString(pivot,TIME_DATE|TIME_SECONDS),price);
        }
      // Same timeframe is checked once. Both blockers contribute to the wait bounds.
      if(entryTF!=m_tradeTF && m1LBContext!=NULL &&
         m1LBContext.opposingLBEntry.SkipPivot(m_htf_lbs[k].opposingLBWait,bull,pivot,price,available,id,entryTF,spread))
        {
         blocked=true;
         PrintFormat("[OPPOSING LB PIVOT WAIT] %s setup=%s source=%s OPPOSING LB=%s pivot=%s price=%.8f",
                     m_symbol,EnumToString(m_tradeTF),EnumToString(entryTF),id,
                     TimeToString(pivot,TIME_DATE|TIME_SECONDS),price);
        }
      return blocked;
     }

   bool SkipOpposingLBEntryPrice(int k, datetime now, double entry, datetime pivot=0, datetime confirmed=0)
     {
      if(!SetupTouched(k,now)) return false;
      if(!CMarcoOpposingLBEntryFilter::CheckPrice()) return false;
      bool bull=m_htf_lbs[k].isBullish, blocked=false;
      bool reversalEntry=m_applyEntryPolicyToPreventionExits && m_htf_lbs[k].opposingWait.required;
      bool useM1=reversalEntry || m_entryTF != ENTRY_TF_LB;
      if(!reversalEntry && m_entryTF != ENTRY_TF_LB)
        { pivot=m_htf_lbs[k].m1PivotTime; confirmed=m_htf_lbs[k].m1ConfirmTime; }
      double spread=EntryFilterSpread();
      string id="";
      m_setupOpposingLBEntry.Audit(m_symbol,m_tradeTF,bull,now,entry,m_tradeTF,spread);
      if(m_setupOpposingLBEntry.SkipPrice(m_htf_lbs[k].opposingLBWait,bull,pivot,confirmed,now,entry,id,spread))
        {
         blocked=true;
         PrintFormat("[OPPOSING LB PRICE WAIT] %s setup=%s source=%s OPPOSING LB=%s entry=%.8f",
                     m_symbol,EnumToString(m_tradeTF),EnumToString(m_tradeTF),id,entry);
        }
      if(useM1 && m_tradeTF!=EntryFrame() && m1LBContext!=NULL)
        {
         m1LBContext.opposingLBEntry.Audit(m_symbol,m_tradeTF,bull,now,entry,EntryFrame(),spread);
         if(m1LBContext.opposingLBEntry.SkipPrice(m_htf_lbs[k].opposingLBWait,bull,pivot,confirmed,now,entry,id,spread))
           {
            blocked=true;
            PrintFormat("[OPPOSING LB PRICE WAIT] %s setup=%s source=%s OPPOSING LB=%s entry=%.8f",
                        m_symbol,EnumToString(m_tradeTF),EnumToString(EntryFrame()),id,entry);
           }
        }
      if(!blocked) return false;
      PrintFormat("[OPPOSING LB WAIT] %s setup=%s LB=%s: waiting for a new %s CHoCH and pivot beyond blocking OPPOSING LBs.",
                  m_symbol,EnumToString(m_tradeTF),m_htf_lbs[k].id,
                  EnumToString(useM1 ? EntryFrame() : m_tradeTF));
      m_htf_lbs[k].m1PivotTime=0; m_htf_lbs[k].m1PivotPrice=0; m_htf_lbs[k].m1ConfirmTime=0;
      if(useM1 && m1LBContext!=NULL)
         CheckOpposingLBWaitBoundary(k,now,m1LBContext.opposingLBEntry.lastLow,m1LBContext.opposingLBEntry.lastHigh);
      else CheckOpposingLBWaitBoundary(k,now,m_setupOpposingLBEntry.lastLow,m_setupOpposingLBEntry.lastHigh);
      return true;
     }

   bool EntryZoneWaiting(int k)
     { return (CMarcoIndEntryFilter::Enabled() && m_htf_lbs[k].indWait.waiting) ||
              (CMarcoOpposingLBEntryFilter::Enabled() && m_htf_lbs[k].opposingLBWait.waiting); }

   bool CheckIndWaitBoundary(int k, datetime now, double low, double high)
     {
      if(NearbyPending(k)) return false;
      if(CheckOpposingLBWaitBoundary(k,now,low,high)) return true;
      if(!SetupTouched(k,now)) return false;
      if(EntryUnavailable(k)) return false;
      if(!CMarcoIndEntryFilter::Broken(m_htf_lbs[k].indWait,m_htf_lbs[k].isBullish,
                                       low,high,m_htf_lbs[k].zoneLow,m_htf_lbs[k].zoneHigh)) return false;
      CTradeRejection::Retire(m_htf_lbs[k].touchCount,m_htf_lbs[k].isMitigated,m_htf_lbs[k].mitigationTime,now);
      PrintFormat("[M1 IND WAIT CANCELLED] %s %s LB=%s: setup outer boundary breached.",
                  m_symbol,EnumToString(m_tradeTF),m_htf_lbs[k].id);
      return true;
     }

   // Snapshot existing setup-TF results; do not run another calculation engine.
   void CaptureSetupIndContext(CInducementLogic* ind, CMarketStructure* ms,
                               datetime available, double low, double high)
     {
      if(!CMarcoIndEntryFilter::Enabled()) return;
      m_setupIndEntry.Begin(low,high);
      for(int z=0;z<ind.m_zones.Total();z++)
        {
         CInducementZone* zone=(CInducementZone*)ind.m_zones.At(z);
         if(zone!=NULL && zone.isInducement && !zone.isMitigated)
            m_setupIndEntry.Zone(zone.id,zone.isBullish,zone.zoneLow,zone.zoneHigh,available);
        }
      m_setupIndEntry.End(available);
      int n=ms.all_event_names.Total();
      for(int e=MathMax(0,n-3);e<n;e++)
         m_setupIndEntry.Observe(ms.all_event_names.At(e),(datetime)ms.all_event_times.At(e),available);
     }

   bool IndEntryReady(int k, datetime pivot, double price, datetime available, datetime now)
     {
      if(!OpposingLBEntryReady(k,pivot,price,available,now)) return false;
      if(!CMarcoIndEntryFilter::Enabled() || !m_htf_lbs[k].indWait.waiting) return true;
      if(m_entryTF != ENTRY_TF_LB || (m_applyEntryPolicyToPreventionExits && m_htf_lbs[k].opposingWait.required))
         return m1LBContext!=NULL && m1LBContext.indEntry.Ready(m_htf_lbs[k].indWait,
                   m_htf_lbs[k].isBullish,pivot,price,available,m_htf_lbs[k].zoneLow,m_htf_lbs[k].zoneHigh,now);
      return m_setupIndEntry.Ready(m_htf_lbs[k].indWait,m_htf_lbs[k].isBullish,
                   pivot,price,available,m_htf_lbs[k].zoneLow,m_htf_lbs[k].zoneHigh,now);
     }

   bool SkipIndPivot(int k, datetime pivot, double price, datetime available)
     {
      if(SkipOpposingLBPivot(k,pivot,price,available)) return true;
      if(!CMarcoIndEntryFilter::CheckPivot() || pivot<=0) return false;
      bool bull=m_htf_lbs[k].isBullish, blocked=false;
      ENUM_TIMEFRAMES entryTF=(m_entryTF != ENTRY_TF_LB ||
         (m_applyEntryPolicyToPreventionExits && m_htf_lbs[k].opposingWait.required)) ? EntryFrame() : m_tradeTF;
      double spread=EntryFilterSpread();
      string id="";
      if(m_setupIndEntry.SkipPivot(m_htf_lbs[k].indWait,bull,pivot,price,available,id,entryTF,spread))
        {
         blocked=true;
         PrintFormat("[IND PIVOT WAIT] %s setup=%s source=%s IND=%s pivot=%s price=%.8f",
                     m_symbol,EnumToString(m_tradeTF),EnumToString(m_tradeTF),id,
                     TimeToString(pivot,TIME_DATE|TIME_SECONDS),price);
        }
      // Same timeframe is checked once. Both blockers contribute to the wait bounds.
      if(entryTF!=m_tradeTF && m1LBContext!=NULL &&
         m1LBContext.indEntry.SkipPivot(m_htf_lbs[k].indWait,bull,pivot,price,available,id,entryTF,spread))
        {
         blocked=true;
         PrintFormat("[IND PIVOT WAIT] %s setup=%s source=%s IND=%s pivot=%s price=%.8f",
                     m_symbol,EnumToString(m_tradeTF),EnumToString(entryTF),id,
                     TimeToString(pivot,TIME_DATE|TIME_SECONDS),price);
        }
      return blocked;
     }

   bool SkipIndEntryPrice(int k, datetime now, double entry, datetime pivot=0, datetime confirmed=0)
     {
      if(SkipOpposingLBEntryPrice(k,now,entry,pivot,confirmed)) return true;
      if(!CMarcoIndEntryFilter::CheckPrice()) return false;
      bool bull=m_htf_lbs[k].isBullish, blocked=false;
      bool reversalEntry=m_applyEntryPolicyToPreventionExits && m_htf_lbs[k].opposingWait.required;
      bool useM1=reversalEntry || m_entryTF != ENTRY_TF_LB;
      if(!reversalEntry && m_entryTF != ENTRY_TF_LB)
        { pivot=m_htf_lbs[k].m1PivotTime; confirmed=m_htf_lbs[k].m1ConfirmTime; }
      double spread=EntryFilterSpread();
      string id="";
      m_setupIndEntry.Audit(m_symbol,m_tradeTF,bull,now,entry,m_tradeTF,spread);
      if(m_setupIndEntry.SkipPrice(m_htf_lbs[k].indWait,bull,pivot,confirmed,now,entry,id,spread))
        {
         blocked=true;
         PrintFormat("[IND PRICE WAIT] %s setup=%s source=%s IND=%s entry=%.8f",
                     m_symbol,EnumToString(m_tradeTF),EnumToString(m_tradeTF),id,entry);
        }
      if(useM1 && m_tradeTF!=EntryFrame() && m1LBContext!=NULL)
        {
         m1LBContext.indEntry.Audit(m_symbol,m_tradeTF,bull,now,entry,EntryFrame(),spread);
         if(m1LBContext.indEntry.SkipPrice(m_htf_lbs[k].indWait,bull,pivot,confirmed,now,entry,id,spread))
           {
            blocked=true;
            PrintFormat("[IND PRICE WAIT] %s setup=%s source=%s IND=%s entry=%.8f",
                        m_symbol,EnumToString(m_tradeTF),EnumToString(EntryFrame()),id,entry);
           }
        }
      if(!blocked) return false;
      PrintFormat("[IND WAIT] %s setup=%s LB=%s: waiting for a new %s CHoCH and pivot beyond blocking INDs.",
                  m_symbol,EnumToString(m_tradeTF),m_htf_lbs[k].id,
                  EnumToString(useM1 ? EntryFrame() : m_tradeTF));
      m_htf_lbs[k].m1PivotTime=0; m_htf_lbs[k].m1PivotPrice=0; m_htf_lbs[k].m1ConfirmTime=0;
      if(useM1 && m1LBContext!=NULL)
         CheckIndWaitBoundary(k,now,m1LBContext.indEntry.lastLow,m1LBContext.indEntry.lastHigh);
      else CheckIndWaitBoundary(k,now,m_setupIndEntry.lastLow,m_setupIndEntry.lastHigh);
      return true;
     }

   // After an IND rejection, ignore the rejected pivot and require a new
   // entry-TF pivot after the directional CHoCH, still within the setup LB.
   bool GetSetupIndWaitPivot(int k, datetime now, ZigZag* zz,
                             datetime &pivot, double &price, datetime &confirmed)
     {
      pivot=0; price=0; confirmed=0;
      if(zz==NULL) return false;
      for(int p=0;p<zz.pivots.Total() && p<ArraySize(m_pivotConfirmations);p++)
        {
         Pivot* pv=(Pivot*)zz.pivots.At(p);
         if(pv==NULL || pv==zz.projection || StringFind(pv.ln,"ZZ_Proj")>=0 ||
            pv.isHigh==m_htf_lbs[k].isBullish) continue;
         datetime available=m_pivotConfirmations[p].availableTime;
         if(available<=0 || available>now || !IndEntryReady(k,pv.end.time,pv.end.price,available,now)) continue;
         if(confirmed==0 || available<confirmed)
           { pivot=pv.end.time; price=pv.end.price; confirmed=available; }
        }
      return confirmed>0;
     }

   void DiscardPivotEntry(int k, datetime now, string reason)
     {
      if(!m_htf_lbs[k].pivotWatch.invalid && m_htf_lbs[k].pivotWatch.confirmed>0)
         PrintFormat("[PIVOT DISCARDED] %s setup=%s LB=%s pivot=%s price=%.8f at=%s reason=%s; waiting for latest confirmed pivot",
                     m_symbol,EnumToString(m_tradeTF),m_htf_lbs[k].id,
                     TimeToString(m_htf_lbs[k].pivotWatch.pivot,TIME_DATE|TIME_SECONDS),m_htf_lbs[k].pivotWatch.price,
                     TimeToString(now,TIME_DATE|TIME_SECONDS),reason);
      m_htf_lbs[k].pivotWatch.invalid=true;
      ZeroMemory(m_htf_lbs[k].pivotEntry);
      m_htf_lbs[k].m1PivotTime=0; m_htf_lbs[k].m1PivotPrice=0; m_htf_lbs[k].m1ConfirmTime=0;
     }

   bool ObservePivotEntryRange(int k, datetime sampleTime, double low, double high)
     {
      if(!SetupTouched(k,sampleTime)) return false;
      if(!CMarcoPivotEntry::Enabled() || m_htf_lbs[k].entryTriggerTime<=0 ||
         sampleTime<m_htf_lbs[k].entryTriggerTime+PeriodSeconds(m_tradeTF)) return false;
      if(EntryUnavailable(k)) return true;
      bool bull=m_htf_lbs[k].isBullish;
      // A waiting edge entry never receives the SL buffer as extra LB validity.
      if(CTradeRejection::BoundaryBroken(bull,low,high,m_htf_lbs[k].zoneLow,m_htf_lbs[k].zoneHigh,0))
        {
         DiscardPivotEntry(k,sampleTime,"SETUP_LB_MITIGATED");
         CTradeRejection::Retire(m_htf_lbs[k].touchCount,m_htf_lbs[k].isMitigated,m_htf_lbs[k].mitigationTime,sampleTime);
         PrintFormat("[PIVOT WAIT CANCELLED] %s setup=%s LB=%s: setup LB boundary broken at %s",
                     m_symbol,EnumToString(m_tradeTF),m_htf_lbs[k].id,TimeToString(sampleTime,TIME_DATE|TIME_SECONDS));
         return true;
        }
      if(m_htf_lbs[k].pivotWatch.confirmed>0 && sampleTime>=m_htf_lbs[k].pivotWatch.confirmed &&
         (bull ? low<m_htf_lbs[k].pivotWatch.price : high>m_htf_lbs[k].pivotWatch.price))
         DiscardPivotEntry(k,sampleTime,"PIVOT_EXTREME_BROKEN");
      return false;
     }

   bool GetLatestEntryPivot(int k, datetime now, ZigZag* zz, bool m1,
                            datetime &pivot, double &price, datetime &confirmed)
     {
      if(!SetupTouched(k,now)) return false;
      pivot=0; price=0; confirmed=0;
      if(zz==NULL || EntryUnavailable(k)) return false;
      int selected=-1; datetime latest=0, known=0;
      int count=m1 ? ArraySize(m_m1PivotConfirmations) : ArraySize(m_pivotConfirmations);
      for(int p=0;p<zz.pivots.Total() && p<count;p++)
        {
         Pivot* pv=(Pivot*)zz.pivots.At(p);
         if(pv==NULL || pv==zz.projection || StringFind(pv.ln,"ZZ_Proj")>=0 ||
            pv.isHigh==m_htf_lbs[k].isBullish) continue;
         datetime available=m1 ? m_m1PivotConfirmations[p].availableTime : m_pivotConfirmations[p].availableTime;
         datetime at=m1 ? m_m1PivotConfirmations[p].pivotTime : m_pivotConfirmations[p].pivotTime;
         double value=m1 ? m_m1PivotConfirmations[p].price : m_pivotConfirmations[p].price;
         bool high=m1 ? m_m1PivotConfirmations[p].isHigh : m_pivotConfirmations[p].isHigh;
         // The availability record must describe this exact current endpoint.
         if(available<=0 || available>now || at!=pv.end.time || value!=pv.end.price || high!=pv.isHigh) continue;
         if(selected<0 || at>latest || (at==latest && available>known))
           { selected=p; latest=at; known=available; }
        }
      if(selected<0)
        { DiscardPivotEntry(k,now,"NO_CURRENT_CONFIRMED_PIVOT"); return false; }
      Pivot* current=(Pivot*)zz.pivots.At(selected);
      SMarcoPivotWatch previous=m_htf_lbs[k].pivotWatch;
      bool same=previous.pivot==latest && previous.price==current.end.price && previous.confirmed==known;
      if(previous.confirmed>0 && (latest<previous.pivot || known<previous.confirmed))
        { DiscardPivotEntry(k,now,"PIVOT_REMOVED_NO_NEW_CONFIRMATION"); return false; }
      if(same && previous.invalid) return false;
      if(!same)
        {
         if(previous.confirmed>0)
            PrintFormat("[PIVOT REPLACED] %s setup=%s LB=%s old=%s/%.8f latest=%s/%.8f confirmed=%s; recalculate entry edge and SL",
                        m_symbol,EnumToString(m_tradeTF),m_htf_lbs[k].id,
                        TimeToString(previous.pivot,TIME_DATE|TIME_SECONDS),previous.price,
                        TimeToString(latest,TIME_DATE|TIME_SECONDS),current.end.price,TimeToString(known,TIME_DATE|TIME_SECONDS));
         ZeroMemory(m_htf_lbs[k].pivotEntry);
         m_htf_lbs[k].m1PivotTime=0; m_htf_lbs[k].m1PivotPrice=0; m_htf_lbs[k].m1ConfirmTime=0;
         m_htf_lbs[k].pivotWatch.pivot=latest;
         m_htf_lbs[k].pivotWatch.price=current.end.price;
         m_htf_lbs[k].pivotWatch.confirmed=known;
         m_htf_lbs[k].pivotWatch.invalid=false;
        }
      bool bull=m_htf_lbs[k].isBullish;
      // Pick the latest endpoint FIRST. Never fall back to an older in-zone pivot
      // just because the latest pivot fails zone, IND, touch or CHoCH eligibility.
      if(current.end.price<m_htf_lbs[k].zoneLow || current.end.price>m_htf_lbs[k].zoneHigh) return false;
      if(m1)
        {
         if(!CTradeRejection::M1Pivot(bull,current.isHigh,latest,current.end.price,
                                     m_htf_lbs[k].m1TouchTime,known,now,m_htf_lbs[k].zoneLow,m_htf_lbs[k].zoneHigh,EntryFrame())) return false;
        }
      else if(latest<=SetupTouchPivotCutoff(k)) return false;
      if(!IndEntryReady(k,latest,current.end.price,known,now) || SkipIndPivot(k,latest,current.end.price,known)) return false;
      pivot=latest; price=current.end.price; confirmed=known;
      if(m1)
        {
         m_htf_lbs[k].m1PivotTime=pivot; m_htf_lbs[k].m1PivotPrice=price; m_htf_lbs[k].m1ConfirmTime=confirmed;
         if(BlockM1OpposingLeg(k,now)) return false;
        }
      return true;
     }

   bool              GetM1EntryPivot(int k, datetime now, datetime &pivotTime,
                                     double &pivotPrice, datetime &confirmTime)
     {
      pivotTime = 0;
      pivotPrice = 0.0;
      confirmTime = 0;
      if(zzEntry == NULL || m_htf_lbs[k].m1TouchTime == 0)
         return false;
      if(CMarcoPivotEntry::Enabled())
         return GetLatestEntryPivot(k,now,zzEntry,true,pivotTime,pivotPrice,confirmTime);
      // Opposing M1 origin invalidates the setup before pivot confirmation or execution.
      if(BlockM1OpposingLeg(k, now))
         return false;
      while(m_htf_lbs[k].m1ConfirmTime == 0)
        {
         int selected = -1;
         datetime earliest = 0;
         for(int p = 0; p < zzEntry.pivots.Total() && p < ArraySize(m_m1PivotConfirmations); p++)
           {
            Pivot* pv = (Pivot*)zzEntry.pivots.At(p);
            if(pv == NULL || pv == zzEntry.projection || StringFind(pv.ln, "ZZ_Proj") >= 0)
               continue;
            datetime available = m_m1PivotConfirmations[p].availableTime;
            if(m_htf_lbs[k].indWait.waiting &&
               (pv.end.time<=m_htf_lbs[k].indWait.rejectedPivot || available<=m_htf_lbs[k].indWait.rejectedAvailable)) continue;
            if(!IndEntryReady(k,pv.end.time,pv.end.price,available,now)) continue;
            if(!CTradeRejection::M1Pivot(m_htf_lbs[k].isBullish, pv.isHigh, pv.end.time, pv.end.price,
                                        m_htf_lbs[k].m1TouchTime, available, now, m_htf_lbs[k].zoneLow, m_htf_lbs[k].zoneHigh,EntryFrame()))
               continue;
            if(selected < 0 || available < earliest)
              {
               selected = p;
               earliest = available;
              }
           }
         if(selected < 0)
            return false;
         Pivot* first = (Pivot*)zzEntry.pivots.At(selected);
         if(SkipIndPivot(k,first.end.time,first.end.price,earliest))
           {
            if(m1LBContext!=NULL && CheckIndWaitBoundary(k,now,m1LBContext.indEntry.lastLow,m1LBContext.indEntry.lastHigh)) return false;
            continue;
           }
         m_htf_lbs[k].m1PivotTime = first.end.time;
         m_htf_lbs[k].m1PivotPrice = first.end.price;
         m_htf_lbs[k].m1ConfirmTime = earliest;
         PrintFormat("[M1 CONFIRMED] %s %s LB=%s pivot=%s price=%.8f confirmed=%s",
                     m_symbol, EnumToString(m_tradeTF), m_htf_lbs[k].id,
                     TimeToString(first.end.time, TIME_DATE|TIME_SECONDS), first.end.price,
                     TimeToString(earliest, TIME_DATE|TIME_SECONDS));
        }
      if(!IndEntryReady(k,m_htf_lbs[k].m1PivotTime,m_htf_lbs[k].m1PivotPrice,m_htf_lbs[k].m1ConfirmTime,now))
        {
         m_htf_lbs[k].m1PivotTime=0; m_htf_lbs[k].m1PivotPrice=0; m_htf_lbs[k].m1ConfirmTime=0;
         return false;
        }
      // Freeze the first qualifying confirmed pivot; a later one must not replace it.
      pivotTime = m_htf_lbs[k].m1PivotTime;
      pivotPrice = m_htf_lbs[k].m1PivotPrice;
      confirmTime = m_htf_lbs[k].m1ConfirmTime;
      return pivotPrice >= m_htf_lbs[k].zoneLow && pivotPrice <= m_htf_lbs[k].zoneHigh && confirmTime <= now;
     }

   double            CalculateLotSize(bool isBull, double entryPrice, double slPrice,
                                      double bid, double ask)
     {
      if(!MathIsValidNumber(entryPrice) || !MathIsValidNumber(slPrice) ||
         !MathIsValidNumber(bid) || !MathIsValidNumber(ask) ||
         entryPrice<=0 || slPrice<=0 || bid<=0 || ask<=0 || ask<bid ||
         (isBull ? slPrice>=entryPrice : slPrice<=entryPrice)) return 0.0;
      // Each scenario owns its simulated account. Never consult real positions
      // or orders for historical risk/capacity; this simulator has no pending orders.
      double usedMargin=0.0, floatingProfit=0.0, directionalUsed=0.0;
      for(int t=0;t<ArraySize(m_trades);t++)
        {
         if(!m_trades[t].isOpen) continue;
         double remaining=m_trades[t].tpPlan.remaining;
         if(!MathIsValidNumber(remaining) || remaining<0 || remaining>1.0+1e-9 ||
            !MathIsValidNumber(m_trades[t].lots) || m_trades[t].lots<=0) return 0.0;
         double openLots=m_trades[t].lots*remaining;
         if(openLots<=0.0) continue;
         ENUM_ORDER_TYPE side=m_trades[t].direction==1 ? ORDER_TYPE_BUY : ORDER_TYPE_SELL;
         double margin=0.0, profit=0.0;
         double mark=m_trades[t].direction==1 ? bid : ask;
         if(!OrderCalcMargin(side,m_symbol,openLots,m_trades[t].openPrice,margin) ||
            !OrderCalcProfit(side,m_symbol,openLots,m_trades[t].openPrice,mark,profit) ||
            !MathIsValidNumber(margin) || margin<0 || !MathIsValidNumber(profit)) return 0.0;
         usedMargin+=margin; floatingProfit+=profit;
         if((m_trades[t].direction==1)==isBull) directionalUsed+=openLots;
        }
      double equity=m_currentBalance+floatingProfit;
      double freeMargin=equity-usedMargin;
      double riskCapital=CMarcoRiskCapital::Select(m_currentBalance,equity,freeMargin,usedMargin);
      double step=0, minLot=0, maxLot=0, limit=0;
      if(!SymbolInfoDouble(m_symbol,SYMBOL_VOLUME_STEP,step) ||
         !SymbolInfoDouble(m_symbol,SYMBOL_VOLUME_MIN,minLot) ||
         !SymbolInfoDouble(m_symbol,SYMBOL_VOLUME_MAX,maxLot) ||
         !SymbolInfoDouble(m_symbol,SYMBOL_VOLUME_LIMIT,limit) ||
         !MathIsValidNumber(step) || !MathIsValidNumber(minLot) || !MathIsValidNumber(maxLot) ||
         !MathIsValidNumber(limit) || limit<0 || !MathIsValidNumber(directionalUsed) ||
         !MathIsValidNumber(freeMargin) || !MathIsValidNumber(m_riskPercent) ||
         !CTradeRejection::SizingInputs(freeMargin,m_riskPercent,step,minLot,maxLot)) return 0.0;
      double capacity=limit>0 ? MathMin(maxLot,MathMax(0.0,limit-directionalUsed)) : maxLot;
      double riskBudget=CMarcoRiskCapital::Budget(riskCapital,m_riskPercent);
      if(!MathIsValidNumber(riskBudget) || riskBudget<=0)
        {
         PrintFormat("[ENTRY SIZING SKIP] %s: riskBase=%s capital=%.2f riskPercent=%.4f; no positive risk budget.",
                     m_symbol,CMarcoRiskCapital::Name(),riskCapital,m_riskPercent);
         return 0.0;
        }
      ENUM_ORDER_TYPE side=isBull ? ORDER_TYPE_BUY : ORDER_TYPE_SELL;
      double loss=0.0, margin=0.0, openingProfit=0.0;
      if(!OrderCalcProfit(side,m_symbol,minLot,entryPrice,slPrice,loss) ||
         !MathIsValidNumber(loss) || loss>=0 ||
         !OrderCalcMargin(side,m_symbol,minLot,entryPrice,margin) ||
         !MathIsValidNumber(margin) || margin<0) return 0.0;
      double riskLots=riskBudget*minLot/(-loss);
      double marginLots=margin>0 ? freeMargin*0.90*minLot/margin : maxLot;
      if(!MathIsValidNumber(riskLots) || !MathIsValidNumber(marginLots)) return 0.0;
      double cap=MathMin(capacity,MathMin(riskLots,marginLots));
      // Same quarter-volume grid as live, without floating-point truncation of
      // exact valid values (for example a 0.28 allowance becoming 0.24 lots).
      double lots=CMarcoStagedTP::Lots(cap,step,minLot);
      if(lots<=0 || lots>cap+1e-10) return 0.0;
      double quarterStep=4.0*step;
      long lowUnits=(long)MathCeil(4.0*minLot/quarterStep-1e-8);
      long highUnits=(long)MathRound(lots/quarterStep);
      long candidate=highUnits, bestUnits=0;
      while(lowUnits<=highUnits)
        {
         lots=NormalizeDouble(candidate*quarterStep,8);
         if(!OrderCalcProfit(side,m_symbol,lots,entryPrice,slPrice,loss) ||
            !OrderCalcMargin(side,m_symbol,lots,entryPrice,margin) ||
            !OrderCalcProfit(side,m_symbol,lots,entryPrice,isBull ? bid : ask,openingProfit) ||
            !MathIsValidNumber(loss) || loss>=0 || !MathIsValidNumber(margin) || margin<0 ||
            !MathIsValidNumber(openingProfit)) return 0.0;
         // Equivalent to live's actual-volume risk check and post-entry margin reserve.
         if(-loss<=riskBudget+MathMax(1e-8,riskBudget*1e-10) &&
            CTradeRejection::MarginFits(margin+MathMax(0.0,-openingProfit),freeMargin))
           {
            bestUnits=candidate;
            if(candidate==highUnits) break;
            lowUnits=candidate+1;
           }
         else highUnits=candidate-1;
         candidate=lowUnits+(highUnits-lowUnits)/2;
        }
      if(bestUnits==0) return 0.0;
      lots=NormalizeDouble(bestUnits*quarterStep,8);
      // Revalidate the chosen candidate, rather than the last binary-search probe.
      if(lots>capacity+1e-10 || lots/4.0<minLot-1e-10 ||
         !OrderCalcProfit(side,m_symbol,lots,entryPrice,slPrice,loss) ||
         !OrderCalcMargin(side,m_symbol,lots,entryPrice,margin) ||
         !OrderCalcProfit(side,m_symbol,lots,entryPrice,isBull ? bid : ask,openingProfit) ||
         !MathIsValidNumber(loss) || loss>=0 || !MathIsValidNumber(margin) || margin<0 ||
         !MathIsValidNumber(openingProfit) || -loss>riskBudget+MathMax(1e-8,riskBudget*1e-10) ||
         !CTradeRejection::MarginFits(margin+MathMax(0.0,-openingProfit),freeMargin)) return 0.0;
      Print(StringFormat("[ENTRY SIZING SIM] %s: riskBase=%s capital=%.2f free=%.2f riskPercent=%.4f budget=%.2f estimatedSLRisk=%.2f lots=%.8f entry=%.8f bufferedSL=%.8f min=%.8f max=%.8f step=%.8f directionalLimit=%.8f used=%.8f capacity=%.8f",
                  m_symbol,CMarcoRiskCapital::Name(),riskCapital,freeMargin,m_riskPercent,riskBudget,-loss,lots,entryPrice,slPrice,
                  minLot,maxLot,step,limit,directionalUsed,capacity));
      return lots;
     }

   double            GetPipSize(string sym)
     {
      double pip=CMarcoSymbolUnits::PipSize(sym), buffer=0.0;
      return CMarcoSymbolUnits::Buffer(m_slBufferPips, pip, buffer) ? pip : 0.0;
     }

   int               CountPivotTouches(bool isBullish, double zHigh, double zLow, double buffer,
                                       datetime startTime, datetime endTime, ZigZag* zz)
     {
      if(zz == NULL || zz.pivots.Total() == 0)
         return 0;
      int count = 0;
      int totalP = zz.pivots.Total();
      for(int p = 0; p < totalP; p++)
        {
         Pivot* pv = (Pivot*)zz.pivots.At(p);
         if(pv == NULL || pv == zz.projection)
            continue;
         if(StringFind(pv.ln, "ZZ_Proj") >= 0)
            continue;

         if(pv.end.time <= startTime)
            continue;
         if(pv.end.time > endTime)
            break;

         if(isBullish)
           {
            if(!pv.isHigh && pv.end.price <= zHigh && pv.end.price >= (zLow - buffer))
               count++;
           }
         else
           {
            if(pv.isHigh && pv.end.price >= zLow && pv.end.price <= (zHigh + buffer))
               count++;
           }
        }
      return count;
     }

   int               CountTouchingPivots(bool isBullish, double zHigh, double zLow, double buffer,
                                         datetime confirmedTime, datetime currentTime, ZigZag* zzHtfRef,
                                         datetime &outFirstPivotTime, double &outFirstPivotPrice,
                                         datetime &outFirstPivotConfirmTime)
     {
      outFirstPivotTime        = 0;
      outFirstPivotPrice       = 0.0;
      outFirstPivotConfirmTime = 0;
      if(zzHtfRef == NULL || zzHtfRef.pivots.Total() == 0)
         return 0;

      int count = 0;
      int totalP = zzHtfRef.pivots.Total();
      for(int p = 0; p < totalP; p++)
        {
         Pivot* pv = (Pivot*)zzHtfRef.pivots.At(p);
         if(pv == NULL || pv == zzHtfRef.projection)
            continue;
         if(StringFind(pv.ln, "ZZ_Proj") >= 0)
            continue;

         if(pv.end.time <= confirmedTime)
            continue;

         if(p >= ArraySize(m_pivotConfirmations))
            continue;
         datetime pivotConfirmTime = m_pivotConfirmations[p].availableTime;
         if(pivotConfirmTime == 0 || pivotConfirmTime > currentTime)
            continue;
         if(pv.end.time > currentTime)
            break;

         if(isBullish)
           {
            if(!pv.isHigh && pv.end.price <= zHigh && pv.end.price >= (zLow - buffer))
              {
               count++;
               if(count == 1)
                 {
                  outFirstPivotTime        = pv.end.time;
                  outFirstPivotPrice       = pv.end.price;
                  outFirstPivotConfirmTime = pivotConfirmTime;
                 }
              }
           }
         else
           {
            if(pv.isHigh && pv.end.price >= zLow && pv.end.price <= (zHigh + buffer))
              {
               count++;
               if(count == 1)
                 {
                  outFirstPivotTime        = pv.end.time;
                  outFirstPivotPrice       = pv.end.price;
                  outFirstPivotConfirmTime = pivotConfirmTime;
                 }
              }
           }
        }
      return count;
     }

   int               FindCachedLB(string id)
     {
      for(int k = 0; k < m_htf_lb_count; k++)
         if(m_htf_lbs[k].id == id) return k;
      return -1;
     }

   bool              IsLegComingFromOppositeLB(bool candidateIsBull, datetime touchPivotTime, ZigZag* zzHtfRef, double buffer, datetime now)
     {
      if(zzHtfRef == NULL || zzHtfRef.pivots.Total() < 2)
         return false;

      int touchIdx = -1;
      for(int p = zzHtfRef.pivots.Total() - 1; p >= 0; p--)
        {
         Pivot* pv = (Pivot*)zzHtfRef.pivots.At(p);
         if(pv == NULL || pv == zzHtfRef.projection || pv.end == NULL || StringFind(pv.ln,"ZZ_Proj")>=0)
            continue;
         if(pv.end.time == touchPivotTime)
           {
            touchIdx = p;
            break;
           }
        }

      if(touchIdx < 0)
         return false;

      Pivot* selected=(Pivot*)zzHtfRef.pivots.At(touchIdx);
      if(selected==NULL || selected.start==NULL) return false;
      double prevPrice=selected.start.price;
      datetime prevTime=selected.start.time;

      string opposingId="";
      ENUM_TIMEFRAMES sourceTF=m_tradeTF;
      bool blocked=m_htfRejection.IncomingLeg(candidateIsBull,prevTime,prevPrice,now,m_tradeTF,buffer,opposingId);
      if(!blocked && m1LBContext!=NULL && m_tradeTF!=EntryFrame())
        {
         sourceTF=EntryFrame();
         blocked=m1LBContext.rejectionHistory.IncomingLeg(candidateIsBull,prevTime,prevPrice,now,EntryFrame(),buffer,opposingId);
        }
      if(blocked)
        {
         PrintFormat("[ENTRY LEG BLOCK] %s %s source=%s LB=%s origin=%s price=%.8f at=%s",
                     m_symbol,EnumToString(m_tradeTF),EnumToString(sourceTF),opposingId,
                     TimeToString(prevTime,TIME_DATE|TIME_SECONDS),prevPrice,TimeToString(now,TIME_DATE|TIME_SECONDS));
         return true;
        }

      return false;
     }

   double            FindOpposingIND_TP(bool isBull, double entryPx, datetime sessionStart, datetime sessionEnd, double riskDist, double tpSpread, double tickSize, int digits, CInducementLogic* indLogic)
     {
      double tp = 0.0;
      double bestDist = DBL_MAX;
      if(indLogic == NULL)
         return 0.0;

      for(int z = 0; z < indLogic.m_zones.Total(); z++)
        {
         CInducementZone* ind = (CInducementZone*)indLogic.m_zones.At(z);
         if(ind == NULL || !ind.isInducement || ind.isMitigated)
            continue;

         datetime indTime = (ind.inducementTime > 0) ? ind.inducementTime : ind.createdTime;
         if(indTime < sessionStart || indTime > sessionEnd)
            continue;

         double candidate=(isBull ? ind.zoneHigh : ind.zoneLow);
         if(m_fallbackRR!=1.0 && !CMarcoStagedTP::ZoneTargetAtLeastOneR(isBull,entryPx,riskDist,candidate,tpSpread,tickSize,digits))
            continue;

         if(isBull)
           {
            if(!ind.isBullish && ind.zoneHigh > entryPx)
              {
               double dist = ind.zoneHigh - entryPx;
               if(dist < bestDist)
                 {
                  bestDist = dist;
                  tp       = ind.zoneHigh;
                 }
              }
           }
         else
           {
            if(ind.isBullish && ind.zoneLow < entryPx)
              {
               double dist = entryPx - ind.zoneLow;
               if(dist < bestDist)
                 {
                  bestDist = dist;
                  tp       = ind.zoneLow;
                 }
              }
           }
        }
      return tp;
     }

   double            FindOpposingLB_TP(bool isBull, double entryPx, datetime sessionStart, datetime sessionEnd, double riskDist, double tpSpread, double tickSize, int digits, CLiquidityBlockLogic* lbLogic)
     {
      double tp = 0.0;
      double bestLBDist = DBL_MAX;
      if(lbLogic == NULL)
         return 0.0;

      for(int b = 0; b < lbLogic.m_candidates.Total(); b++)
        {
         CLiquidityBlock* lb = (CLiquidityBlock*)lbLogic.m_candidates.At(b);
         if(lb == NULL || lb.isMitigated)
            continue;

         if(lb.createdTime < sessionStart || lb.createdTime > sessionEnd)
            continue;

         double candidate=(isBull ? lb.zoneLow : lb.zoneHigh);
         if(m_fallbackRR!=1.0 && !CMarcoStagedTP::ZoneTargetAtLeastOneR(isBull,entryPx,riskDist,candidate,tpSpread,tickSize,digits))
            continue;

         if(isBull)
           {
            if(!lb.isBullish && lb.zoneLow > entryPx)
              {
               double dist = lb.zoneLow - entryPx;
               if(dist < bestLBDist)
                 {
                  bestLBDist = dist;
                  tp         = lb.zoneLow;
                 }
              }
           }
         else
           {
            if(lb.isBullish && lb.zoneHigh < entryPx)
              {
               double dist = entryPx - lb.zoneHigh;
               if(dist < bestLBDist)
                 {
                  bestLBDist = dist;
                  tp         = lb.zoneHigh;
                 }
              }
           }
        }
      return tp;
     }

   double            FindFallback_TP(bool isBull, double entryPx, double riskDist)
     {
      if(m_fallbackRR > 0.0)
         return isBull ? (entryPx + m_fallbackRR * riskDist) : (entryPx - m_fallbackRR * riskDist);
      return 0.0;
     }

   ENUM_TIMEFRAMES   ExecutionTF()
     {
      return m_entryTF != ENTRY_TF_LB ? EntryFrame() : m_tpTF;
     }

   void              ResolveClosedBar(datetime barTime, double barOpen, double barHigh,
                                      double barLow, double barClose, double spread, double pipSize,
                                      int onlyTrade=-1, bool minuteSlice=false)
     {
      datetime closedAt=barTime+(minuteSlice ? PeriodSeconds(EntryFrame()) : PeriodSeconds(ExecutionTF()));
      for(int t=0; t<ArraySize(m_trades); t++)
        {
         if(onlyTrade>=0 && t!=onlyTrade) continue;
         if(!m_trades[t].isOpen || barTime<m_trades[t].openTime) continue;
         // Keep the existing execution TF for entries. For eligible positions
         // on a slower replay clock, resolve this bar's M1 slices chronologically
         // so a giveback cannot wait until the setup/TP candle closes.
         double favourable=m_trades[t].tpPlan.direction==1 ? barHigh : barLow+spread;
         if(!minuteSlice && ExecutionTF()!=EntryFrame() && CMarcoStagedTP::GivebackEligible(m_trades[t].tpPlan) &&
            (m_trades[t].tpPlan.giveback.armed || CMarcoStagedTP::FloatingR(m_trades[t].tpPlan,favourable)>m_fallbackRR*0.5+1e-10))
           {
            int lo=0,hi=m_sim.rejectionCount;
            while(lo<hi) { int mid=(lo+hi)/2; if(m_sim.rejectionRates[mid].time<barTime) lo=mid+1; else hi=mid; }
            bool entered=!m_trades[t].edgeIntrabar || barTime!=m_trades[t].openTime;
            for(int r=lo;r<m_sim.rejectionCount && m_sim.rejectionRates[r].time<closedAt;r++)
              {
               MqlRates minute=m_sim.rejectionRates[r];
               if(!entered)
                 {
                  if(minute.low>m_trades[t].edgeBid || minute.high<m_trades[t].edgeBid) continue;
                  entered=true;
                  minute.open=m_trades[t].edgeBid;
                  // Only the post-entry portion of the deterministic OHLC path.
                  if(m_trades[t].tpPlan.direction==1 && minute.close>=m_sim.rejectionRates[r].open) minute.low=minute.open;
                  if(m_trades[t].tpPlan.direction==-1 && minute.close<m_sim.rejectionRates[r].open) minute.high=minute.open;
                 }
               if(minute.time>barTime) ApplyProfitGiveback(minute.time,minute.open,minute.open+spread,t);
               ResolveClosedBar(minute.time,minute.open,minute.high,minute.low,minute.close,spread,pipSize,t,true);
              }
            continue;
           }
         SMarcoTPPlan plan=m_trades[t].tpPlan;
         double offset=plan.direction==1 ? 0.0 : spread;
         bool rejection=false;
         datetime rejectionStart=0;
         int seconds=PeriodSeconds(m_tpVicinityTF);
         if(m_enableVicinityExit && seconds>0)
           {
            int shift=iBarShift(m_symbol,m_tpVicinityTF,closedAt-1);
            rejectionStart=iTime(m_symbol,m_tpVicinityTF,shift);
            if(shift>=0 && rejectionStart>=m_trades[t].openTime && rejectionStart+seconds==closedAt)
               rejection=plan.direction*(iClose(m_symbol,m_tpVicinityTF,shift)-iOpen(m_symbol,m_tpVicinityTF,shift))<0;
           }
         double before=plan.realizedR, lastExit=0;
         double segmentOpen=barOpen, segmentHigh=barHigh, segmentLow=barLow;
         if(!minuteSlice && m_trades[t].edgeIntrabar && barTime==m_trades[t].openTime)
           {
            segmentOpen=m_trades[t].edgeBid;
            segmentHigh=m_trades[t].edgeHigh;
            segmentLow=m_trades[t].edgeLow;
            rejection=false; // Whole-candle rejection would include pre-entry movement.
           }
         double vicinityDistance=0.0;
         bool useVicinity=m_enableVicinityExit &&
                          CMarcoTPVicinity::Distance(m_tpVicinityPips,pipSize,plan.entry,vicinityDistance);
         CMarcoStagedTP::Bar(plan,closedAt,segmentOpen+offset,segmentHigh+offset,segmentLow+offset,barClose+offset,
                            useVicinity,vicinityDistance,rejection,rejectionStart,lastExit);
         if((minuteSlice || ExecutionTF()==EntryFrame()) && CMarcoStagedTP::GivebackEligible(plan))
           {
            // OHLC replay uses this completed candle's favourable extreme;
            // the actual exit is deferred to the following candle's open.
            CMarcoStagedTP::GivebackObserve(plan,(plan.direction==1 ? segmentHigh : segmentLow)+offset,m_fallbackRR);
            CMarcoStagedTP::GivebackConfirm(plan,barClose+offset,closedAt);
           }
         // Book only this bar's realized share; the original risk never changes at BE.
         double profit=(plan.realizedR-before)*m_trades[t].riskAmount;
         m_currentBalance+=profit;
         m_trades[t].realizedProfit+=profit;
         m_trades[t].tpPlan=plan;
         m_trades[t].slPrice=CMarcoStagedTP::Stop(plan);
         if(plan.remaining<=1e-9)
           {
            m_trades[t].isOpen=false;
            m_trades[t].closeTime=closedAt;
            m_trades[t].closePrice=lastExit;
            m_trades[t].outcome=m_trades[t].realizedProfit>1e-8 ? "WIN" : (m_trades[t].realizedProfit < -1e-8 ? "LOSS" : "BE");
            if(m_trades[t].outcome=="WIN") m_wins++;
            else if(m_trades[t].outcome=="LOSS") m_losses++;
           }
        }
     }

   double ExtensionSourcePivot(const SMarcoExtensionSource &source, int direction, datetime now)
     {
      bool m1=source.tf==EntryFrame();
      int count=m1 ? ArraySize(m_m1PivotConfirmations) : ArraySize(m_pivotConfirmations);
      for(int p=0;p<count;p++)
        {
         datetime at=m1 ? m_m1PivotConfirmations[p].pivotTime : m_pivotConfirmations[p].pivotTime;
         datetime known=m1 ? m_m1PivotConfirmations[p].availableTime : m_pivotConfirmations[p].availableTime;
         bool high=m1 ? m_m1PivotConfirmations[p].isHigh : m_pivotConfirmations[p].isHigh;
         if(at==source.created && known>0 && known<=now && high==(direction==-1))
            return m1 ? m_m1PivotConfirmations[p].price : m_pivotConfirmations[p].price;
        }
      return 0.0;
     }

   bool ExtendFromNewLB(SMarcoTPPlan &plan, SMarcoExtensionState &state, datetime opened, datetime now)
     {
      if(plan.remaining<=1e-9) return false;
      SMarcoExtensionSource source; source.tf=0; source.id=""; source.created=0; source.available=0;
      int preferred=m_entryTF != ENTRY_TF_LB ? (int)EntryFrame() : (int)m_tradeTF;
      string before=state.seen;
      int count=CMarcoLBExtension::Observe(m_htfRejection,plan,state,opened,now,(int)m_tradeTF,preferred,source);
      if(m1LBContext!=NULL && m_tradeTF!=EntryFrame())
         count+=CMarcoLBExtension::Observe(m1LBContext.rejectionHistory,plan,state,opened,now,(int)EntryFrame(),preferred,source);
      if(count>0)
        {
         double tick=SymbolInfoDouble(m_symbol,SYMBOL_TRADE_TICK_SIZE);
         int digits=(int)SymbolInfoInteger(m_symbol,SYMBOL_DIGITS);
         if(CMarcoStagedTP::Extend(plan,1,m_fallbackRR,tick,digits,now))
           {
            double pivot=0.0;
            if(plan.remaining<=0.25+1e-9)
              {
               pivot=ExtensionSourcePivot(source,plan.direction,now);
               double stop=plan.entry;
               if(pivot>0) CMarcoSLBuffer::BufferedStop(m_symbol,pivot,m_slBufferPips,plan.direction==1,plan.entry,stop);
               CMarcoStagedTP::TightenStop(plan,stop);
              }
            Print(StringFormat("[LB TP EXTEND] %s %s entry=%s new_LBs=%d total=%d last_TP=%.8f remaining=%.2f%% source=%s LB=%s source_pivot=%.8f SL=%.8f",
                        m_symbol,EnumToString(m_tradeTF),TimeToString(opened,TIME_DATE|TIME_SECONDS),count,plan.extensionCount,
                        plan.price[CMarcoStagedTP::LastPending(plan)],100.0*plan.remaining,
                        EnumToString((ENUM_TIMEFRAMES)source.tf),source.id,pivot,CMarcoStagedTP::Stop(plan)));
           }
         else PrintFormat("[LB TP EXTEND SKIPPED] %s: extended target is invalid for this symbol.",m_symbol);
        }
      return state.seen!=before;
     }

   void ApplyStructureExits(datetime now, double bid, double ask)
     {
      double step=SymbolInfoDouble(m_symbol,SYMBOL_VOLUME_STEP);
      double minimum=SymbolInfoDouble(m_symbol,SYMBOL_VOLUME_MIN);
      if(step<=0 || minimum<=0) return;
      for(int t=0;t<ArraySize(m_trades);t++)
        {
         if(!m_trades[t].isOpen || m_trades[t].openTime>=now) continue;
         SMarcoTPPlan plan=m_trades[t].tpPlan;
         double price=plan.direction==1 ? bid : ask;
         SMarcoStructureExit signal; ZeroMemory(signal);
         SMarcoSequenceSignal sequence; ZeroMemory(sequence);
         if(m_applyEntryPolicyToPreventionExits)
           {
            sequence=ObserveOpposingSequence(plan,m_trades[t].openTime,now,price);
            signal.action=sequence.action; signal.tf=(ENUM_TIMEFRAMES)sequence.tf;
            signal.eventTime=sequence.eventTime; signal.lbId=sequence.lbId;
            m_trades[t].tpPlan=plan; // Persist observed/cancelled events even when no close is due.
           }
         else signal=CMarcoStructureExit::Evaluate(m_htfRejection,plan,m_trades[t].openTime,now,m_tradeTF);
         if(!m_applyEntryPolicyToPreventionExits && m1LBContext!=NULL)
           {
            SMarcoStructureExit m1=CMarcoStructureExit::Evaluate(m1LBContext.rejectionHistory,plan,m_trades[t].openTime,now,EntryFrame());
            if(m1.action>signal.action) signal=m1;
           }
         if(signal.action==0) continue;
         double lots=signal.action==2 ? m_trades[t].lots*plan.remaining :
                     CMarcoStagedTP::PartialLots(m_trades[t].lots*plan.remaining,
                                                m_applyEntryPolicyToPreventionExits ? sequence.share : 0.5,step,minimum);
         if(lots<=0)
           {
            if(m_applyEntryPolicyToPreventionExits) m_trades[t].tpPlan.sequence.pending=false;
            else m_trades[t].tpPlan.structureTime[0]=now;
            PrintFormat("[STRUCTURE EXIT SKIPPED] %s #%I64u: requested share cannot fit broker lot grid; existing exits retained.",m_symbol,m_trades[t].ticket);
            continue;
           }
         double before=plan.realizedR;
         if(m_applyEntryPolicyToPreventionExits)
           {
            plan.sequence.requestedLots=lots;
            CMarcoStagedTP::SequenceFill(plan,lots,price,now,m_trades[t].lots,step,minimum);
           }
         else CMarcoStagedTP::StructureExit(plan,signal.action==2,lots/m_trades[t].lots,price,now,m_trades[t].lots,step,minimum);
         double profit=(plan.realizedR-before)*m_trades[t].riskAmount;
         m_currentBalance+=profit; m_trades[t].realizedProfit+=profit;
         m_trades[t].tpPlan=plan;
         m_trades[t].slPrice=CMarcoStagedTP::Stop(plan);
         if(m_applyEntryPolicyToPreventionExits)
            Print(StringFormat("[OPPOSING SEQUENCE] %s %s #%I64u step=%d region=%s share=%.0f%% source=%s event=%s closed=%.8f price=%.8f remaining=%.8f",
                        m_symbol,EnumToString(m_tradeTF),m_trades[t].ticket,sequence.step,sequence.profit ? "TP" : "SL",
                        sequence.share*100,EnumToString(signal.tf),TimeToString(signal.eventTime,TIME_DATE|TIME_SECONDS),lots,price,m_trades[t].lots*plan.remaining));
         else Print(StringFormat("[CHOCH EXIT] %s %s #%I64u %s source=%s LB=%s event=%s line=%.8f closed=%.8f at=%s price=%.8f",
                     m_symbol,EnumToString(m_tradeTF),m_trades[t].ticket,signal.action==2 ? "FULL" : "HALF + BE",
                     EnumToString(signal.tf),signal.lbId,TimeToString(signal.eventTime,TIME_DATE|TIME_SECONDS),signal.level,
                     lots,TimeToString(now,TIME_DATE|TIME_SECONDS),price));
         if(plan.remaining<=1e-9)
           {
            m_trades[t].isOpen=false; m_trades[t].closeTime=now; m_trades[t].closePrice=price;
            m_trades[t].outcome=m_trades[t].realizedProfit>1e-8 ? "WIN" : (m_trades[t].realizedProfit < -1e-8 ? "LOSS" : "BE");
            if(m_trades[t].outcome=="WIN") m_wins++;
            else if(m_trades[t].outcome=="LOSS") m_losses++;
           }
        }
     }

   void ApplyProfitGiveback(datetime now, double bid, double ask, int onlyTrade=-1)
     {
      double step=SymbolInfoDouble(m_symbol,SYMBOL_VOLUME_STEP);
      double minimum=SymbolInfoDouble(m_symbol,SYMBOL_VOLUME_MIN);
      if(step<=0 || minimum<=0) return;
      for(int t=0;t<ArraySize(m_trades);t++)
        {
         if(onlyTrade>=0 && t!=onlyTrade) continue;
         if(!m_trades[t].isOpen) continue;
         SMarcoTPPlan plan=m_trades[t].tpPlan;
         if(!CMarcoStagedTP::GivebackEligible(plan) || !plan.giveback.pending || now<plan.giveback.confirmed) continue;
         double price=plan.direction==1 ? bid : ask;
         if(!CMarcoStagedTP::GivebackReady(plan,price,now))
           { m_trades[t].tpPlan=plan; continue; }
         // A stop/gap full exit has precedence over this optional partial.
         if(plan.direction*(price-CMarcoStagedTP::Stop(plan))<=0) continue;
         int stage=CMarcoStagedTP::Next(plan);
         if(stage>=0 && plan.direction*(price-plan.price[stage])>=0) continue;
         double lots=CMarcoStagedTP::HalfLots(m_trades[t].lots*plan.remaining,step,minimum);
         if(lots<=0)
           {
            m_trades[t].tpPlan.giveback.done=true; m_trades[t].tpPlan.giveback.pending=false;
            PrintFormat("[PROFIT GIVEBACK SKIPPED] %s #%I64u: remaining volume cannot be halved on broker lot grid.",m_symbol,m_trades[t].ticket);
            continue;
           }
         double before=plan.realizedR;
         CMarcoStagedTP::GivebackFill(plan,lots,price,now,m_trades[t].lots,step,minimum);
         double profit=(plan.realizedR-before)*m_trades[t].riskAmount;
         m_currentBalance+=profit; m_trades[t].realizedProfit+=profit;
         m_trades[t].tpPlan=plan;
         Print(StringFormat("[PROFIT GIVEBACK] %s %s #%I64u peak=%.8fR confirmed=%s at=%s closed=%.8f price=%.8f remaining=%.8f",
                     m_symbol,EnumToString(m_tradeTF),m_trades[t].ticket,plan.giveback.peakR,
                     TimeToString(plan.giveback.confirmed,TIME_DATE|TIME_SECONDS),TimeToString(now,TIME_DATE|TIME_SECONDS),
                     lots,price,m_trades[t].lots*plan.remaining));
        }
     }

   void ObserveEntryClusters(datetime now,CLiquidityBlockLogic* logic,int pass)
     {
      for(int k=0;k<m_htf_lb_count;k++)
        {
         if(m_htf_lbs[k].entryTriggerTime<=0 || m_htf_lbs[k].createdTime<CMarcoLBEntryClusters::Day(now)) continue;
         if(NearbyPending(k))
           {
            s_clusters.Observe(m_symbol,(int)m_tradeTF,m_htf_lbs[k].id,m_htf_lbs[k].isBullish ? 1 : -1,
                          m_htf_lbs[k].zoneLow,m_htf_lbs[k].zoneHigh,now,false,m_htf_lbs[k].createdTime);
            if(m_htf_lbs[k].opposingRejectedAt>0) s_clusters.RejectOpposing(m_symbol,(int)m_tradeTF,m_htf_lbs[k].id,m_htf_lbs[k].opposingRejectedAt);
            continue;
           }
         for(int z=0;z<logic.m_candidates.Total();z++)
           {
            CLiquidityBlock* lb=(CLiquidityBlock*)logic.m_candidates.At(z);
            if(lb==NULL || lb.id!=m_htf_lbs[k].id || (pass==0)!=lb.isMitigated) continue;
            datetime freshQualified=0;
            if(lb.triggerType==LB_TRIGGER_BL_IND || lb.triggerType==LB_TRIGGER_BR_IND)
               freshQualified=m_htfRawExit.FreshClusterQualification(lb.isBullish,lb.createdTime,lb.causalChochTime,now);
            s_clusters.Observe(m_symbol,(int)m_tradeTF,lb.id,lb.isBullish ? 1 : -1,lb.zoneLow,lb.zoneHigh,now,lb.isMitigated,lb.createdTime,freshQualified);
            if(m_htf_lbs[k].opposingRejectedAt>0)
               s_clusters.RejectOpposing(m_symbol,(int)m_tradeTF,lb.id,m_htf_lbs[k].opposingRejectedAt);
            break;
           }
        }

      // Preserve a recorded rejection even if its source was reclassified away.
      if(pass==1)
         for(int k=0;k<m_htf_lb_count;k++)
            if(m_htf_lbs[k].entryTriggerTime>0 && m_htf_lbs[k].opposingRejectedAt>0 &&
               m_htf_lbs[k].createdTime>=CMarcoLBEntryClusters::Day(now))
              {
               s_clusters.RejectOpposing(m_symbol,(int)m_tradeTF,m_htf_lbs[k].id,m_htf_lbs[k].opposingRejectedAt);
              }

      // Reclassification can remove a source object. Its recorded premises must
      // still be allowed to mitigate; disappearance alone does not reset a cluster.
      if(pass==0)
         for(int n=0;n<ArraySize(s_clusters.nodes);n++)
           {
            SMarcoLBClusterNode node=s_clusters.nodes[n];
            if(node.symbol!=m_symbol || node.tf!=(int)m_tradeTF || node.day!=CMarcoLBEntryClusters::Day(now) || node.mitigated || node.retired) continue;
            bool held=false;
            for(int k=0;k<m_htf_lb_count;k++) if(m_htf_lbs[k].id==node.id && NearbyPending(k)) { held=true; break; }
            if(held) continue;
            bool found=false;
            for(int z=0;z<logic.m_candidates.Total();z++)
              {
               CLiquidityBlock* lb=(CLiquidityBlock*)logic.m_candidates.At(z);
               if(lb!=NULL && lb.id==node.id) { found=true; break; }
              }
            if(found) continue;
            for(int r=m_sim.nextHtf-1;r>=0 && m_sim.htf_time[r]>node.formed;r--)
               if(m_sim.htf_time[r]+PeriodSeconds(m_tradeTF)<=now &&
                  CTradeRejection::BoundaryBroken(node.side==1,m_sim.htf_low[r],m_sim.htf_high[r],node.low,node.high,0.0))
                 { s_clusters.nodes[n].mitigated=true; break; }
           }
     }

   void RegisterPreparedClusters(datetime now)
     {
      if(m_sim!=NULL && m_sim.prepared) ObserveEntryClusters(now,m_sim.lbLogicHtf,1);
     }

   void RegisterPreparedTFPreferences(datetime now)
     {
      if(m_sim!=NULL && m_sim.prepared) ObserveTFPreferences(s_clusters,now,m_sim.lbLogicHtf);
     }

   // Publish current entry candidates, not historical cluster boundary unions.
   void ObserveTFPreferences(CMarcoLBEntryClusters &book,datetime now,CLiquidityBlockLogic* logic)
     {
      if(!CMarcoLBTFPreference::Enabled()) return;
      CMarcoLBTFPreference::ResetOwner(m_symbol,m_tradeTF);
      if(logic==NULL) return;
      datetime day=CMarcoLBEntryClusters::Day(now);
      for(int k=0;k<m_htf_lb_count;k++)
        {
         if((!m_htf_lbs[k].sourceActive && !NearbyPending(k)) || m_htf_lbs[k].entryTriggerTime<=0 ||
            EntryUnavailable(k)) continue;
         datetime available=m_htf_lbs[k].entryTriggerTime+PeriodSeconds(m_tradeTF);
         bool ind=(m_htf_lbs[k].triggerType==LB_TRIGGER_BL_IND || m_htf_lbs[k].triggerType==LB_TRIGGER_BR_IND);
         datetime origin=ind ? m_htf_lbs[k].inducementOriginTime : m_htf_lbs[k].sweepLineTime;
         if(available>now || CTradeRejection::OutsideSession(origin,m_htf_lbs[k].createdTime,m_htf_lbs[k].confirmedTime,day)) continue;
         string source=""; datetime used=0;
         if(!book.Eligible(m_symbol,(int)m_tradeTF,m_htf_lbs[k].id,now) ||
            book.Blocked(m_symbol,(int)m_tradeTF,m_htf_lbs[k].id,now,source,used)) continue;
         for(int z=0;z<logic.m_candidates.Total();z++)
           {
            CLiquidityBlock* lb=(CLiquidityBlock*)logic.m_candidates.At(z);
            if(lb==NULL || lb.id!=m_htf_lbs[k].id) continue;
            if(!lb.isMitigated)
               CMarcoLBTFPreference::Observe(m_symbol,m_tradeTF,lb.id,lb.isBullish,
                                              lb.zoneLow,lb.zoneHigh,available,now);
            break;
           }
        }
     }

   bool DeferToLowerTF(int k,datetime now)
     {
      if(!CMarcoLBTFPreference::Enabled()) return false;
      SMarcoLBTFChoice choice;
      if(!CMarcoLBTFPreference::Preferred(m_symbol,m_tradeTF,m_htf_lbs[k].isBullish,
                                          m_htf_lbs[k].zoneLow,m_htf_lbs[k].zoneHigh,now,choice))
        { m_htf_lbs[k].preferredLTF=""; return false; }
      string key=EnumToString(choice.tf)+":"+choice.id;
      if(m_htf_lbs[k].preferredLTF!=key)
        {
         PrintFormat("[LTF LB PREFERENCE] %s %s LB=%s deferred to %s LB=%s zone=[%.8f, %.8f]; wait for that setup's touch and entry confirmation.",
                     m_symbol,EnumToString(m_tradeTF),m_htf_lbs[k].id,EnumToString(choice.tf),choice.id,choice.low,choice.high);
         m_htf_lbs[k].preferredLTF=key;
        }
      return true; // Waiting alone never consumes a setup or a cluster.
     }

   static void RegisterReplayOwner(CMarcoBacktestInstance *owner)
     {
      for(int i=0;i<ArraySize(s_replayOwners);i++) if(s_replayOwners[i]==owner) return;
      int n=ArraySize(s_replayOwners); ArrayResize(s_replayOwners,n+1); s_replayOwners[n]=owner;
     }

   CMarcoBacktestInstance *ReplacementOwner(int tf)
     {
      if(tf==(int)m_tradeTF) return GetPointer(this);
      for(int i=0;i<ArraySize(s_replayOwners);i++)
         if(CheckPointer(s_replayOwners[i])!=POINTER_INVALID && s_replayOwners[i].m_symbol==m_symbol &&
            (int)s_replayOwners[i].m_tradeTF==tf) return s_replayOwners[i];
      return NULL;
     }

   int ReplacementTrade(ulong ticket)
     {
      for(int i=0;i<ArraySize(m_trades);i++) if(m_trades[i].ticket==ticket) return i;
      return -1;
     }

   bool CloseReplacementTrade(int t,datetime now,double bid,double ask)
     {
      if(t<0 || t>=ArraySize(m_trades) || !m_trades[t].isOpen || m_trades[t].openTime>now ||
         !CTradeRejection::LosingPosition(m_trades[t].direction,m_trades[t].openPrice,bid,ask)) return false;
      SMarcoTPPlan plan=m_trades[t].tpPlan;
      double price=plan.direction==1 ? bid : ask, before=plan.realizedR;
      CMarcoStagedTP::Exit(plan,-1,plan.remaining,price,now);
      double profit=(plan.realizedR-before)*m_trades[t].riskAmount;
      m_currentBalance+=profit; m_trades[t].realizedProfit+=profit; m_trades[t].tpPlan=plan;
      m_trades[t].isOpen=false; m_trades[t].closeTime=now; m_trades[t].closePrice=price;
      m_trades[t].outcome=m_trades[t].realizedProfit>1e-8 ? "WIN" : (m_trades[t].realizedProfit < -1e-8 ? "LOSS" : "BE");
      if(m_trades[t].outcome=="WIN") m_wins++; else if(m_trades[t].outcome=="LOSS") m_losses++;
      if(m_simComplete)
        {
         m_totalLots=0; m_totalRewards=0;
         for(int j=0;j<ArraySize(m_trades);j++)
           {
            m_totalLots+=m_trades[j].lots*(1.0-m_trades[j].tpPlan.remaining);
            m_totalRewards+=m_trades[j].tpPlan.realizedR;
           }
        }
      PrintFormat("[QUALIFIED LB REPLACEMENT CLOSE SIM] %s %s trade=%I64u at=%s price=%.8f realised=%.2f",
                  m_symbol,EnumToString(m_tradeTF),m_trades[t].ticket,TimeToString(now,TIME_DATE|TIME_SECONDS),price,profit);
      return true;
     }

   bool ReplaceLosingTrades(bool buy,datetime now,double bid,double ask)
     {
      // Publish local trades too, then validate every owner before changing any trade.
      SyncGlobalTrades();
      for(int g=0;g<ArraySize(s_global_trades);g++)
        {
         SBacktestGlobalTrade old=s_global_trades[g];
         if(old.symbol!=m_symbol || old.openTime>now || (old.closeTime>0 && old.closeTime<=now) ||
            !CTradeRejection::OppositeDirection(buy,old.direction)) continue;
         CMarcoBacktestInstance *owner=ReplacementOwner(old.setupTF);
         if(owner==NULL) return false;
         int t=owner.ReplacementTrade(old.ticket);
         if(t<0 || !owner.m_trades[t].isOpen || owner.m_trades[t].openTime>now ||
            !CTradeRejection::LosingPosition(old.direction,old.openPrice,bid,ask)) return false;
        }
      for(int g=0;g<ArraySize(s_global_trades);g++)
        {
         SBacktestGlobalTrade old=s_global_trades[g];
         if(old.symbol!=m_symbol || old.openTime>now || (old.closeTime>0 && old.closeTime<=now) ||
            !CTradeRejection::OppositeDirection(buy,old.direction)) continue;
         CMarcoBacktestInstance *owner=ReplacementOwner(old.setupTF);
         if(owner==NULL || !owner.CloseReplacementTrade(owner.ReplacementTrade(old.ticket),now,bid,ask)) return false;
         owner.SyncGlobalTrades();
        }
      return true;
     }

   void SyncGlobalTrades()
     {
      for(int t=0;t<ArraySize(m_trades);t++)
        {
         int n=-1;
         for(int j=0;j<ArraySize(s_global_trades);j++)
            if(s_global_trades[j].symbol==m_symbol && s_global_trades[j].setupTF==(int)m_tradeTF && s_global_trades[j].ticket==m_trades[t].ticket) { n=j; break; }
         if(n<0) { n=ArraySize(s_global_trades); ArrayResize(s_global_trades,n+1); }
         s_global_trades[n].symbol=m_symbol; s_global_trades[n].setupTF=(int)m_tradeTF;
         s_global_trades[n].ticket=m_trades[t].ticket; s_global_trades[n].direction=m_trades[t].direction;
         s_global_trades[n].openTime=m_trades[t].openTime; s_global_trades[n].closeTime=m_trades[t].closeTime;
         s_global_trades[n].openPrice=m_trades[t].openPrice; s_global_trades[n].tpPrice=m_trades[t].tpPrice;
        }
     }

#ifdef MARCO_RECOVERY_WORKER
   bool RecoveryExtend(datetime through)
     {
      if(m_sim==NULL) return false;
      if(!CMarcoRecoveryHistory::Columns(m_symbol,m_tradeTF,through,m_sim.htf_copy,m_sim.htf_time,
            m_sim.htf_open,m_sim.htf_high,m_sim.htf_low,m_sim.htf_close,m_sim.htf_vol) ||
         !CMarcoRecoveryHistory::Columns(m_symbol,m_tpTF,through,m_sim.ltf_copy,m_sim.ltf_time,
            m_sim.ltf_open,m_sim.ltf_high,m_sim.ltf_low,m_sim.ltf_close,m_sim.ltf_vol) ||
         !CMarcoRecoveryHistory::Columns(m_symbol,ExecutionTF(),through,m_sim.run_copy,m_sim.run_time,
            m_sim.run_open,m_sim.run_high,m_sim.run_low,m_sim.run_close,m_sim.run_vol) ||
         !CMarcoRecoveryHistory::Rates(m_symbol,through,m_sim.rejectionCount,m_sim.rejectionRates,EntryFrame())) return false;
      m_sim.endTime=through; m_endWindow=through; return true;
     }
#endif

   bool              RunSimulation(bool trackSweepsAnywhere, bool InpTrackPostInducementCHoCH,
                                   int InpMinTouches, double InpProximityPips, bool InpStrictOriginPivots,
                                   bool InpMergeClusteredZones, double InpClusterTolerancePips, bool InpMergeExpandBounds,
                                   bool InpCheckDemandSupply, bool InpCheckOrderBlocks, bool InpCheckSwingPOIs,
                                   bool InpCheckFlipZones, bool InpCheckBreakers, datetime through=0, bool initializeOnly=false, bool prepareOnly=false)
     {
      if(m_simComplete) return !m_simFailed;
      if(m_sim==NULL)
        {
         m_sim=new CMarcoSimulationState();
      SMarcoSymbolUnits symbolUnits;
      double slBuffer=0.0;
      if(!CMarcoSymbolUnits::Load(m_symbol, symbolUnits) ||
         !CMarcoSymbolUnits::Buffer(m_slBufferPips, symbolUnits.pip, slBuffer))
        {
         PrintFormat("[SIMULATION SKIPPED] %s: invalid symbol price units or InpSLBufferPips.", m_symbol);
         return false;
        }
      PrintFormat("[PIP UNITS] %s: pip=%.8f tick=%.8f legacy entry tolerance=%.8f pips -> %.8f price; SL placement uses configured InpSLBufferMode and rounds outward to ticks.",
                  m_symbol, symbolUnits.pip, symbolUnits.tick, m_slBufferPips, slBuffer);
      Print(StringFormat("[SIM CONFIG] %s setup=%s point=%.8f entry_mode=%d IND_pivot=%s IND_price=%s proximity=%.8f merge=%s cluster=%.8f expand=%s ZZ=%.8f/%d/%s TP_spread=%s vicinity=%s",
                  m_symbol,EnumToString(m_tradeTF),symbolUnits.point,(int)m_entryTF,
                  CMarcoIndEntryFilter::CheckPivot() ? "on" : "off",CMarcoIndEntryFilter::CheckPrice() ? "on" : "off",
                  InpProximityPips*symbolUnits.pip,InpMergeClusteredZones ? "on" : "off",InpClusterTolerancePips*symbolUnits.pip,InpMergeExpandBounds ? "on" : "off",
                  m_zzDev,m_zzDepth,m_priceDiff,m_adjustTPForSpread ? "on" : "off",m_enableVicinityExit ? "on" : "off"));
      ResetM1EntryEngine();
      m1LBContext = new CMarcoM1LBContext();
      m1LBContext.Init(trackSweepsAnywhere, InpTrackPostInducementCHoCH,
                       InpMinTouches, InpProximityPips, InpStrictOriginPivots,
                       InpMergeClusteredZones, InpClusterTolerancePips, InpMergeExpandBounds,
                       InpCheckDemandSupply, InpCheckOrderBlocks, InpCheckSwingPOIs,
                       InpCheckFlipZones, InpCheckBreakers, symbolUnits.point,
                       m_applyEntryPolicyToPreventionExits,EntryFrame());
      m_sim.startTime =0;
      m_sim.endTime = m_endWindow;
      if(m_startWindow >= m_sim.endTime) return false;
      if(!CMarcoHistoryContext::ResolveStart(m_symbol,m_startWindow,m_sim.startTime))
        {
         PrintFormat("[HISTORY WARMUP] %s %s: previous-day history unavailable; simulation not run.",m_symbol,EnumToString(m_tradeTF));
         return false;
        }
      PrintFormat("[HISTORY WARMUP] %s %s: context from %s; trades from %s. Previous-day bars do not create simulated trades.",
                  m_symbol,EnumToString(m_tradeTF),TimeToString(m_sim.startTime,TIME_DATE|TIME_SECONDS),TimeToString(m_startWindow,TIME_DATE|TIME_SECONDS));

      // =====================================================================
      // 1. HTF DATA PREPARATION & CHRONOLOGICAL SIMULATION
      // =====================================================================

      if(m_applyEntryPolicyToPreventionExits)
         m_momentumContexts.Init(m_symbol,m_tradeTF,m_sim.startTime,m_startWindow,symbolUnits.pip,
            m_zzDev,m_zzDepth,m_priceDiff,trackSweepsAnywhere,InpTrackPostInducementCHoCH,InpMinTouches,InpProximityPips,
            InpStrictOriginPivots,InpMergeClusteredZones,InpClusterTolerancePips,InpMergeExpandBounds,
            InpCheckDemandSupply,InpCheckOrderBlocks,InpCheckSwingPOIs,InpCheckFlipZones,InpCheckBreakers,EntryFrame());
      m_sim.htf_copy=g_marcoCalculations.Columns(m_symbol,m_tradeTF,m_sim.startTime,m_sim.endTime,
         m_sim.htf_time,m_sim.htf_open,m_sim.htf_high,m_sim.htf_low,m_sim.htf_close,m_sim.htf_vol);
      if(m_sim.htf_copy<=m_zzDepth*2 || !CMarcoHistoryContext::HasPriorContext(m_sim.htf_time[0],m_startWindow)) return false;

      Settings* sHtf = new Settings(m_zzDev, m_zzDepth, clrNONE, true, false, false, false, m_priceDiff);
      sHtf.draw = false;
      m_sim.zzHtf = newInstance(sHtf);
      m_sim.zzHtf.zoneStartTime = m_startWindow;
      m_sim.msHtf = new CMarketStructure();
      m_sim.msHtf.Init(false, false, m_tradeTF);
      m_sim.dsHtf = new CDemandSupplyLogic();
      m_sim.spHtf = new CSwingPOILogic();
      m_sim.obHtf = new COrderBlockLogic();
      m_sim.fzHtf = new CFlipZoneLogic();
      m_sim.bbHtf = new CBreakerBlockLogic();

      m_sim.indHtf = new CInducementLogic();
      m_sim.indHtf.Init(InpMinTouches, InpProximityPips,
                  InpCheckDemandSupply, InpCheckOrderBlocks, InpCheckSwingPOIs,
                  InpCheckFlipZones, InpCheckBreakers,
                  InpStrictOriginPivots, InpMergeClusteredZones, InpClusterTolerancePips, InpMergeExpandBounds);

      m_sim.lbLogicHtf = new CLiquidityBlockLogic();
      m_sim.lbLogicHtf.Init(trackSweepsAnywhere, InpTrackPostInducementCHoCH, symbolUnits.point);

      m_sim.pipSize = symbolUnits.pip;
      m_htf_lb_count = 0;
      ArrayResize(m_htf_lbs, 0);
      ArrayResize(m_pivotConfirmations, 0);

      // =====================================================================
      // 2. LTF EXECUTION & BAR-BY-BAR TRADE RESOLUTION
      // =====================================================================

      m_sim.ltf_copy=g_marcoCalculations.Columns(m_symbol,m_tpTF,m_sim.startTime,m_sim.endTime,
         m_sim.ltf_time,m_sim.ltf_open,m_sim.ltf_high,m_sim.ltf_low,m_sim.ltf_close,m_sim.ltf_vol);
      if(m_sim.ltf_copy<=m_zzDepth*2 || !CMarcoHistoryContext::HasPriorContext(m_sim.ltf_time[0],m_startWindow)) return false;

      Settings* sLtf = new Settings(m_zzDev, m_zzDepth, clrNONE, true, false, false, false, m_priceDiff);
      sLtf.draw = false;
      m_sim.zzLtf = newInstance(sLtf);
      m_sim.zzLtf.zoneStartTime = m_startWindow;
      m_sim.msLtf = new CMarketStructure();
      m_sim.msLtf.Init(false, false, m_tpTF);
      m_sim.dsLtf = new CDemandSupplyLogic();
      m_sim.spLtf = new CSwingPOILogic();
      m_sim.obLtf = new COrderBlockLogic();
      m_sim.fzLtf = new CFlipZoneLogic();
      m_sim.bbLtf = new CBreakerBlockLogic();
      m_sim.indLtf = new CInducementLogic();
      m_sim.indLtf.Init(InpMinTouches, InpProximityPips,
                  InpCheckDemandSupply, InpCheckOrderBlocks, InpCheckSwingPOIs,
                  InpCheckFlipZones, InpCheckBreakers,
                  InpStrictOriginPivots, InpMergeClusteredZones, InpClusterTolerancePips, InpMergeExpandBounds);
      m_sim.lbLogicLtf = new CLiquidityBlockLogic();
      m_sim.lbLogicLtf.Init(trackSweepsAnywhere, InpTrackPostInducementCHoCH, symbolUnits.point);

      m_sim.run_copy = m_sim.ltf_copy;
      if(m_entryTF != ENTRY_TF_LB)
        {
         MqlRates entryRates[];
         m_sim.run_copy = g_marcoCalculations.Rates(m_symbol, EntryFrame(), m_sim.startTime, m_sim.endTime, entryRates);
         if(m_sim.run_copy < 0)
            m_sim.run_copy = 0;
         ArrayResize(m_sim.run_time, m_sim.run_copy);
         ArrayResize(m_sim.run_open, m_sim.run_copy);
         ArrayResize(m_sim.run_high, m_sim.run_copy);
         ArrayResize(m_sim.run_low, m_sim.run_copy);
         ArrayResize(m_sim.run_close, m_sim.run_copy);
         ArrayResize(m_sim.run_vol, m_sim.run_copy);
         for(int r = 0; r < m_sim.run_copy; r++)
           {
            m_sim.run_time[r] = entryRates[r].time;
            m_sim.run_open[r] = entryRates[r].open;
            m_sim.run_high[r] = entryRates[r].high;
            m_sim.run_low[r] = entryRates[r].low;
            m_sim.run_close[r] = entryRates[r].close;
            m_sim.run_vol[r] = entryRates[r].tick_volume;
           }
        }
      else
        {
         ArrayCopy(m_sim.run_time, m_sim.ltf_time);
         ArrayCopy(m_sim.run_open, m_sim.ltf_open);
         ArrayCopy(m_sim.run_high, m_sim.ltf_high);
         ArrayCopy(m_sim.run_low, m_sim.ltf_low);
         ArrayCopy(m_sim.run_close, m_sim.ltf_close);
         ArrayCopy(m_sim.run_vol, m_sim.ltf_vol);
        }

      if(m_sim.run_copy<=m_zzDepth*2) return false;
      m_sim.digits = (int)SymbolInfoInteger(m_symbol, SYMBOL_DIGITS);
      m_sim.point = SymbolInfoDouble(m_symbol, SYMBOL_POINT);

      // Constant spread assumption for this bar-based run; no future candle spread is consulted.
      m_sim.spreadVal = MathMax(0.0, (double)SymbolInfoInteger(m_symbol, SYMBOL_SPREAD)) * m_sim.point;
      PrintFormat("[SIMULATION] %s %s: closed-candle signals, next-bar bid/ask open, fixed spread=%.8f; commission/swap not modeled.",
                  m_symbol, EnumToString(m_tradeTF), m_sim.spreadVal);

      m_sim.rejectionCount = g_marcoCalculations.Rates(m_symbol, EntryFrame(), m_sim.startTime, m_sim.endTime, m_sim.rejectionRates);
      if(m_sim.rejectionCount <= 0 || !CMarcoHistoryContext::HasPriorContext(m_sim.rejectionRates[0].time,m_startWindow))
        {
         PrintFormat("[REJECTION CONTEXT UNAVAILABLE] %s: Entry-timeframe history is required; simulation cancelled.", m_symbol);

         return false;
        }
      m_sim.nextRejection = 0;
      m_sim.nextHtf = 0;
      m_sim.nextTp = 0;
      m_sim.nextBar=1;
        }
      if(initializeOnly) return true;
      for(int i=m_sim.nextBar;i<m_sim.run_copy;i++)
        {
         if(through>0 && m_sim.run_time[i]>through) { m_sim.nextBar=i; return true; }
         m_sim.nextBar=i+1;
         int closed_i = i - 1;
         if(m_sim.run_time[closed_i] + PeriodSeconds(ExecutionTF()) > m_sim.run_time[i])
            continue;
         double executionBid = m_sim.run_open[i];
         double executionAsk = executionBid + m_sim.spreadVal;
         if(!m_sim.prepared)
           {
         while(m_sim.nextHtf < m_sim.htf_copy && m_sim.htf_time[m_sim.nextHtf] + PeriodSeconds(m_tradeTF) <= m_sim.run_time[i])
           {
            int h = m_sim.nextHtf++;
            m_sim.zzHtf.update(m_sim.htf_high[h], m_sim.htf_low[h], m_sim.htf_time[h], m_sim.htf_vol[h], h, true, false);
            CapturePivotConfirmations(m_sim.zzHtf, m_sim.htf_time[h] + PeriodSeconds(m_tradeTF));
            m_sim.msHtf.Update(h, m_sim.htf_time, m_sim.htf_high, m_sim.htf_low, m_sim.htf_close, m_sim.zzHtf);
            m_sim.dsHtf.DetectPOIs(h, m_sim.htf_time, m_sim.htf_high, m_sim.htf_low, m_sim.zzHtf);
            m_sim.spHtf.DetectPOIs(h, m_sim.htf_time, m_sim.htf_high, m_sim.htf_low, m_sim.zzHtf);
            m_sim.obHtf.DetectPOIs(h, m_sim.htf_time, m_sim.htf_high, m_sim.htf_low, m_sim.zzHtf);
            m_sim.fzHtf.DetectFlipZones(h, m_sim.htf_time, m_sim.htf_high, m_sim.htf_low, m_sim.htf_close, m_sim.zzHtf, m_sim.msHtf, m_sim.dsHtf);
            m_sim.bbHtf.DetectBreakers(m_sim.zzHtf, m_sim.dsHtf, m_sim.spHtf, m_sim.obHtf, m_sim.fzHtf);
            m_sim.indHtf.Process(h, m_sim.htf_time, m_sim.htf_open, m_sim.htf_high, m_sim.htf_low, m_sim.htf_close, m_sim.zzHtf, m_sim.msHtf, m_sim.dsHtf, m_sim.spHtf, m_sim.obHtf, m_sim.fzHtf, m_sim.bbHtf, m_sim.pipSize);

            m_sim.lbLogicHtf.Process(h, m_sim.htf_time, m_sim.htf_high, m_sim.htf_low, m_sim.msHtf, m_sim.spHtf, m_sim.indHtf, m_sim.zzHtf);
            int cur_count  = m_sim.lbLogicHtf.m_liquidity_blocks.Total();

            if(cur_count > 0)
              {
               for(int b = 0; b < cur_count; b++)
                 {
                  CLiquidityBlock* src = (CLiquidityBlock*)m_sim.lbLogicHtf.m_liquidity_blocks.At(b);
                  if(src == NULL || CheckPointer(src) != POINTER_DYNAMIC || FindCachedLB(src.id) >= 0)
                     continue;

                  int sz = ArraySize(m_htf_lbs);
                  ArrayResize(m_htf_lbs, sz + 1);
                  m_htf_lbs[sz].id                   = src.id;
                  m_htf_lbs[sz].isBullish            = src.isBullish;
                  m_htf_lbs[sz].triggerType          = src.triggerType;
                  m_htf_lbs[sz].zoneHigh             = src.zoneHigh;
                  m_htf_lbs[sz].zoneLow              = src.zoneLow;
                  m_htf_lbs[sz].createdTime          = src.createdTime;
                  m_htf_lbs[sz].confirmedTime        = m_sim.htf_time[h];
                  m_htf_lbs[sz].entryTriggerTime     = 0;
                  m_htf_lbs[sz].opposingRejectedAt   = 0;
                  m_htf_lbs[sz].preferredLTF         = "";
                  m_htf_lbs[sz].sourceActive         = true;
                  m_htf_lbs[sz].firstTouchTime       = 0;
                  m_htf_lbs[sz].m1TouchTime = 0;
                  ZeroMemory(m_htf_lbs[sz].pivotEntry);
                  ZeroMemory(m_htf_lbs[sz].pivotWatch);
                     ZeroMemory(m_htf_lbs[sz].opposingWait);
                  CMarcoIndEntryFilter::Reset(m_htf_lbs[sz].indWait);
                  CMarcoOpposingLBEntryFilter::Reset(m_htf_lbs[sz].opposingLBWait);
                  m_htf_lbs[sz].stackWaitId=""; m_htf_lbs[sz].stackBlockedThrough=0;
                  m_htf_lbs[sz].setupTouchTime = 0;
                  m_htf_lbs[sz].setupTouchSampleTime = 0;
                  m_htf_lbs[sz].rejectionTouchTime = 0;
                  m_htf_lbs[sz].rejectionHTFTouchTime = 0;
                  m_htf_lbs[sz].m1PivotTime = 0;
                  m_htf_lbs[sz].m1PivotPrice = 0.0;
                  m_htf_lbs[sz].m1ConfirmTime = 0;
                  m_htf_lbs[sz].sweepLineTime        = src.sweepLineTime;
                  m_htf_lbs[sz].inducementOriginTime = src.inducementOriginTime;
                  m_htf_lbs[sz].causalChochTime = src.causalChochTime;
                  m_htf_lbs[sz].touchCount           = 0;
                  m_htf_lbs[sz].isMitigated          = false;
                  m_htf_lbs[sz].mitigationTime       = 0;
                  m_htf_lbs[sz].nomenclature         = src.GetNomenclature(m_sim.msHtf.tf_str());
                  m_htf_lb_count++;
                 }
              }

            // Entry setup always waits for this arm. Guardrails either use raw
            // LBs immediately or wait for the same arm, according to the input.
            for(int cached = 0; cached < ArraySize(m_htf_lbs); cached++)
              {
               if(m_htf_lbs[cached].entryTriggerTime > 0 || !m_htf_lbs[cached].sourceActive)
                  continue;
               // Registration can merge an existing IND LB with a new BSL/SSL
               // trigger during this same bar. Read the authoritative trigger
               // before applying its entry policy.
               for(int b = 0; b < m_sim.lbLogicHtf.m_liquidity_blocks.Total(); b++)
                 {
                  CLiquidityBlock* src = (CLiquidityBlock*)m_sim.lbLogicHtf.m_liquidity_blocks.At(b);
                  if(src == NULL || CheckPointer(src) != POINTER_DYNAMIC || src.id != m_htf_lbs[cached].id)
                     continue;
                  m_htf_lbs[cached].triggerType = src.triggerType;
                  m_htf_lbs[cached].sweepLineTime = src.sweepLineTime;
                  break;
                 }
               datetime structureTime = m_sim.lbLogicHtf.RegisteredQualificationTime(m_htf_lbs[cached].id,m_sim.msHtf,m_sim.htf_time[h]);
               if(structureTime <= 0)
                  continue;
               m_htf_lbs[cached].entryTriggerTime = m_sim.htf_time[h];
               PrintFormat("[ENTRY LB ARMED] %s %s LB=%s side=%s trigger=%s entry_structure=%s available=%s",
                           m_symbol,EnumToString(m_tradeTF),m_htf_lbs[cached].id,
                           m_htf_lbs[cached].isBullish ? "BL" : "BR",
                           EnumToString(m_htf_lbs[cached].triggerType),
                           TimeToString(structureTime,TIME_DATE|TIME_MINUTES),
                           TimeToString(m_sim.htf_time[h]+PeriodSeconds(m_tradeTF),TIME_DATE|TIME_MINUTES));
              }

            for(int cached = 0; cached < ArraySize(m_htf_lbs); cached++)
              {
               bool foundSource = false;
               for(int b = 0; b < m_sim.lbLogicHtf.m_liquidity_blocks.Total(); b++)
                 {
                  CLiquidityBlock* src = (CLiquidityBlock*)m_sim.lbLogicHtf.m_liquidity_blocks.At(b);
                  if(src == NULL || CheckPointer(src) != POINTER_DYNAMIC || src.id != m_htf_lbs[cached].id)
                     continue;

                  foundSource = true;
                  m_htf_lbs[cached].triggerType          = src.triggerType;
                  m_htf_lbs[cached].zoneHigh             = src.zoneHigh;
                  m_htf_lbs[cached].zoneLow              = src.zoneLow;
                  m_htf_lbs[cached].sweepLineTime        = src.sweepLineTime;
                  m_htf_lbs[cached].inducementOriginTime = src.inducementOriginTime;
                  m_htf_lbs[cached].causalChochTime = src.causalChochTime;
                  m_htf_lbs[cached].nomenclature         = src.GetNomenclature(m_sim.msHtf.tf_str());
                  break;
                 }
               if(!foundSource && m_htf_lbs[cached].sourceActive)
                 {
                  m_htf_lbs[cached].sourceActive = false;
                  if(NearbyPending(cached))
                    {
                     bool physicallyMitigated=m_htf_lbs[cached].isMitigated;
                     for(int z=0;z<m_sim.lbLogicHtf.m_candidates.Total();z++)
                       {
                        CLiquidityBlock *source=(CLiquidityBlock*)m_sim.lbLogicHtf.m_candidates.At(z);
                        if(source!=NULL && source.id==m_htf_lbs[cached].id && source.isMitigated) physicallyMitigated=true;
                       }
                     if(CMarcoNearbyIndWait::KeepAfterRemoval(m_htf_lbs[cached].opposingWait,physicallyMitigated))
                       { m_htf_lbs[cached].isMitigated=true; continue; }
                    }
                  CTradeRejection::Retire(m_htf_lbs[cached].touchCount, m_htf_lbs[cached].isMitigated,
                                          m_htf_lbs[cached].mitigationTime, m_sim.htf_time[h] + PeriodSeconds(m_tradeTF));
                  m_htf_lbs[cached].m1TouchTime = 0;
                  ZeroMemory(m_htf_lbs[cached].pivotEntry);
                  ZeroMemory(m_htf_lbs[cached].pivotWatch);
                  CMarcoIndEntryFilter::Reset(m_htf_lbs[cached].indWait);
                  CMarcoOpposingLBEntryFilter::Reset(m_htf_lbs[cached].opposingLBWait);
                  m_htf_lbs[cached].m1PivotTime = 0;
                  m_htf_lbs[cached].m1PivotPrice = 0.0;
                  m_htf_lbs[cached].m1ConfirmTime = 0;
                  PrintFormat("[LB REMOVED] %s %s LB=%s at=%s; pending entry cancelled.",
                              m_symbol, EnumToString(m_tradeTF), m_htf_lbs[cached].id,
                              TimeToString(m_sim.htf_time[h] + PeriodSeconds(m_tradeTF), TIME_DATE|TIME_SECONDS));
                 }
              }

            m_setupOpposingLBEntry.Capture(m_sim.lbLogicHtf,m_sim.msHtf,m_sim.htf_time[h]+PeriodSeconds(m_tradeTF),m_sim.htf_low[h],m_sim.htf_high[h]);
            CaptureSetupIndContext(m_sim.indHtf,m_sim.msHtf,m_sim.htf_time[h]+PeriodSeconds(m_tradeTF),m_sim.htf_low[h],m_sim.htf_high[h]);
            CaptureRejectionContext(m_sim.msHtf, m_sim.lbLogicHtf, m_sim.indHtf, m_sim.htf_time[h] + PeriodSeconds(m_tradeTF), m_htfRejection);
            AuditChochTouches(m_sim.htf_time[h], m_sim.htf_low[h], m_sim.htf_high[h], m_sim.htf_time[h] + PeriodSeconds(m_tradeTF), m_sim.zzHtf, m_tradeTF, m_htfRejection);

            // Pre-Confirmation Touch & Mitigation Audit
            for(int k = 0; k < m_htf_lb_count; k++)
              {
               if(m_htf_lbs[k].entryTriggerTime <= 0)
                  continue;
               bool isBull   = m_htf_lbs[k].isBullish;
               double zHigh  = m_htf_lbs[k].zoneHigh;
               double zLow   = m_htf_lbs[k].zoneLow;
               double buffer = m_slBufferPips * m_sim.pipSize;

               int preConfTouches = 0;
               bool preConfMitigated = false;

               for(int j = 0; j < m_sim.htf_copy; j++)
                 {
                  if(m_sim.htf_time[j] <= m_htf_lbs[k].createdTime)
                     continue;
                  if(m_sim.htf_time[j] > m_htf_lbs[k].entryTriggerTime)
                     break;

                  if(isBull)
                    {
                     if(m_sim.htf_low[j] <= zHigh)
                        preConfTouches++;
                     if(m_sim.htf_low[j] < (zLow - buffer))
                        preConfMitigated = true;
                    }
                  else
                    {
                     if(m_sim.htf_high[j] >= zLow)
                        preConfTouches++;
                     if(m_sim.htf_high[j] > (zHigh + buffer))
                        preConfMitigated = true;
                    }
                 }

               int preConfPivots = CountPivotTouches(isBull, zHigh, zLow, buffer, m_htf_lbs[k].createdTime, m_htf_lbs[k].entryTriggerTime, m_sim.zzHtf);

               if(!m_riskyMode)
                 {
                  if(CTradeRejection::PreConfirmation(false, preConfTouches, preConfPivots, preConfMitigated))
                    {
                     m_htf_lbs[k].touchCount     = MathMax(1, preConfTouches);
                     m_htf_lbs[k].isMitigated    = true;
                     m_htf_lbs[k].mitigationTime = m_htf_lbs[k].entryTriggerTime;
                    }
                 }
               else
                 {
                  if(CTradeRejection::PreConfirmation(true, 0, 0, preConfMitigated))
                    {
                     m_htf_lbs[k].isMitigated    = true;
                     m_htf_lbs[k].mitigationTime = m_htf_lbs[k].entryTriggerTime;
                    }
                 }
              }
           }
         while(m_sim.nextTp < m_sim.ltf_copy && m_sim.ltf_time[m_sim.nextTp] + PeriodSeconds(m_tpTF) <= m_sim.run_time[i])
           {
            int tp_i = m_sim.nextTp++;
         m_sim.zzLtf.update(m_sim.ltf_high[tp_i], m_sim.ltf_low[tp_i], m_sim.ltf_time[tp_i], m_sim.ltf_vol[tp_i], tp_i, true, false);
         m_sim.msLtf.Update(tp_i, m_sim.ltf_time, m_sim.ltf_high, m_sim.ltf_low, m_sim.ltf_close, m_sim.zzLtf);
         m_sim.dsLtf.DetectPOIs(tp_i, m_sim.ltf_time, m_sim.ltf_high, m_sim.ltf_low, m_sim.zzLtf);
         m_sim.dsLtf.UpdateMitigation(m_sim.ltf_close[tp_i]);
         m_sim.spLtf.DetectPOIs(tp_i, m_sim.ltf_time, m_sim.ltf_high, m_sim.ltf_low, m_sim.zzLtf);
         m_sim.spLtf.UpdateMitigation(m_sim.ltf_close[tp_i]);
         m_sim.obLtf.DetectPOIs(tp_i, m_sim.ltf_time, m_sim.ltf_high, m_sim.ltf_low, m_sim.zzLtf);
         m_sim.obLtf.UpdateMitigation(m_sim.ltf_close[tp_i]);
         m_sim.fzLtf.DetectFlipZones(tp_i, m_sim.ltf_time, m_sim.ltf_high, m_sim.ltf_low, m_sim.ltf_close, m_sim.zzLtf, m_sim.msLtf, m_sim.dsLtf);
         m_sim.fzLtf.UpdateMitigation(m_sim.ltf_close[tp_i]);
         m_sim.bbLtf.DetectBreakers(m_sim.zzLtf, m_sim.dsLtf, m_sim.spLtf, m_sim.obLtf, m_sim.fzLtf);
         m_sim.bbLtf.UpdateMitigation(m_sim.ltf_high[tp_i], m_sim.ltf_low[tp_i], m_sim.ltf_time[tp_i]);
         m_sim.indLtf.Process(tp_i, m_sim.ltf_time, m_sim.ltf_open, m_sim.ltf_high, m_sim.ltf_low, m_sim.ltf_close, m_sim.zzLtf, m_sim.msLtf, m_sim.dsLtf, m_sim.spLtf, m_sim.obLtf, m_sim.fzLtf, m_sim.bbLtf, m_sim.pipSize);
         m_sim.lbLogicLtf.Process(tp_i, m_sim.ltf_time, m_sim.ltf_high, m_sim.ltf_low, m_sim.msLtf, m_sim.spLtf, m_sim.indLtf, m_sim.zzLtf);

           }
         while(m_sim.nextRejection < m_sim.rejectionCount && m_sim.rejectionRates[m_sim.nextRejection].time + PeriodSeconds(EntryFrame()) <= m_sim.run_time[i])
            {
             int r = m_sim.nextRejection++;
             FeedM1EntryBar(m_sim.rejectionRates[r].time, m_sim.rejectionRates[r].open, m_sim.rejectionRates[r].high,
                            m_sim.rejectionRates[r].low, m_sim.rejectionRates[r].close, m_sim.rejectionRates[r].tick_volume);
            }

         // Warm all setup/TP/M1 contexts before the requested window, without trading.
         if(!CMarcoHistoryContext::TradingWindow(m_sim.run_time[i],m_startWindow)) continue;

         // -----------------------------------------------------------------
         // 1. CHECK TRADE EXITS (FOR PREVIOUSLY OPENED POSITIONS)
         // -----------------------------------------------------------------
         ResolveClosedBar(m_sim.run_time[closed_i], m_sim.run_open[closed_i], m_sim.run_high[closed_i],
                          m_sim.run_low[closed_i], m_sim.run_close[closed_i], m_sim.spreadVal, m_sim.pipSize);
         // Signals use only closed candles; execute at this next M1 bid/ask open.
         ApplyStructureExits(m_sim.run_time[i],executionBid,executionAsk);
         ApplyProfitGiveback(m_sim.run_time[i],executionBid,executionAsk);
         for(int t=0;t<ArraySize(m_trades);t++)
            if(m_trades[t].isOpen)
              {
               ExtendFromNewLB(m_trades[t].tpPlan,m_trades[t].extension,m_trades[t].openTime,m_sim.run_time[i]);
               m_trades[t].slPrice=CMarcoStagedTP::Stop(m_trades[t].tpPlan);
              }

         // -----------------------------------------------------------------
         // 2. TRACK POST-CONFIRMATION MITIGATIONS
         // -----------------------------------------------------------------
         for(int k = 0; k < m_htf_lb_count; k++)
           {
            if(m_htf_lbs[k].entryTriggerTime <= 0)
               continue;
            if(m_htf_lbs[k].isMitigated)
               continue;

            datetime eligibleTime = m_htf_lbs[k].entryTriggerTime + PeriodSeconds(m_tradeTF);
            if(m_sim.run_time[closed_i] < eligibleTime)
               continue;

            double buffer = m_slBufferPips * m_sim.pipSize;

            if(m_htf_lbs[k].isBullish)
              {
               if(CTradeRejection::BoundaryBroken(true, m_sim.run_low[closed_i], m_sim.run_high[closed_i], m_htf_lbs[k].zoneLow, m_htf_lbs[k].zoneHigh, buffer))
                 {
                  m_htf_lbs[k].isMitigated = true;
                  m_htf_lbs[k].mitigationTime = m_sim.run_time[closed_i];
                 }
              }
            else
              {
               if(CTradeRejection::BoundaryBroken(false, m_sim.run_low[closed_i], m_sim.run_high[closed_i], m_htf_lbs[k].zoneLow, m_htf_lbs[k].zoneHigh, buffer))
                 {
                  m_htf_lbs[k].isMitigated = true;
                  m_htf_lbs[k].mitigationTime = m_sim.run_time[closed_i];
                 }
              }
           }

         ObserveEntryClusters(m_sim.run_time[i],m_sim.lbLogicHtf,0);
         SyncGlobalTrades();
         m_sim.prepared=true;
           }
         if(prepareOnly) { m_sim.nextBar=i; return true; }
         s_clusters.RetireCompleted();
         RegisterPreparedClusters(m_sim.run_time[i]);
         RegisterPreparedTFPreferences(m_sim.run_time[i]);
         m_sim.prepared=false;
         // -----------------------------------------------------------------
         // 3. SCAN NEW ENTRY TRIGGERS ON THIS BAR
         // -----------------------------------------------------------------
         for(int k = 0; k < m_htf_lb_count; k++)
           {
            if(m_htf_lbs[k].entryTriggerTime <= 0)
               continue;
            if(EntryUnavailable(k))
               continue;

            // Strict 00:00:00 Daily Structural Creation Enforcement
            datetime dayStart = m_sim.run_time[i] - (m_sim.run_time[i] % 86400); // 00:00:00 of current day
            datetime dayEnd   = dayStart + 86399;                    // 23:59:59 of current day

            if(m_htf_lbs[k].triggerType == LB_TRIGGER_BL_BSL || m_htf_lbs[k].triggerType == LB_TRIGGER_BR_SSL ||
               m_htf_lbs[k].triggerType == LB_TRIGGER_BL_IND_BSL || m_htf_lbs[k].triggerType == LB_TRIGGER_BR_IND_SSL)
              {
               if(CTradeRejection::OutsideSession(m_htf_lbs[k].sweepLineTime, m_htf_lbs[k].createdTime, m_htf_lbs[k].confirmedTime, dayStart))
                  continue;
              }

            if(m_htf_lbs[k].triggerType == LB_TRIGGER_BL_IND || m_htf_lbs[k].triggerType == LB_TRIGGER_BR_IND)
              {
               if(CTradeRejection::OutsideSession(m_htf_lbs[k].inducementOriginTime, m_htf_lbs[k].createdTime, m_htf_lbs[k].confirmedTime, dayStart))
                  continue;
              }

            datetime eligibleTime = m_htf_lbs[k].entryTriggerTime + PeriodSeconds(m_tradeTF);
            if(CTradeRejection::Unconfirmed(m_htf_lbs[k].entryTriggerTime, PeriodSeconds(m_tradeTF), m_sim.run_time[i]))
               continue;

            double buffer = m_slBufferPips * m_sim.pipSize;
            bool isBull   = m_htf_lbs[k].isBullish;
            double zHigh  = m_htf_lbs[k].zoneHigh;
            double zLow   = m_htf_lbs[k].zoneLow;
            if(!NearbyPending(k) && CTradeRejection::BoundaryBroken(isBull, executionBid, executionAsk, zLow, zHigh, buffer))
              {
               m_htf_lbs[k].isMitigated = true;
               m_htf_lbs[k].mitigationTime = m_sim.run_time[i];
               continue;
              }

            ObserveSetupTouch(k,m_sim.run_time[closed_i],m_sim.run_low[closed_i],m_sim.run_high[closed_i],m_sim.run_time[i]);
            ObserveSetupTouch(k,m_sim.run_time[i],executionBid,executionBid,m_sim.run_time[i]);
            if(!SetupTouched(k,m_sim.run_time[i])) continue;
            if(m_applyEntryPolicyToPreventionExits && !CaptureEntryMomentum(k,m_sim.run_time[i])) continue;
            ObserveOpposingEntry(k,m_sim.run_time[i],executionBid,executionBid,m_sim.run_time[i],m_tradeTF);
            ObserveOpposingEntry(k,m_sim.run_time[i],executionBid,executionBid,m_sim.run_time[i],EntryFrame());
            if(!m_htf_lbs[k].opposingWait.required && CMarcoPivotEntry::Enabled())
              {
               if(ObservePivotEntryRange(k,m_sim.run_time[i],executionBid,executionBid)) continue;
               datetime latestPivot=0,latestConfirmed=0; double latestPrice=0;
               ZigZag* currentZZ=m_entryTF != ENTRY_TF_LB ? zzEntry : m_sim.zzHtf;
               if(m_entryTF == ENTRY_TF_LB || m_htf_lbs[k].m1TouchTime>0)
                  GetLatestEntryPivot(k,m_sim.run_time[i],currentZZ,m_entryTF != ENTRY_TF_LB,latestPivot,latestPrice,latestConfirmed);
              }
            if(CheckIndWaitBoundary(k,m_sim.run_time[i],executionBid,executionAsk)) continue;

            ObserveRejectionTouch(k, m_sim.run_time[closed_i], m_sim.run_low[closed_i], m_sim.run_high[closed_i], m_sim.run_time[i], m_tradeTF);
            ObserveRejectionTouch(k, m_sim.run_time[i], executionBid, executionBid, m_sim.run_time[i], m_tradeTF);
            ObserveRejectionTouch(k, m_sim.run_time[i], executionBid, executionBid, m_sim.run_time[i], EntryFrame());
            if(CheckChochRejection(k, m_sim.run_time[i], m_sim.zzHtf, m_tradeTF, m_htfRejection) ||
               (m1LBContext != NULL && CheckChochRejection(k, m_sim.run_time[i], zzEntry, EntryFrame(), m1LBContext.rejectionHistory))) continue;
            if(DeferToLowerTF(k,m_sim.run_time[i])) continue;
            double candidateBid=executionBid, candidateAsk=executionAsk;
            double   firstPivotPrice = 0.0;
            datetime firstPivotTime = 0;
            datetime firstPivotConfirmTime = 0;
            int pivotTouches = 0;
            ZigZag* entryZigZag = m_sim.zzHtf;
            bool reversalEntry=m_applyEntryPolicyToPreventionExits && m_htf_lbs[k].opposingWait.required;
            SRejectionEvent reversalEvent;
            if(reversalEntry)
              {
               if(!ResolveOpposingEntry(k,m_sim.run_time[i],isBull ? executionAsk : executionBid,reversalEvent)) continue;
               firstPivotTime=reversalEvent.originTime; firstPivotPrice=reversalEvent.originPrice;
               firstPivotConfirmTime=reversalEvent.available; pivotTouches=1;
               entryZigZag=MomentumZigZag(m_htf_lbs[k].opposingWait);
              }
            else if(m_entryTF != ENTRY_TF_LB)
              {
               // The closed entry-TF range establishes the first touch minute without future data.
               ArmM1Entry(k, m_sim.run_time[closed_i], m_sim.run_low[closed_i], m_sim.run_high[closed_i]);
               ArmM1Entry(k, m_sim.run_time[i], candidateBid, candidateBid);
               if(!GetM1EntryPivot(k, m_sim.run_time[i], firstPivotTime, firstPivotPrice, firstPivotConfirmTime))
                  continue;
               if(!CMarcoPivotEntry::Prepare(m_htf_lbs[k].pivotEntry,m_symbol,EntryFrame(),isBull,
                                            firstPivotTime,firstPivotConfirmTime,m_sim.run_time[i])) continue;
               if(!CMarcoPivotEntry::Enabled() && !CTradeRejection::M1Expired(m_last_entry_bar,firstPivotConfirmTime,EntryFrame()) &&
                  SkipIndEntryPrice(k,m_sim.run_time[i],isBull ? candidateAsk : candidateBid)) continue;
               if(!CMarcoPivotEntry::Waiting(m_htf_lbs[k].pivotEntry) &&
                  CTradeRejection::M1Expired(m_last_entry_bar, firstPivotConfirmTime,EntryFrame()))
                 {
                  CTradeRejection::Consume(m_htf_lbs[k].touchCount, 1);
                  continue;
                 }
               pivotTouches = 1;
               entryZigZag = zzEntry;
              }
            else
              {
               if(CMarcoPivotEntry::Enabled())
              {
               if(!GetLatestEntryPivot(k,m_sim.run_time[i],m_sim.zzHtf,false,firstPivotTime,firstPivotPrice,firstPivotConfirmTime)) continue;
               pivotTouches=1;
              }
            else if(EntryZoneWaiting(k))
                 {
                  if(!GetSetupIndWaitPivot(k,m_sim.run_time[i],m_sim.zzHtf,firstPivotTime,firstPivotPrice,firstPivotConfirmTime)) continue;
                  pivotTouches=1;
                 }
               else
                  pivotTouches = CountTouchingPivots(isBull, zHigh, zLow, buffer,
                                                  SetupTouchPivotCutoff(k), m_sim.run_time[i],
                                                  m_sim.zzHtf, firstPivotTime, firstPivotPrice, firstPivotConfirmTime);

               if(CTradeRejection::MultiplePivots(pivotTouches))
                 {
                  CTradeRejection::Consume(m_htf_lbs[k].touchCount, pivotTouches);
                  continue;
                 }

               if(m_requireZZConfirmation || CMarcoPivotEntry::Enabled() || EntryZoneWaiting(k))
                 {
                  if(CTradeRejection::NeedsPivot(pivotTouches))
                     continue;

                  if(m_sim.run_time[i] < firstPivotConfirmTime)
                     continue;

                  if(!CMarcoPivotEntry::Prepare(m_htf_lbs[k].pivotEntry,m_symbol,m_tradeTF,isBull,
                                              firstPivotTime,firstPivotConfirmTime,m_sim.run_time[i])) continue;

                  if(!CMarcoPivotEntry::Waiting(m_htf_lbs[k].pivotEntry) &&
                     CTradeRejection::Expired(m_sim.run_time[i], firstPivotConfirmTime, PeriodSeconds(m_tradeTF)))
                    {
                     CTradeRejection::Consume(m_htf_lbs[k].touchCount, 1);
                     continue;
                    }
                 }
               else
                 {
                  bool priceInZone = CTradeRejection::DirectEntry(isBull, candidateBid, candidateAsk, zLow, zHigh, buffer);
                  if(!priceInZone)
                     continue;
                 }

              }

            bool edgeIntrabar=false;
            double edgeHigh=m_sim.run_high[i], edgeLow=m_sim.run_low[i];
            if(!m_htf_lbs[k].opposingWait.required && CMarcoPivotEntry::Enabled())
              {
               if(!CMarcoPivotEntry::Bar(m_htf_lbs[k].pivotEntry,isBull,m_sim.run_open[i],m_sim.run_high[i],
                                        m_sim.run_low[i],m_sim.run_close[i],candidateBid,edgeIntrabar,edgeHigh,edgeLow)) continue;
               // An unfinished candle cannot supply a future historical level fill.
               if(edgeIntrabar && m_sim.run_time[i]+PeriodSeconds(ExecutionTF())>m_sim.endTime) continue;
               candidateAsk=candidateBid+m_sim.spreadVal;
               // Cancel invalidations before the crossing on the existing OHLC
               // path (bullish candle O-L-H-C, bearish candle O-H-L-C).
               double priorLow=(isBull && m_sim.run_close[i]>=m_sim.run_open[i]) ? m_sim.run_low[i] : m_sim.run_open[i];
               double priorHigh=(!isBull && m_sim.run_close[i]<m_sim.run_open[i]) ? m_sim.run_high[i] : m_sim.run_open[i];
               if(edgeIntrabar && (ObservePivotEntryRange(k,m_sim.run_time[i],priorLow,priorHigh) ||
                  m_htf_lbs[k].pivotWatch.invalid || CheckIndWaitBoundary(k,m_sim.run_time[i],priorLow,priorHigh))) continue;
               if(CheckIndWaitBoundary(k,m_sim.run_time[i],candidateBid,candidateAsk) ||
                  SkipIndEntryPrice(k,m_sim.run_time[i],isBull ? candidateAsk : candidateBid,firstPivotTime,firstPivotConfirmTime)) continue;
              }

            if((reversalEntry || m_entryTF == ENTRY_TF_LB) &&
               (SkipIndPivot(k,firstPivotTime,firstPivotPrice,firstPivotConfirmTime) ||
                !IndEntryReady(k,firstPivotTime,firstPivotPrice,firstPivotConfirmTime,m_sim.run_time[i]) ||
                SkipIndEntryPrice(k,m_sim.run_time[i],isBull ? candidateAsk : candidateBid,firstPivotTime,firstPivotConfirmTime))) continue;

            if(!s_clusters.Eligible(m_symbol,(int)m_tradeTF,m_htf_lbs[k].id,m_sim.run_time[i])) continue;
            string clusterSource=""; datetime clusterUsed=0;
            if(s_clusters.Blocked(m_symbol,(int)m_tradeTF,m_htf_lbs[k].id,m_sim.run_time[i],clusterSource,clusterUsed))
              {
               PrintFormat("[LB CLUSTER BLOCK] %s %s LB=%s: block source=%s recorded_at=%s; a traded cluster remains blocked until all members mitigate or the next broker day.",
                           m_symbol,EnumToString(m_tradeTF),m_htf_lbs[k].id,clusterSource,TimeToString(clusterUsed,TIME_DATE|TIME_SECONDS));
               continue;
              }

            // Opposing Leg Filter (Anti-Bait Trap Guard)
            if(!reversalEntry && IsLegComingFromOppositeLB(isBull, firstPivotTime, entryZigZag, buffer, m_sim.run_time[i]))
              {
               CTradeRejection::Consume(m_htf_lbs[k].touchCount, MathMax(1, pivotTouches));
               continue;
              }

            // =============================================================
            // SYMBOL-LEVEL CONCURRENCY & 50% TP PROGRESS GUARD
            // =============================================================
            bool replacementNeeded=false;
            bool blockNewTrade = false;
            bool oppositePositionBlock = false;

            // 1. Check open trades within this timeframe instance
            for(int ot = 0; ot < ArraySize(m_trades); ot++)
              {
               if(m_trades[ot].isOpen)
                 {
                  if(CTradeRejection::OppositeDirection(isBull,m_trades[ot].direction))
                    {
                     if(CTradeRejection::LosingPosition(m_trades[ot].direction,m_trades[ot].openPrice,candidateBid,candidateAsk))
                       { replacementNeeded=true; continue; }
                     PrintFormat("[OPPOSITE POSITION BLOCK] %s %s: %s entry skipped at %s; %s trade #%I64u is still open.",
                                 m_symbol,EnumToString(m_tradeTF),isBull ? "BUY" : "SELL",
                                 TimeToString(m_sim.run_time[i],TIME_DATE|TIME_SECONDS),isBull ? "SELL" : "BUY",m_trades[ot].ticket);
                     oppositePositionBlock = true;
                     blockNewTrade = true;
                     break;
                    }
                  if(!m_allowOverlappingTrades)
                    {
                     blockNewTrade = true;
                     break;
                    }

                  double openPx    = m_trades[ot].openPrice;
                  double tpPx_open = m_trades[ot].tpPrice;

                  if(m_trades[ot].direction == 1) // BUY
                    {
                     double tpDist = tpPx_open - openPx;
                     if(tpDist <= 0.0)
                       {
                        blockNewTrade = true;
                        break;
                       }
                     double coveredDist = candidateBid - openPx;
                     if(CTradeRejection::Overlap(m_allowOverlappingTrades, tpDist, coveredDist))
                       {
                        blockNewTrade = true;
                        break;
                       }
                    }
                  else
                     if(m_trades[ot].direction == -1) // SELL
                       {
                        double tpDist = openPx - tpPx_open;
                        if(tpDist <= 0.0)
                          {
                           blockNewTrade = true;
                           break;
                          }
                        double coveredDist = openPx - candidateAsk;
                        if(CTradeRejection::Overlap(m_allowOverlappingTrades, tpDist, coveredDist))
                          {
                           blockNewTrade = true;
                           break;
                          }
                       }
                 }
              }

            // 2. Check if this symbol has an active open trade from another timeframe
            if(!blockNewTrade)
              {
               for(int gt = 0; gt < ArraySize(s_global_trades); gt++)
                 {
                  if(s_global_trades[gt].symbol == m_symbol)
                    {
                     if(m_sim.run_time[i] >= s_global_trades[gt].openTime &&
                        (s_global_trades[gt].closeTime == 0 || m_sim.run_time[i] < s_global_trades[gt].closeTime))
                       {
                        if(CTradeRejection::OppositeDirection(isBull,s_global_trades[gt].direction))
                          {
                           if(CTradeRejection::LosingPosition(s_global_trades[gt].direction,s_global_trades[gt].openPrice,candidateBid,candidateAsk))
                             { replacementNeeded=true; continue; }
                           PrintFormat("[OPPOSITE POSITION BLOCK] %s %s: %s entry skipped at %s; %s trade from another setup timeframe remains open since %s.",
                                       m_symbol,EnumToString(m_tradeTF),isBull ? "BUY" : "SELL",
                                       TimeToString(m_sim.run_time[i],TIME_DATE|TIME_SECONDS),isBull ? "SELL" : "BUY",
                                       TimeToString(s_global_trades[gt].openTime,TIME_DATE|TIME_SECONDS));
                           oppositePositionBlock = true;
                           blockNewTrade = true;
                           break;
                          }
                        if(!m_allowOverlappingTrades)
                          {
                           blockNewTrade = true;
                           break;
                          }

                        double openPx    = s_global_trades[gt].openPrice;
                        double tpPx_open = s_global_trades[gt].tpPrice;

                        if(s_global_trades[gt].direction == 1) // BUY
                          {
                           double tpDist = tpPx_open - openPx;
                           if(tpDist <= 0.0)
                             {
                              blockNewTrade = true;
                              break;
                             }
                           double coveredDist = candidateBid - openPx;
                           if(CTradeRejection::Overlap(m_allowOverlappingTrades, tpDist, coveredDist))
                             {
                              blockNewTrade = true;
                              break;
                             }
                          }
                        else
                           if(s_global_trades[gt].direction == -1) // SELL
                             {
                              double tpDist = openPx - tpPx_open;
                              if(tpDist <= 0.0)
                                {
                                 blockNewTrade = true;
                                 break;
                                }
                              double coveredDist = openPx - candidateAsk;
                              if(CTradeRejection::Overlap(m_allowOverlappingTrades, tpDist, coveredDist))
                                {
                                 blockNewTrade = true;
                                 break;
                                }
                             }
                       }
                    }
                 }
              }

            if(blockNewTrade)
              {
               if(m_entryTF != ENTRY_TF_LB || oppositePositionBlock)
                  continue; // Keep observing M1 touches and allow other same-direction setups.
               break;
              }

            // Entry-only sweep stability: two adjacent matching structures
            // after the sweep, both closed on this setup TF before execution.
            // Waiting here neither consumes the LB nor changes its touch anchor.
            if(!m_sim.lbLogicHtf.SetupSweepEntryReady(isBull,m_htf_lbs[k].triggerType,
                  m_htf_lbs[k].sweepLineTime,m_sim.msHtf,m_sim.run_time[i]-PeriodSeconds(m_tradeTF))) continue;
            // IND origin CHoCH/BOS is excluded; input selects one or two additional structures.
            if(!m_sim.lbLogicHtf.SetupIndEntryReady(isBull,m_htf_lbs[k].triggerType,
                  m_htf_lbs[k].causalChochTime,m_sim.msHtf,m_sim.run_time[i]-PeriodSeconds(m_tradeTF),m_applySameRuleOnBothTypeOfLBs)) continue;

            if(m_htf_lbs[k].firstTouchTime == 0)
               m_htf_lbs[k].firstTouchTime = m_sim.run_time[i];

            double entryPx = 0.0;
            if(reversalEntry || m_entryTF != ENTRY_TF_LB || m_requireZZConfirmation || CMarcoPivotEntry::Enabled())
               entryPx = isBull ? candidateAsk : candidateBid;
            else
               entryPx = isBull ? zHigh : zLow;

            // =============================================================
            // PURE EXIT STOP LOSS PLACEMENT
            // =============================================================
            double stopBuffer=0.0;
            if(!CMarcoSLBuffer::Distance(m_slBufferPips,m_sim.pipSize,entryPx,stopBuffer)) continue;
            double slReference = isBull ? zLow : zHigh;
            if(reversalEntry || (m_entryTF != ENTRY_TF_LB && m_slLocation == SL_LOCATION_CONFIRM_PIVOT))
               slReference = firstPivotPrice;
            else if(m_slLocation == SL_LOCATION_CONFIRM_PIVOT && firstPivotPrice > 0.0)
              {
               double testSL = isBull ? firstPivotPrice - stopBuffer : firstPivotPrice + stopBuffer;
               if(isBull ? testSL < entryPx : testSL > entryPx) slReference = firstPivotPrice;
              }
            double slPx = 0.0;
            if(!CMarcoSLBuffer::BufferedStop(m_symbol, slReference, m_slBufferPips, isBull, entryPx, slPx)) continue;
            if(CTradeRejection::InvalidSL(isBull, entryPx, slPx))
               continue;
            SMarcoTPPlan plan;
            double targetRisk=MathAbs(entryPx-slPx);
            double tpSpread=m_adjustTPForSpread ? m_sim.spreadVal : 0.0;
            double tpTick=SymbolInfoDouble(m_symbol,SYMBOL_TRADE_TICK_SIZE);
            double lbTP=FindOpposingLB_TP(isBull,entryPx,dayStart,dayEnd,targetRisk,tpSpread,tpTick,m_sim.digits,m_sim.lbLogicLtf);
            double indTP=FindOpposingIND_TP(isBull,entryPx,dayStart,dayEnd,targetRisk,tpSpread,tpTick,m_sim.digits,m_sim.indLtf);
            if(!CMarcoStagedTP::Build(plan,isBull,entryPx,slPx,lbTP,indTP,m_fallbackRR,(int)m_tpPriority1,
                                    m_adjustTPForSpread ? m_sim.spreadVal : 0.0,
                                    SymbolInfoDouble(m_symbol,SYMBOL_TRADE_TICK_SIZE),m_sim.digits)) continue;
            if(reversalEntry)
              {
               plan.reversalEntryEvent=reversalEvent.time;
               plan.reversalEntryTF=(int)CMarcoOpposingEntryWait::ConfirmationTF(m_htf_lbs[k].opposingWait);
               PrintFormat("[REVERSAL ENTRY READY] %s %s LB=%s first_structure=%s protected_time=%s protected_price=%.8f entry=%.8f SL=%.8f",
                           m_symbol,EnumToString(m_tradeTF),m_htf_lbs[k].id,
                           TimeToString(reversalEvent.time,TIME_DATE|TIME_SECONDS),
                           TimeToString(reversalEvent.originTime,TIME_DATE|TIME_SECONDS),firstPivotPrice,entryPx,slPx);
              }
            int primary=CMarcoStagedTP::Primary(plan);
            double rr=MathAbs(plan.price[primary]-entryPx)/MathAbs(entryPx-slPx);
            if(CTradeRejection::LowRR(m_blockLessRR,plan.kind[primary]<2,rr,m_fallbackRR))
              { CTradeRejection::Consume(m_htf_lbs[k].touchCount,1); continue; }
            double tpPx=plan.price[primary]; // Preserve priority-TP overlap progress checks.
            CTradeRejection::Consume(m_htf_lbs[k].touchCount, 1);

            double lotSize = CalculateLotSize(isBull, entryPx, slPx, candidateBid, candidateAsk);
            if(lotSize <= 0.0)
               continue;
            uint brokerRejection=CMarcoBrokerExecution::Rejection(m_symbol,(int)m_tradeTF,m_htf_lbs[k].id,isBull,
                                                                 m_sim.run_time[i],lotSize,SymbolInfoDouble(m_symbol,SYMBOL_VOLUME_STEP));
            if(brokerRejection!=0)
              {
               PrintFormat("[SIM BROKER REJECTED] %s %s LB=%s at=%s code=%u lots=%.8f; skipped, no trade or P/L recorded.",
                           m_symbol,EnumToString(m_tradeTF),m_htf_lbs[k].id,TimeToString(m_sim.run_time[i],TIME_DATE|TIME_SECONDS),brokerRejection,lotSize);
               continue;
              }
            double stopProfit = 0.0;
            if(!OrderCalcProfit(isBull ? ORDER_TYPE_BUY : ORDER_TYPE_SELL, m_symbol, lotSize, entryPx, slPx, stopProfit) ||
               !MathIsValidNumber(stopProfit) || stopProfit>=0)
               continue;
            if(replacementNeeded)
              {
               if(!ReplaceLosingTrades(isBull,m_sim.run_time[i],candidateBid,candidateAsk)) continue;
               // Refresh the selected risk base after realising the old loss. Never
               // increase above the size that passed preflight before closing.
               lotSize=MathMin(lotSize,CalculateLotSize(isBull,entryPx,slPx,candidateBid,candidateAsk));
               if(lotSize<=0 || !OrderCalcProfit(isBull ? ORDER_TYPE_BUY : ORDER_TYPE_SELL,
                     m_symbol,lotSize,entryPx,slPx,stopProfit) || !MathIsValidNumber(stopProfit) || stopProfit>=0) continue;
              }
            PrintFormat("[ENTRY REJECTION AUDIT v2] %s %s LB=%s entry=%s mode=%s pivot=%s confirmed=%s",
                        m_symbol, EnumToString(m_tradeTF), m_htf_lbs[k].id,
                        TimeToString(m_sim.run_time[i], TIME_DATE|TIME_SECONDS), EnumToString(m_entryTF),
                        TimeToString(firstPivotTime, TIME_DATE|TIME_SECONDS), TimeToString(firstPivotConfirmTime, TIME_DATE|TIME_SECONDS));
            CheckChochRejection(k, m_sim.run_time[i], m_sim.zzHtf, m_tradeTF, m_htfRejection, true);
            if(m1LBContext != NULL)
               CheckChochRejection(k, m_sim.run_time[i], zzEntry, EntryFrame(), m1LBContext.rejectionHistory, true);
            else
               Print("[CHOCH AUDIT] source=EntryFrame() reason=MISSING_LB_CONTEXT");
            int t_idx = ArraySize(m_trades);
            ArrayResize(m_trades, t_idx + 1);

            ZeroMemory(m_trades[t_idx]);
            m_trades[t_idx].edgeIntrabar = edgeIntrabar;
            m_trades[t_idx].edgeBid = candidateBid;
            m_trades[t_idx].edgeHigh = edgeHigh;
            m_trades[t_idx].edgeLow = edgeLow;
            CMarcoStagedTP::FitLadderVolumes(plan,lotSize,SymbolInfoDouble(m_symbol,SYMBOL_VOLUME_STEP),SymbolInfoDouble(m_symbol,SYMBOL_VOLUME_MIN));
            m_trades[t_idx].tpPlan      = plan;
            m_trades[t_idx].ticket      = m_ticketCounter++;
            m_trades[t_idx].symbol      = m_symbol;
            m_trades[t_idx].setupType   = m_htf_lbs[k].nomenclature;
#ifdef MARCO_RECOVERY_WORKER
            m_trades[t_idx].recoveryLB = m_htf_lbs[k].id;
#endif
            m_trades[t_idx].direction   = isBull ? 1 : -1;
            m_trades[t_idx].openTime    = m_sim.run_time[i];
            m_trades[t_idx].openPrice   = entryPx;
            m_trades[t_idx].slPrice     = slPx;
            m_trades[t_idx].tpPrice     = tpPx;
            m_trades[t_idx].lots        = lotSize;
            m_trades[t_idx].riskAmount         = MathAbs(stopProfit);
            m_trades[t_idx].isOpen             = true;
            m_trades[t_idx].outcome            = "OPEN";
            m_trades[t_idx].hasEnteredVicinity = false;
            s_clusters.Consume(m_symbol,(int)m_tradeTF,m_htf_lbs[k].id,m_sim.run_time[i]);

            }
         SyncGlobalTrades();
        }

#ifdef MARCO_RECOVERY_WORKER
      // Keep the exact replay state alive; the helper appends only new bars.
      return true;
#endif
      // Resolve the final bar only when it is fully inside the requested history window.
      int lastBar = m_sim.run_copy - 1;
      if(lastBar >= 0 && m_sim.run_time[lastBar] + PeriodSeconds(ExecutionTF()) <= m_sim.endTime)
         ResolveClosedBar(m_sim.run_time[lastBar], m_sim.run_open[lastBar], m_sim.run_high[lastBar],
                          m_sim.run_low[lastBar], m_sim.run_close[lastBar], m_sim.spreadVal, m_sim.pipSize);

      // =====================================================================
      // 3. ACCUMULATE METRICS & REGISTER SYMBOL TRADES
      // =====================================================================
      m_totalLots    = 0.0;
      m_totalRewards = 0.0;
      for(int t = 0; t < ArraySize(m_trades); t++)
        {
         m_totalLots += m_trades[t].lots*(1.0-m_trades[t].tpPlan.remaining);
         m_totalRewards += m_trades[t].tpPlan.realizedR;
        }

      SyncGlobalTrades();
      m_simComplete=true; m_replayState=REPLAY_COMPLETE;
      delete m_sim; m_sim=NULL;
      return true;
     }

  };

// All setup timeframes of one symbol share the clock. At each timestamp every
// instance updates structures/mitigations/exits before any instance admits entries.
struct SMarcoSimulationConfig
  {
   bool sweeps,postInd,strictOrigin,merge,expand,ds,ob,sp,fz,bb;
   int touches;
   double proximity,tolerance;
  };
class CMarcoSimulationBatch
  {
public:
   static bool Run(CMarcoBacktestInstance* instance,const SMarcoSimulationConfig &c,
                   datetime through=0,bool initialize=false,bool prepare=false)
     {
      return instance.RunSimulation(c.sweeps,c.postInd,c.touches,c.proximity,c.strictOrigin,
                                    c.merge,c.tolerance,c.expand,c.ds,c.ob,c.sp,c.fz,c.bb,through,initialize,prepare);
     }
   static bool Pump(CMarcoBacktestInstance* &items[],int first,int end,const SMarcoSimulationConfig &c,
                    int milliseconds=50)
     {
      ulong started=GetTickCount64();
      for(int i=first;i<end;i++) if(items[i]!=NULL) CMarcoBacktestInstance::RegisterReplayOwner(items[i]);
      for(int i=first;i<end;i++)
        {
         if(items[i]==NULL || items[i].m_simComplete || items[i].m_sim!=NULL) continue;
         if(!Run(items[i],c,0,true))
           {
            items[i].m_simFailed=true; items[i].m_simComplete=true; items[i].m_replayState=REPLAY_PENDING_HISTORY;
            if(CheckPointer(items[i].m_sim)==POINTER_DYNAMIC) delete items[i].m_sim;
            items[i].m_sim=NULL;
           }
         if(IsStopped() || GetTickCount64()-started>=(ulong)milliseconds) return false;
        }
      while(!IsStopped())
        {
         datetime next=0;
         for(int i=first;i<end;i++)
           {
            if(items[i]==NULL || items[i].m_simComplete) continue;
            datetime at=items[i].NextSimulationTime();
            if(at>0 && (next==0 || at<next)) next=at;
           }
         if(next==0) return true;
         // Finish both phases before yielding, even when this timestamp exceeds the budget.
         for(int phase=0;phase<2;phase++)
           {
            if(phase==1)
              {
               CMarcoBacktestInstance::s_clusters.RetireCompleted();
               for(int i=first;i<end;i++)
                  if(items[i]!=NULL && !items[i].m_simComplete && items[i].NextSimulationTime()==next)
                     items[i].RegisterPreparedClusters(next);
               // New overlap/bridge members can change old candidates' eligibility.
               // Freeze preferences only after every TF has joined its clusters.
               for(int i=first;i<end;i++)
                  if(items[i]!=NULL && !items[i].m_simComplete && items[i].NextSimulationTime()==next)
                     items[i].RegisterPreparedTFPreferences(next);
              }
            for(int i=first;i<end;i++)
              {
               if(items[i]==NULL || items[i].m_simComplete || items[i].NextSimulationTime()!=next) continue;
               if(!Run(items[i],c,next,false,phase==0)) return false;
              }
           }
         if(GetTickCount64()-started>=(ulong)milliseconds) return false;
        }
      return false;
     }
  };

#include <Custom\Marcotrades\replay_queue.mqh>

// Static member instantiation
SBacktestGlobalTrade CMarcoBacktestInstance::s_global_trades[];
CMarcoBacktestInstance *CMarcoBacktestInstance::s_replayOwners[];
CMarcoLBEntryClusters CMarcoBacktestInstance::s_clusters;

#endif
//+------------------------------------------------------------------+
//+------------------------------------------------------------------+

// END FILE: Include\Custom\Marcotrades\marco_backtest.mqh
