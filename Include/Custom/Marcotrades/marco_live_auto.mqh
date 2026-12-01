//+------------------------------------------------------------------+
//|                                             marco_live_auto.mqh  |
//|                 SMC Dual-Timeframe LB & Inducement LIVE TRADER   |
//|                 Strict Session Sourcing (00:00 - 23:59)          |
//|                 With Opposing Leg Filter & Daily Trade Journal   |
//|                 With 50% TP Overlap Progress & Dynamic SL Choice |
//|                 With Spread-Inclusive TP & Vicinity Rejection    |
//+------------------------------------------------------------------+
#property copyright "Marcotrades SMC Architecture"
#property version   "2.70"

#ifndef MARCO_LIVE_AUTO_MQH
#define MARCO_LIVE_AUTO_MQH

#include <Trade\Trade.mqh>
#include <Trade\PositionInfo.mqh>
#include <Arrays\ArrayString.mqh>
#include <Custom\Marcotrades\history_context.mqh>
#include <Custom\Marcotrades\calculation_pool.mqh>
#include <Custom\Marcotrades\lb_entry_clusters_live.mqh>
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
#include <Custom\Marcotrades\staged_tp_live.mqh>
#include <Custom\Marcotrades\qualified_reversal.mqh>
#include <Custom\Marcotrades\recovery_client.mqh>
#include <Custom\Marcotrades\liquidity_blocks.mqh>
#include <Custom\Marcotrades\Inducements.mqh>
#include <Custom\ZigZag\ZigZag.mqh>
#include <Custom\ZigZag\market_structure.mqh>
#include <Custom\ZigZag\demand_supply.mqh>
#include <Custom\ZigZag\swing_pois.mqh>
#include <Custom\ZigZag\order_blocks.mqh>
#include <Custom\ZigZag\flipzone.mqh>
#include <Custom\ZigZag\breaker_blocks.mqh>
#include <Custom\General\WA_agent.mqh>
#include <Custom\General\report.mqh>

#ifndef GET_WA_HEADER_DEF
#define GET_WA_HEADER_DEF
inline string GetWAHeader()
  {
   return "🏛️ *MARCOTRADES LIVE ENGINE (RISKY)*\n━━━━━━━━━━━━━━━━━━━━━━\n";
  }
#endif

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

//+------------------------------------------------------------------+
//|                                                                  |
//+------------------------------------------------------------------+
inline ENUM_TIMEFRAMES StringToEnumTF(string tfStr)
  {
   if(tfStr == "PERIOD_M1"  || tfStr == "1")
      return PERIOD_M1;
   if(tfStr == "PERIOD_M3"  || tfStr == "3")
      return PERIOD_M3;
   if(tfStr == "PERIOD_M5"  || tfStr == "5")
      return PERIOD_M5;
   if(tfStr == "PERIOD_M10" || tfStr == "10")
      return PERIOD_M10;
   if(tfStr == "PERIOD_M15" || tfStr == "15")
      return PERIOD_M15;
   if(tfStr == "PERIOD_M30" || tfStr == "30")
      return PERIOD_M30;
   if(tfStr == "PERIOD_H1"  || tfStr == "60")
      return PERIOD_H1;
   if(tfStr == "PERIOD_H4"  || tfStr == "240")
      return PERIOD_H4;
   if(tfStr == "PERIOD_D1"  || tfStr == "1440")
      return PERIOD_D1;
   return PERIOD_M15;
  }

struct SLiveAutoTrade
  {
   ulong             ticket;
   ulong             positionId;
   string            symbol;
   ENUM_TIMEFRAMES   tf;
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

   // Vicinity Engine State
   bool              hasEnteredVicinity;
   datetime          lastVicinityCheckedBar;
  };

// First availability of each confirmed pivot in this engine's chronological stream.
struct SLivePivotConfirmation
  {
   datetime pivotTime;
   double   price;
   bool     isHigh;
   datetime availableTime;
  };

struct SLiveHTFLB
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

//+------------------------------------------------------------------+
//| Class CMarcoLiveAutoInstance                                     |
//+------------------------------------------------------------------+
class CMarcoLiveAutoInstance
  {
public:
   ENUM_TIMEFRAMES EntryFrame() { return m_entryTF==ENTRY_TF_LB ? m_tradeTF : (ENUM_TIMEFRAMES)m_entryTF; }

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

   double            m_riskPercent;
   double            m_slBufferPips;
   int               m_zzDepth;
   double            m_zzDev;
   ulong             m_magic;
   bool              m_riskyMode;
   bool              m_applyEntryPolicyToPreventionExits;
   bool              m_applySameRuleOnBothTypeOfLBs;
   bool              m_requireZZConfirmation;
   bool              m_useFallbackTP;
   double            m_fallbackRR;
   bool              m_blockLessRR;
   ENUM_TP_PRIORITY  m_tpPriority1;
   bool              m_allowOverlappingTrades;
   ENUM_SL_LOCATION  m_slLocation;
   string            m_startTime;
   string            m_priceDiff;

   // Take Profit Protection & Execution Controls
   bool              m_adjustTPForSpread;
   bool              m_enableVicinityExit;
   double            m_tpVicinityPips;
   ENUM_TIMEFRAMES   m_tpVicinityTF;

   datetime          m_historyStart; // Fixed initialization boundary; never moved at midnight.
   datetime          m_last_htf_bar;
   datetime          m_last_ltf_bar;

   datetime          m_htf_time[];
   double            m_htf_open[];
   double            m_htf_high[];
   double            m_htf_low[];
   double            m_htf_close[];
   long              m_htf_vol[];
   int               m_htf_bars_count;

   datetime          m_ltf_time[];
   double            m_ltf_open[];
   double            m_ltf_high[];
   double            m_ltf_low[];
   double            m_ltf_close[];
   long              m_ltf_vol[];
   int               m_ltf_bars_count;

   bool              m_trackSweepsAnywhere;
   bool              m_trackPostIndCHoCH;
   int               m_minTouches;
   double            m_proxPips;
   bool              m_strictOrigin;
   bool              m_mergeClustered;
   double            m_clusterTol;
   bool              m_expandBounds;
   bool              m_chkDS;
   bool              m_chkOB;
   bool              m_chkSP;
   bool              m_chkFZ;
   bool              m_chkBB;

   ZigZag*                zzHtf;
   CMarketStructure*      msHtf;
   CDemandSupplyLogic*    dsHtf;
   CSwingPOILogic*        spHtf;
   COrderBlockLogic*      obHtf;
   CFlipZoneLogic*        fzHtf;
   CBreakerBlockLogic*    bbHtf;
   CInducementLogic*      indHtf;
   CLiquidityBlockLogic*  lbLogicHtf;

   ZigZag*                zzLtf;
   CMarketStructure*      msLtf;
   CDemandSupplyLogic*    dsLtf;
   CSwingPOILogic*        spLtf;
   COrderBlockLogic*      obLtf;
   CFlipZoneLogic*        fzLtf;
   CBreakerBlockLogic*    bbLtf;
   CInducementLogic*      indLtf;
   CLiquidityBlockLogic*  lbLogicLtf;

   SLiveAutoTrade         m_trades[];
   CArrayString           m_taken_setups;
   SLiveHTFLB             m_htf_lbs[];
   int                    m_htf_lb_count;

                     CMarcoLiveAutoInstance()
     {
      m_entryTF = ENTRY_TF_LB;
      m_historyStart=0;
      zzEntry = NULL;
      m1LBContext = NULL;
      m_entryBarCount = 0;
      m_last_entry_bar = 0; m_last_entry_close=0;
      zzHtf       = NULL;
      msHtf       = NULL;
      dsHtf       = NULL;
      spHtf       = NULL;
      obHtf       = NULL;
      fzHtf       = NULL;
      bbHtf       = NULL;
      indHtf      = NULL;
      lbLogicHtf  = NULL;

      zzLtf       = NULL;
      msLtf       = NULL;
      dsLtf       = NULL;
      spLtf       = NULL;
      obLtf       = NULL;
      fzLtf       = NULL;
      bbLtf       = NULL;
      indLtf      = NULL;
      lbLogicLtf  = NULL;

      m_riskyMode              = false;
      m_applyEntryPolicyToPreventionExits = false;
      m_applySameRuleOnBothTypeOfLBs = false;
      m_requireZZConfirmation  = true;
      m_useFallbackTP          = true;
      m_fallbackRR             = 1.0;
      m_blockLessRR            = false;
      m_tpPriority1            = TP_PRIORITY_IND;
      m_allowOverlappingTrades = false;
      m_slLocation             = SL_LOCATION_LB_BOUNDARIES;
      m_htf_lb_count           = 0;
      m_nextEntryAttempt       = 0;
      m_lastOppositeBlockTime  = 0;
      m_lastOppositeBlockTicket = 0;
      m_clusterSyncedBar=0; m_clusterSyncedDay=0;
      m_last_htf_bar           = 0;
      m_last_ltf_bar           = 0;
      m_startTime              = "00:00";
      m_priceDiff              = "Absolute";

      m_adjustTPForSpread      = true;
      m_enableVicinityExit     = true;
      m_tpVicinityPips         = 1.0;
      m_tpVicinityTF           = PERIOD_M1;

      m_htf_bars_count         = 0;
      m_ltf_bars_count         = 0;
      ArrayResize(m_htf_time, 0);
      ArrayResize(m_htf_open, 0);
      ArrayResize(m_htf_high, 0);
      ArrayResize(m_htf_low, 0);
      ArrayResize(m_htf_close, 0);
      ArrayResize(m_htf_vol, 0);

      ArrayResize(m_ltf_time, 0);
      ArrayResize(m_ltf_open, 0);
      ArrayResize(m_ltf_high, 0);
      ArrayResize(m_ltf_low, 0);
      ArrayResize(m_ltf_close, 0);
      ArrayResize(m_ltf_vol, 0);
     }

                    ~CMarcoLiveAutoInstance() { CleanupEngines(); }

   void              CleanupEngines()
     {
      if(CheckPointer(m1LBContext) == POINTER_DYNAMIC)
         delete m1LBContext;
      m1LBContext = NULL;
      if(CheckPointer(zzEntry) == POINTER_DYNAMIC)
         delete zzEntry;
      zzEntry = NULL;
      if(CheckPointer(zzHtf) == POINTER_DYNAMIC)
        {
         delete zzHtf;
         zzHtf = NULL;
        }
      if(CheckPointer(msHtf) == POINTER_DYNAMIC)
        {
         delete msHtf;
         msHtf = NULL;
        }
      if(CheckPointer(dsHtf) == POINTER_DYNAMIC)
        {
         delete dsHtf;
         dsHtf = NULL;
        }
      if(CheckPointer(spHtf) == POINTER_DYNAMIC)
        {
         delete spHtf;
         spHtf = NULL;
        }
      if(CheckPointer(obHtf) == POINTER_DYNAMIC)
        {
         delete obHtf;
         obHtf = NULL;
        }
      if(CheckPointer(fzHtf) == POINTER_DYNAMIC)
        {
         delete fzHtf;
         fzHtf = NULL;
        }
      if(CheckPointer(bbHtf) == POINTER_DYNAMIC)
        {
         delete bbHtf;
         bbHtf = NULL;
        }
      if(CheckPointer(indHtf) == POINTER_DYNAMIC)
        {
         delete indHtf;
         indHtf = NULL;
        }
      if(CheckPointer(lbLogicHtf) == POINTER_DYNAMIC)
        {
         delete lbLogicHtf;
         lbLogicHtf = NULL;
        }

      if(CheckPointer(zzLtf) == POINTER_DYNAMIC)
        {
         delete zzLtf;
         zzLtf = NULL;
        }
      if(CheckPointer(msLtf) == POINTER_DYNAMIC)
        {
         delete msLtf;
         msLtf = NULL;
        }
      if(CheckPointer(dsLtf) == POINTER_DYNAMIC)
        {
         delete dsLtf;
         dsLtf = NULL;
        }
      if(CheckPointer(spLtf) == POINTER_DYNAMIC)
        {
         delete spLtf;
         spLtf = NULL;
        }
      if(CheckPointer(obLtf) == POINTER_DYNAMIC)
        {
         delete obLtf;
         obLtf = NULL;
        }
      if(CheckPointer(fzLtf) == POINTER_DYNAMIC)
        {
         delete fzLtf;
         fzLtf = NULL;
        }
      if(CheckPointer(bbLtf) == POINTER_DYNAMIC)
        {
         delete bbLtf;
         bbLtf = NULL;
        }
      if(CheckPointer(indLtf) == POINTER_DYNAMIC)
        {
         delete indLtf;
         indLtf = NULL;
        }
      if(CheckPointer(lbLogicLtf) == POINTER_DYNAMIC)
        {
         delete lbLogicLtf;
         lbLogicLtf = NULL;
        }
     }

   datetime          GetSessionStartTime()
     {
      datetime now = TimeCurrent();
      MqlDateTime dt;
      TimeToStruct(now, dt);
      int h = (int)StringToInteger(StringSubstr(m_startTime, 0, 2));
      int m = (int)StringToInteger(StringSubstr(m_startTime, 3, 2));
      dt.hour = h;
      dt.min  = m;
      dt.sec  = 0;
      return StructToTime(dt);
     }

   double            GetPipSize(string sym)
     {
      double pip=CMarcoSymbolUnits::PipSize(sym), buffer=0.0;
      return CMarcoSymbolUnits::Buffer(m_slBufferPips, pip, buffer) ? pip : 0.0;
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

   SLivePivotConfirmation m_pivotConfirmations[];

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

   SLivePivotConfirmation m_m1PivotConfirmations[];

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
      zzEntry.zoneStartTime = GetSessionStartTime();
     }

   void              FeedM1EntryBar(datetime barTime, double open, double high, double low, double close, long volume)
     {
      if(zzEntry == NULL || barTime <= m_last_entry_bar || GetPipSize(m_symbol) <= 0.0)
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
         if(EntryUnavailable(k) ||
            barTime < m_htf_lbs[k].entryTriggerTime + PeriodSeconds(m_tradeTF))
            continue;
         // Match the simulator's closed-M1 range checks. A scan of the current
         // quote can miss a brief wick touch (or a wick that invalidates the LB).
         if(CTradeRejection::BoundaryBroken(m_htf_lbs[k].isBullish, low, high,
                                           m_htf_lbs[k].zoneLow, m_htf_lbs[k].zoneHigh,
                                           m_slBufferPips * GetPipSize(m_symbol)))
           {
            CTradeRejection::Mitigate(m_htf_lbs[k].isMitigated, m_htf_lbs[k].mitigationTime, barTime);
            continue;
           }
         ArmM1Entry(k, barTime, low, high);
         if(m_htf_lbs[k].m1TouchTime == 0 || m_htf_lbs[k].m1ConfirmTime != 0)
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
      if(!m_momentumContexts.initialized)
        {
         if(!EnsureHistoryStart()) return false;
         m_momentumContexts.Init(m_symbol,m_tradeTF,m_historyStart,GetSessionStartTime(),GetPipSize(m_symbol),
            m_zzDev,m_zzDepth,m_priceDiff,m_trackSweepsAnywhere,m_trackPostIndCHoCH,m_minTouches,m_proxPips,
            m_strictOrigin,m_mergeClustered,m_clusterTol,m_expandBounds,m_chkDS,m_chkOB,m_chkSP,m_chkFZ,m_chkBB,EntryFrame());
        }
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
      if(tf==m_tradeTF) return zzHtf;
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
                            CTradeRejectionHistory &history)
     {
      if(!SetupTouched(k,now)) return false;
      if(m_applyEntryPolicyToPreventionExits && m_htf_lbs[k].opposingWait.required) return false;
      datetime touch = tf == EntryFrame() ? m_htf_lbs[k].rejectionTouchTime : m_htf_lbs[k].rejectionHTFTouchTime;
      if(zz == NULL || touch == 0 ||
         EntryUnavailable(k)) return false;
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
                        touch, now, tf, m_slBufferPips * GetPipSize(m_symbol));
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
      m_clusterSyncedBar=0; // Persist the rejection before another setup can enter.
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
      m_clusterSyncedBar=0; // Persist the rejection before another setup can enter.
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

   // Evaluate filter padding from the current quote for this symbol.
   double EntryFilterSpread()
     {
      MqlTick tick;
      if(SymbolInfoTick(m_symbol,tick) && tick.bid>0 && tick.ask>=tick.bid)
         return tick.ask-tick.bid;
      return MathMax(0.0,(double)SymbolInfoInteger(m_symbol,SYMBOL_SPREAD))*SymbolInfoDouble(m_symbol,SYMBOL_POINT);
     }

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



   datetime          m_nextEntryAttempt;
   datetime          m_lastOppositeBlockTime;
   ulong             m_lastOppositeBlockTicket;

   bool              HasOppositePosition(bool isBull)
     {
      // Account-wide on this exact broker symbol: manual/other-EA positions count too.
      // Do not filter by magic, setup timeframe, TP progress or remaining percentage.
      for(int p=PositionsTotal()-1;p>=0;p--)
        {
         ulong ticket=PositionGetTicket(p);
         if(ticket==0 || PositionGetString(POSITION_SYMBOL)!=m_symbol) continue;
         int direction=PositionGetInteger(POSITION_TYPE)==POSITION_TYPE_BUY ? 1 : -1;
         if(!CTradeRejection::OppositeDirection(isBull,direction)) continue;
         datetime now=TimeCurrent();
         if(ticket!=m_lastOppositeBlockTicket || now-m_lastOppositeBlockTime>=60)
           {
            PrintFormat("[OPPOSITE POSITION BLOCK] %s %s: %s entry skipped; %s position #%I64u remains open (%.8f lots, magic=%I64d).",
                        m_symbol,EnumToString(m_tradeTF),isBull ? "BUY" : "SELL",isBull ? "SELL" : "BUY",
                        ticket,PositionGetDouble(POSITION_VOLUME),PositionGetInteger(POSITION_MAGIC));
            m_lastOppositeBlockTime=now;
            m_lastOppositeBlockTicket=ticket;
           }
         return true;
        }
      return false;
     }

   bool RecoveryPivotCurrent(ZigZag *zz,datetime at,double price)
     {
      if(zz==NULL || at<=0 || price<=0) return false;
      for(int p=zz.pivots.Total()-1;p>=0;p--)
        {
         Pivot *pivot=(Pivot*)zz.pivots.At(p);
         if(pivot==NULL || pivot==zz.projection || pivot.end==NULL || StringFind(pivot.ln,"ZZ_Proj")>=0) continue;
         // An intervening confirmed pivot means the returning leg changed.
         // Never approve that new leg using a historically valid older pivot.
         return pivot.end.time==at && pivot.end.price==price;
        }
      return false;
     }

   static bool       EntryVolumeRejected(uint code)
     { return code==TRADE_RETCODE_INVALID_VOLUME || code==TRADE_RETCODE_LIMIT_VOLUME; }

   bool              EntryVolumeLimits(bool isBull, double &minimum, double &maximum, double &step,
                                       double &limit, double &used, double &capacity)
     {
      used=0.0; capacity=0.0;
      if(!SymbolInfoDouble(m_symbol,SYMBOL_VOLUME_MIN,minimum) ||
         !SymbolInfoDouble(m_symbol,SYMBOL_VOLUME_MAX,maximum) ||
         !SymbolInfoDouble(m_symbol,SYMBOL_VOLUME_STEP,step) ||
         !SymbolInfoDouble(m_symbol,SYMBOL_VOLUME_LIMIT,limit) ||
         !MathIsValidNumber(minimum) || !MathIsValidNumber(maximum) ||
         !MathIsValidNumber(step) || !MathIsValidNumber(limit) ||
         minimum<=0 || maximum<minimum || step<=0 || limit<0) return false;
      // The directional limit belongs to the entire account, including manual
      // positions and other EAs; never filter this exposure by our magic number.
      for(int i=PositionsTotal()-1;i>=0;i--)
        {
         if(PositionGetTicket(i)==0) return false;
         if(PositionGetString(POSITION_SYMBOL)!=m_symbol) continue;
         bool buy=PositionGetInteger(POSITION_TYPE)==POSITION_TYPE_BUY;
         if(buy==isBull)
           {
            double volume=PositionGetDouble(POSITION_VOLUME);
            if(!MathIsValidNumber(volume) || volume<0) return false;
            used+=volume;
           }
        }
      for(int i=OrdersTotal()-1;i>=0;i--)
        {
         if(OrderGetTicket(i)==0) return false;
         if(OrderGetString(ORDER_SYMBOL)!=m_symbol) continue;
         ENUM_ORDER_TYPE type=(ENUM_ORDER_TYPE)OrderGetInteger(ORDER_TYPE);
         bool buy=type==ORDER_TYPE_BUY || type==ORDER_TYPE_BUY_LIMIT ||
                  type==ORDER_TYPE_BUY_STOP || type==ORDER_TYPE_BUY_STOP_LIMIT;
         bool sell=type==ORDER_TYPE_SELL || type==ORDER_TYPE_SELL_LIMIT ||
                   type==ORDER_TYPE_SELL_STOP || type==ORDER_TYPE_SELL_STOP_LIMIT;
         if((isBull && buy) || (!isBull && sell))
           {
            double volume=OrderGetDouble(ORDER_VOLUME_CURRENT);
            if(!MathIsValidNumber(volume) || volume<0) return false;
            used+=volume;
           }
        }
      if(!MathIsValidNumber(used)) return false;
      capacity=limit>0 ? MathMin(maximum,MathMax(0.0,limit-used)) : maximum;
      return true;
     }

   double            CalculateLotSize(bool isBull, double entryPrice, double slPrice,
                                      double &riskLots, double &marginLots)
     {
      riskLots = 0.0;
      marginLots = 0.0;
      double freeMargin = AccountInfoDouble(ACCOUNT_MARGIN_FREE);
      double riskBudget=CMarcoRiskCapital::Budget(CMarcoRiskCapital::LiveBase(),m_riskPercent);
      double step=0, minLot=0, maxLot=0, limit=0, used=0, capacity=0;
      if(!EntryVolumeLimits(isBull,minLot,maxLot,step,limit,used,capacity) ||
         !MathIsValidNumber(freeMargin) || riskBudget<=0.0 || !MathIsValidNumber(m_riskPercent) ||
         !CTradeRejection::SizingInputs(freeMargin, m_riskPercent, step, minLot, maxLot) ||
         !MathIsValidNumber(entryPrice) || !MathIsValidNumber(slPrice) ||
         entryPrice<=0 || slPrice<=0 || (isBull ? slPrice>=entryPrice : slPrice<=entryPrice))
         return 0.0;

      ENUM_ORDER_TYPE side = isBull ? ORDER_TYPE_BUY : ORDER_TYPE_SELL;
      double loss = 0.0, margin = 0.0;
      ResetLastError();
      if(!OrderCalcProfit(side, m_symbol, minLot, entryPrice, slPrice, loss) || !MathIsValidNumber(loss) || loss >= 0.0 ||
         !OrderCalcMargin(side, m_symbol, minLot, entryPrice, margin) || !MathIsValidNumber(margin) || margin < 0.0)
        {
         PrintFormat("[SIZING FAILED] %s %s: error=%d; no estimated-leverage fallback used.",
                     m_symbol, EnumToString(side), GetLastError());
         return 0.0;
        }
      riskLots = riskBudget * minLot / (-loss);
      marginLots = (margin > 0.0) ? freeMargin * 0.90 * minLot / margin : maxLot;
      if(!MathIsValidNumber(riskLots) || !MathIsValidNumber(marginLots)) return 0.0;
      double cap = MathMin(capacity, MathMin(riskLots, marginLots));
      double lots = NormalizeDouble(MathFloor(cap / step + 1e-8) * step, 8);
      return (lots >= minLot && lots <= cap + 1e-10) ? lots : 0.0;
     }

   bool              PrepareCheckedEntry( bool isBull, double entryPrice, double slPrice,
                                      double tpPrice, string setupKey, double &lots, MqlTradeResult &result,
                                      MqlTradeRequest &request,bool replacing=false)
     {
      double riskLots = 0.0, marginLots = 0.0;
      double sizingCapital=CMarcoRiskCapital::LiveBase();
      ZeroMemory(result);
      lots=0.0;
      if(HasOppositePosition(isBull))
        {
         MqlTick quote={}; bool found=false;
         if(!replacing || !SymbolInfoTick(m_symbol,quote) ||
            !CMarcoQualifiedReversal::Ready(m_symbol,m_magic,isBull,quote,found)) return false;
        }
      uint permission=CMarcoBrokerExecution::CurrentEntryCode(m_symbol,isBull);
      if(permission!=0)
        {
         result.retcode=permission;
         PrintFormat("[BROKER ENTRY BLOCK] %s %s code=%u: symbol does not permit this new position.",
                     m_symbol,isBull ? "BUY" : "SELL",permission);
         return false;
        }
      lots = CalculateLotSize(isBull, entryPrice, slPrice, riskLots, marginLots);
      lots=CMarcoStagedTP::Lots(lots,SymbolInfoDouble(m_symbol,SYMBOL_VOLUME_STEP),SymbolInfoDouble(m_symbol,SYMBOL_VOLUME_MIN));
      if(lots <= 0.0)
        {
         PrintFormat("[ENTRY SKIPPED] %s: riskBase=%s capital=%.2f free=%.2f riskLots=%.8f marginLots=%.8f; no affordable valid volume.",
                     m_symbol,CMarcoRiskCapital::Name(),sizingCapital,AccountInfoDouble(ACCOUNT_MARGIN_FREE),riskLots,marginLots);
         return false;
        }
      ZeroMemory(request);
      request.action = TRADE_ACTION_DEAL;
      request.magic = m_magic;
      request.symbol = m_symbol;
      request.type = isBull ? ORDER_TYPE_BUY : ORDER_TYPE_SELL;
      request.price = entryPrice;
      request.sl = slPrice;
      request.tp = tpPrice;
      request.deviation = 10; // Preserve the CTrade default used by this EA.
      request.comment = setupKey;
      long filling = SymbolInfoInteger(m_symbol, SYMBOL_FILLING_MODE);
      long execution = SymbolInfoInteger(m_symbol, SYMBOL_TRADE_EXEMODE);
      if((filling & SYMBOL_FILLING_FOK) == 0 && execution!=SYMBOL_TRADE_EXECUTION_INSTANT && execution!=SYMBOL_TRADE_EXECUTION_REQUEST)
        {
         PrintFormat("[ENTRY SKIPPED] %s: exact quarter exits require FOK fills; broker does not support FOK.",m_symbol);
         return false;
        }
      request.type_filling=ORDER_FILLING_FOK;
      double step = 4.0*SymbolInfoDouble(m_symbol, SYMBOL_VOLUME_STEP);
      double minLot = 4.0*SymbolInfoDouble(m_symbol, SYMBOL_VOLUME_MIN);
      long lowUnits = (long)MathCeil(minLot / step - 1e-8);
      long highUnits = (long)MathRound(lots / step);
      long candidate = highUnits, bestUnits = 0;
      MqlTradeCheckResult check = {};
      // Search only valid, smaller step volumes; never increase the risk cap.
      while(lowUnits <= highUnits)
        {
         request.volume = NormalizeDouble(candidate * step, 8);
         double candidateLoss=0.0;
         double budget=CMarcoRiskCapital::Budget(MathMin(sizingCapital,CMarcoRiskCapital::LiveBase()),m_riskPercent);
         if(!MathIsValidNumber(budget) || budget<=0 ||
            !OrderCalcProfit(request.type,m_symbol,request.volume,entryPrice,slPrice,candidateLoss) ||
            !MathIsValidNumber(candidateLoss) || candidateLoss>=0) return false;
         if(-candidateLoss>budget+MathMax(1e-8,budget*1e-10))
           {
            highUnits=candidate-1;
            candidate=lowUnits+(highUnits-lowUnits)/2;
            continue;
           }
         ZeroMemory(check);
         ResetLastError();
         bool checked = OrderCheck(request, check);
         bool passed = CTradeRejection::CheckPassed(checked, check.retcode);
         double reserve = AccountInfoDouble(ACCOUNT_MARGIN_FREE) * 0.10;
         if(passed && check.margin_free + 1e-8 >= reserve)
           {
            bestUnits = candidate;
            if(candidate == highUnits)
               break;
            lowUnits = candidate + 1;
           }
         else if(check.retcode == TRADE_RETCODE_NO_MONEY || passed)
            highUnits = candidate - 1;
         else
           {
            PrintFormat("[ORDER CHECK FAILED] %s %s: volume=%.8f code=%u error=%d %s",
                        m_symbol, EnumToString(request.type), request.volume, check.retcode, GetLastError(), check.comment);
            if(CMarcoBrokerExecution::Supported(check.retcode))
              { result.retcode=check.retcode; result.comment=check.comment; lots=request.volume; }
            return false;
           }
         candidate = lowUnits + (highUnits - lowUnits) / 2;
        }
      if(bestUnits == 0)
        {
         PrintFormat("[ENTRY SKIPPED] %s: minimum volume cannot pass the margin reserve check.", m_symbol);
         return false;
        }
      lots = NormalizeDouble(bestUnits * step, 8);
      request.volume = lots;
      // Refresh account-wide exposure and cash risk immediately before submission.
      double minimum=0, maximum=0, lotStep=0, limit=0, used=0, capacity=0, stopLoss=0;
      double capitalNow=CMarcoRiskCapital::LiveBase();
      double riskBudget=CMarcoRiskCapital::Budget(MathMin(sizingCapital,capitalNow),m_riskPercent);
      if(!EntryVolumeLimits(isBull,minimum,maximum,lotStep,limit,used,capacity) ||
         lots<minimum || lots>capacity+1e-10 ||
         MathAbs(lots/lotStep-MathRound(lots/lotStep))>1e-7 ||
         !MathIsValidNumber(riskBudget) || riskBudget<=0 ||
         !OrderCalcProfit(request.type,m_symbol,lots,entryPrice,slPrice,stopLoss) ||
         !MathIsValidNumber(stopLoss) || stopLoss>=0 ||
         -stopLoss>riskBudget+MathMax(1e-8,riskBudget*1e-10))
        {
         PrintFormat("[ENTRY SKIPPED] %s: volume limits or selected-capital risk changed; recalculation required.",m_symbol);
         return false;
        }
      ZeroMemory(check);
      bool finalChecked = OrderCheck(request, check);
      if(!CTradeRejection::CheckPassed(finalChecked, check.retcode) ||
         !CTradeRejection::ReserveFits(check.margin_free, AccountInfoDouble(ACCOUNT_MARGIN_FREE)))
        {
         PrintFormat("[FINAL CHECK FAILED] %s: code=%u %s", m_symbol, check.retcode, check.comment);
         if(CMarcoBrokerExecution::Supported(check.retcode)) { result.retcode=check.retcode; result.comment=check.comment; }
         return false;
        }
      double margin = 0.0;
      if(!OrderCalcMargin(request.type, m_symbol, lots, entryPrice, margin))
         return false;
      // OrderCheck can take time: re-read the selected capital after the final
      // broker check as well, immediately before submission. Never grow the cap.
      capitalNow=CMarcoRiskCapital::LiveBase();
      riskBudget=CMarcoRiskCapital::Budget(MathMin(sizingCapital,capitalNow),m_riskPercent);
      if(riskBudget<=0.0 || -stopLoss>riskBudget+MathMax(1e-8,riskBudget*1e-10))
        {
         PrintFormat("[ENTRY SKIPPED] %s: selected capital changed during final broker check; recalculation required.",m_symbol);
         return false;
        }
      Print(StringFormat("[ENTRY CHECK] %s %s: free=%.2f riskLots=%.8f marginLots=%.8f finalLots=%.8f margin=%.2f remaining=%.2f code=%u",
                  m_symbol, EnumToString(request.type), AccountInfoDouble(ACCOUNT_MARGIN_FREE),
                  riskLots, marginLots, lots, margin, check.margin_free, check.retcode));
      Print(StringFormat("[ENTRY SIZING] %s: riskBase=%s capital=%.2f riskPercent=%.4f budget=%.2f estimatedSLRisk=%.2f entry=%.8f bufferedSL=%.8f min=%.8f max=%.8f step=%.8f directionalLimit=%.8f used=%.8f capacity=%.8f",
                  m_symbol,CMarcoRiskCapital::Name(),MathMin(sizingCapital,capitalNow),m_riskPercent,riskBudget,-stopLoss,entryPrice,slPrice,minimum,maximum,lotStep,limit,used,capacity));
      return true;
     }

   bool              SendCheckedEntry(CTrade &trade, bool isBull, double entryPrice, double slPrice,
                                      double tpPrice, string setupKey, double &lots, MqlTradeResult &result)
     {
      MqlTradeRequest request={};
      if(!PrepareCheckedEntry(isBull,entryPrice,slPrice,tpPrice,setupKey,lots,result,request)) return false;
      trade.SetAsyncMode(false);
      // Refresh after sizing and broker checks: a different setup/EA may have opened.
      if(HasOppositePosition(isBull)) return false;
      bool sent = trade.OrderSend(request, result);
      PrintFormat("[ENTRY RESULT] %s: sent=%s code=%u order=%I64u deal=%I64u volume=%.8f %s",
                  m_symbol, sent ? "true" : "false", result.retcode, result.order, result.deal, result.volume, result.comment);
      return sent && (result.retcode == TRADE_RETCODE_DONE || result.retcode == TRADE_RETCODE_DONE_PARTIAL) &&
             result.deal > 0 && result.volume > 0.0 && result.price > 0.0;
     }

   bool SendRecoveryCheckedEntry(CTrade &trade,bool isBull,double entryPrice,double slPrice,
                                 double tpPrice,string setupKey,string lbId,double &lots,MqlTradeResult &result,bool &attempted)
     {
      attempted=false;
      MqlTradeRequest request={};
      if(!PrepareCheckedEntry(isBull,entryPrice,slPrice,tpPrice,setupKey,lots,result,request)) return false;
      trade.SetAsyncMode(false);
      if(HasOppositePosition(isBull)) return false;
      MqlTick quote={};
      if(!SymbolInfoTick(m_symbol,quote) || (isBull ? quote.ask : quote.bid)!=entryPrice ||
         !g_marcoRecovery.Permit(m_symbol,(int)m_tradeTF,lbId,isBull ? 1 : -1,quote,m_proxPips*GetPipSize(m_symbol))) return false;
      attempted=true;
      bool sent=trade.OrderSend(request,result);
      PrintFormat("[RECOVERY ENTRY RESULT] %s LB=%s sent=%s code=%u order=%I64u deal=%I64u volume=%.8f %s",
                  m_symbol,lbId,sent ? "true" : "false",result.retcode,result.order,result.deal,result.volume,result.comment);
      return sent && (result.retcode==TRADE_RETCODE_DONE || result.retcode==TRADE_RETCODE_DONE_PARTIAL) &&
             result.deal>0 && result.volume>0.0 && result.price>0.0;
     }

   void ObserveEntryClusters(CMarcoLBEntryClusters &book,datetime now,CLiquidityBlockLogic* logic,int pass)
     {
      for(int k=0;k<m_htf_lb_count;k++)
        {
         if(m_htf_lbs[k].entryTriggerTime<=0 || m_htf_lbs[k].createdTime<CMarcoLBEntryClusters::Day(now)) continue;
         if(NearbyPending(k))
           {
            book.Observe(m_symbol,(int)m_tradeTF,m_htf_lbs[k].id,m_htf_lbs[k].isBullish ? 1 : -1,
                          m_htf_lbs[k].zoneLow,m_htf_lbs[k].zoneHigh,now,false,m_htf_lbs[k].createdTime);
            if(m_htf_lbs[k].opposingRejectedAt>0) book.RejectOpposing(m_symbol,(int)m_tradeTF,m_htf_lbs[k].id,m_htf_lbs[k].opposingRejectedAt);
            continue;
           }
         for(int z=0;z<logic.m_candidates.Total();z++)
           {
            CLiquidityBlock* lb=(CLiquidityBlock*)logic.m_candidates.At(z);
            if(lb==NULL || lb.id!=m_htf_lbs[k].id || (pass==0)!=lb.isMitigated) continue;
            datetime freshQualified=0;
            if(lb.triggerType==LB_TRIGGER_BL_IND || lb.triggerType==LB_TRIGGER_BR_IND)
               freshQualified=m_htfRawExit.FreshClusterQualification(lb.isBullish,lb.createdTime,lb.causalChochTime,now);
            book.Observe(m_symbol,(int)m_tradeTF,lb.id,lb.isBullish ? 1 : -1,lb.zoneLow,lb.zoneHigh,now,lb.isMitigated,lb.createdTime,freshQualified);
            if(m_htf_lbs[k].opposingRejectedAt>0)
               book.RejectOpposing(m_symbol,(int)m_tradeTF,lb.id,m_htf_lbs[k].opposingRejectedAt);
            break;
           }
        }

      // Preserve a recorded rejection even if its source was reclassified away.
      if(pass==1)
         for(int k=0;k<m_htf_lb_count;k++)
            if(m_htf_lbs[k].entryTriggerTime>0 && m_htf_lbs[k].opposingRejectedAt>0 &&
               m_htf_lbs[k].createdTime>=CMarcoLBEntryClusters::Day(now))
              {
               book.RejectOpposing(m_symbol,(int)m_tradeTF,m_htf_lbs[k].id,m_htf_lbs[k].opposingRejectedAt);
              }

      // Reclassification can remove a source object. Its recorded premises must
      // still be allowed to mitigate; disappearance alone does not reset a cluster.
      if(pass==0)
         for(int n=0;n<ArraySize(book.nodes);n++)
           {
            SMarcoLBClusterNode node=book.nodes[n];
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
            for(int r=m_htf_bars_count-1;r>=0 && m_htf_time[r]>node.formed;r--)
               if(m_htf_time[r]+PeriodSeconds(m_tradeTF)<=now &&
                  CTradeRejection::BoundaryBroken(node.side==1,m_htf_low[r],m_htf_high[r],node.low,node.high,0.0))
                 { book.nodes[n].mitigated=true; break; }
           }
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

   datetime m_clusterSyncedBar;
   datetime m_clusterSyncedDay;

   bool              HasTakenSetup(string setupKey)
     {
      for(int i = 0; i < m_taken_setups.Total(); i++)
         if(m_taken_setups.At(i) == setupKey)
            return true;
      return false;
     }

   void              RegisterTrade(ulong ticket, int dir, string type, double entry, double sl, double tp, double lots, double risk, const SMarcoTPPlan &plan)
     {
      int sz = ArraySize(m_trades);
      ArrayResize(m_trades, sz + 1);
      ZeroMemory(m_trades[sz]);
      m_trades[sz].ticket = ticket;
      m_trades[sz].positionId = ticket;
      if(ticket > 0 && HistoryOrderSelect(ticket))
        {
         ulong posId = (ulong)HistoryOrderGetInteger(ticket, ORDER_POSITION_ID);
         if(posId > 0)
            m_trades[sz].positionId = posId;
        }
      m_trades[sz].symbol = m_symbol;
      m_trades[sz].tf = m_tradeTF;
      m_trades[sz].direction = dir;
      m_trades[sz].setupType = type;
      m_trades[sz].openTime = TimeCurrent();
      m_trades[sz].openPrice = entry;
      m_trades[sz].slPrice = sl;
      m_trades[sz].tpPrice = tp;
      m_trades[sz].lots = lots;
      m_trades[sz].riskAmount = risk;
      m_trades[sz].isOpen = true;
      m_trades[sz].closeTime = 0;
      m_trades[sz].closePrice = 0.0;
      m_trades[sz].realizedProfit = 0.0;
      m_trades[sz].hasEnteredVicinity = false;
      m_trades[sz].lastVicinityCheckedBar = 0;
      SMarcoLiveTPState state; ZeroMemory(state);
      state.plan=plan; state.lots=lots; state.riskCash=risk; state.pendingStage=-1;
      if(!CMarcoLiveStagedTP::Save(m_magic,m_trades[sz].positionId,state))
         PrintFormat("[TP STATE ERROR] %s #%I64u: cannot persist partial exits; broker SL/final TP remain active.",m_symbol,m_trades[sz].positionId);

     }

   void              RecordClosedTrade(ulong positionId, datetime closeTime, double closePrice, double profit)
     {
      for(int i=0;i<ArraySize(m_trades);i++)
        {
         if(m_trades[i].positionId!=positionId && m_trades[i].ticket!=positionId) continue;
         RefreshTradeHistory(i);
        }
     }

   void              RefreshTradeHistory(int index)
     {
      ulong identifier=m_trades[index].positionId;
      if(identifier==0 || !HistorySelectByPosition(identifier)) return;
      double profit=0;
      datetime lastTime=0; double lastPrice=0;
      for(int d=0;d<HistoryDealsTotal();d++)
        {
         ulong deal=HistoryDealGetTicket(d);
         profit+=HistoryDealGetDouble(deal,DEAL_PROFIT)+HistoryDealGetDouble(deal,DEAL_SWAP)+
                 HistoryDealGetDouble(deal,DEAL_COMMISSION)+HistoryDealGetDouble(deal,DEAL_FEE);
         long entry=HistoryDealGetInteger(deal,DEAL_ENTRY);
         if(entry==DEAL_ENTRY_OUT || entry==DEAL_ENTRY_OUT_BY || entry==DEAL_ENTRY_INOUT)
           {
            lastTime=(datetime)HistoryDealGetInteger(deal,DEAL_TIME);
            lastPrice=HistoryDealGetDouble(deal,DEAL_PRICE);
           }
        }
      m_trades[index].realizedProfit=profit;
      if(CMarcoLiveStagedTP::Select(identifier)==0 && lastTime>0)
        {
         m_trades[index].isOpen=false;
         m_trades[index].closeTime=lastTime;
         m_trades[index].closePrice=lastPrice;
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

   bool              ManageStagedTP(CTrade &trade)
     {
      bool changed=false;
      bool hasOpen=false;
      for(int i=0;i<ArraySize(m_trades);i++) if(m_trades[i].isOpen) { hasOpen=true; break; }
      if(!hasOpen) return false;
      // Open-position protection runs every engine tick, independently of entry scan throttling.
      UpdateLiveEngines();
      UpdateM1EntryEngine();
      for(int i=0;i<ArraySize(m_trades);i++)
         if(m_trades[i].isOpen)
           {
            int action=0;
            SMarcoLiveTPState state;
            double vicinityDistance=0.0;
            bool useVicinity=false;
            if(CMarcoLiveStagedTP::Load(m_magic,m_trades[i].positionId,state))
              {
               useVicinity=m_enableVicinityExit && CMarcoTPVicinity::Distance(
                              m_tpVicinityPips,GetPipSize(m_symbol),state.plan.entry,vicinityDistance);
               SMarcoStructureExit signal; ZeroMemory(signal);
               if(m_applyEntryPolicyToPreventionExits)
                 {
                  if(state.pendingStage<0 && state.structureAction==0 && !state.plan.sequence.pending)
                    {
                     MqlTick quote={};
                     if(SymbolInfoTick(m_symbol,quote))
                       {
                        datetime previousSeen[MARCO_OPPOSING_TF_SLOTS];
                        ArrayCopy(previousSeen,state.plan.sequence.seen);
                        int previousStep=state.plan.sequence.step; bool previousReversalDone=state.plan.reversalEntryDone;
                        SMarcoSequenceSignal sequence=ObserveOpposingSequence(state.plan,m_trades[i].openTime,TimeCurrent(),state.plan.direction==1 ? quote.bid : quote.ask);
                        bool advanced=previousReversalDone!=state.plan.reversalEntryDone || previousStep!=state.plan.sequence.step;
                        for(int cursor=0;cursor<MARCO_OPPOSING_TF_SLOTS;cursor++)
                           if(previousSeen[cursor]!=state.plan.sequence.seen[cursor]) advanced=true;
                        if(advanced && !CMarcoLiveStagedTP::Save(m_magic,m_trades[i].positionId,state))
                          { Print("[OPPOSING SEQUENCE ERROR] Cannot save event progress; no close submitted."); continue; }
                        if(sequence.step>0)
                           PrintFormat("[OPPOSING SEQUENCE SIGNAL] %s step=%d region=%s share=%.0f%% source=%s event=%s",
                                       m_symbol,sequence.step,sequence.profit ? "TP" : "SL",sequence.share*100,
                                       EnumToString((ENUM_TIMEFRAMES)sequence.tf),TimeToString(sequence.eventTime,TIME_DATE|TIME_SECONDS));
                       }
                    }
                 }
               else signal=CMarcoStructureExit::Evaluate(m_htfRejection,state.plan,m_trades[i].openTime,TimeCurrent(),m_tradeTF);
               if(!m_applyEntryPolicyToPreventionExits && m1LBContext!=NULL)
                 {
                  SMarcoStructureExit m1=CMarcoStructureExit::Evaluate(m1LBContext.rejectionHistory,state.plan,m_trades[i].openTime,TimeCurrent(),EntryFrame());
                  if(m1.action>signal.action) signal=m1;
                 }
               action=signal.action;
               // Never move targets underneath an unresolved market-close request.
               if(action==0 && state.structureAction==0 && state.pendingStage<0 && !state.plan.sequence.pending &&
                  CMarcoLiveStagedTP::Select(m_trades[i].positionId)>0 &&
                  MathAbs(PositionGetDouble(POSITION_VOLUME)-state.lots*state.plan.remaining)<SymbolInfoDouble(m_symbol,SYMBOL_VOLUME_STEP)*0.1)
                 {
                  if(ExtendFromNewLB(state.plan,state.extension,m_trades[i].openTime,TimeCurrent()) &&
                     !CMarcoLiveStagedTP::Save(m_magic,m_trades[i].positionId,state))
                     PrintFormat("[LB TP EXTEND ERROR] %s #%I64u: state save failed; broker protection unchanged.",m_symbol,m_trades[i].positionId);
                 }
               if(action>state.structureAction)
                  PrintFormat("[CHOCH EXIT SIGNAL] %s #%I64u %s source=%s LB=%s event=%s line=%.8f",
                              m_symbol,m_trades[i].positionId,action==2 ? "FULL" : "HALF + BE",EnumToString(signal.tf),
                              signal.lbId,TimeToString(signal.eventTime,TIME_DATE|TIME_SECONDS),signal.level);
              }
            bool updated=CMarcoLiveStagedTP::Manage(trade,m_magic,m_trades[i].positionId,m_symbol,
                           useVicinity,vicinityDistance,m_tpVicinityTF,action,m_fallbackRR);
            if(updated || CMarcoLiveStagedTP::Select(m_trades[i].positionId)==0)
              { RefreshTradeHistory(i); changed=true; }
           }
      return changed;
     }

   double            FindOpposingIND_TP(bool isBull, double entryPx, datetime sessionStart, datetime sessionEnd, double riskDist, double tpSpread, double tickSize, int digits)
     {
      double tp = 0.0;
      double bestDist = DBL_MAX;
      if(indLtf == NULL)
         return 0.0;

      for(int z = 0; z < indLtf.m_zones.Total(); z++)
        {
         CInducementZone* ind = (CInducementZone*)indLtf.m_zones.At(z);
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

   double            FindOpposingLB_TP(bool isBull, double entryPx, datetime sessionStart, datetime sessionEnd, double riskDist, double tpSpread, double tickSize, int digits)
     {
      double tp = 0.0;
      double bestDist = DBL_MAX;
      if(lbLogicLtf == NULL)
         return 0.0;

      for(int b = 0; b < lbLogicLtf.m_candidates.Total(); b++)
        {
         CLiquidityBlock* lb = (CLiquidityBlock*)lbLogicLtf.m_candidates.At(b);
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
               if(dist < bestDist)
                 {
                  bestDist = dist;
                  tp       = lb.zoneLow;
                 }
              }
           }
         else
           {
            if(lb.isBullish && lb.zoneHigh < entryPx)
              {
               double dist = entryPx - lb.zoneHigh;
               if(dist < bestDist)
                 {
                  bestDist = dist;
                  tp       = lb.zoneHigh;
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

   void              Init(string sym, ENUM_TIMEFRAMES trdTF, ENUM_TIMEFRAMES tpTF, double riskPct, double slPips,
                          int zzDep, double zzDev, ulong magic, string startTime, string endTime,
                          bool trkSwp, bool trkPost, int minTch, double prox, bool strctOrg, bool mrgCls,
                          double clsTol, bool expBnd, bool cDS, bool cOB, bool cSP, bool cFZ, bool cBB,
                          bool riskyMode = false, bool requireZZConf = true,
                          bool useFallbackTP = true, double fallbackRR = 1.0, string priceDiff = "Absolute",
                          bool blockLessRR = false, ENUM_TP_PRIORITY tpPriority1 = TP_PRIORITY_IND,
                          bool allowOverlapping = false, ENUM_SL_LOCATION slLocation = SL_LOCATION_LB_BOUNDARIES,
                          bool adjustTPForSpread = true, bool enableVicinityExit = true,
                          double tpVicinityPips = 1.0, ENUM_TIMEFRAMES tpVicinityTF = PERIOD_M1,
                          ENUM_MARCO_ENTRY_TF entryTF = ENTRY_TF_LB,
                          bool applyEntryPolicyToPreventionExits = false,
                          bool applySameRuleOnBothTypeOfLBs = false)
     {
      m_symbol                 = sym;
      m_tradeTF                = trdTF;
      m_tpTF                   = entryTF==ENTRY_TF_LB ? trdTF : (ENUM_TIMEFRAMES)entryTF; // Targets follow the entry timeframe.
      m_entryTF                = entryTF;
      m_riskPercent            = riskPct;
      m_slBufferPips           = slPips;
      m_zzDepth                = zzDep;
      m_zzDev                  = zzDev;
      m_magic                  = magic;
      m_startTime              = startTime;
      m_riskyMode              = riskyMode;
      m_applyEntryPolicyToPreventionExits = applyEntryPolicyToPreventionExits;
      m_applySameRuleOnBothTypeOfLBs = applySameRuleOnBothTypeOfLBs;
      m_requireZZConfirmation  = requireZZConf;
      m_useFallbackTP          = useFallbackTP;
      m_fallbackRR             = fallbackRR;
      m_blockLessRR            = blockLessRR;
      m_tpPriority1            = tpPriority1;
      m_allowOverlappingTrades = allowOverlapping;
      m_slLocation             = slLocation;
      m_priceDiff              = priceDiff;
      m_trackSweepsAnywhere     = trkSwp;
      m_trackPostIndCHoCH      = trkPost;
      m_minTouches             = minTch;
      m_proxPips               = prox;
      m_strictOrigin           = strctOrg;
      m_mergeClustered         = mrgCls;
      m_clusterTol             = clsTol;
      m_expandBounds           = expBnd;
      m_chkDS                  = cDS;
      m_chkOB                  = cOB;
      m_chkSP                  = cSP;
      m_chkFZ                  = cFZ;
      m_chkBB                  = cBB;

      m_adjustTPForSpread      = adjustTPForSpread;
      m_enableVicinityExit     = enableVicinityExit;
      m_tpVicinityPips         = tpVicinityPips;
      m_tpVicinityTF           = EntryFrame(); // Same candle clock as entry.
      PrintFormat("[ENTRY TIMEFRAME] %s setup=%s entry=%s; confirmation, targets, giveback and vicinity follow entry TF.",m_symbol,EnumToString(m_tradeTF),EnumToString(EntryFrame()));

      SMarcoSymbolUnits symbolUnits;
      double slBuffer=0.0;
      if(CMarcoSymbolUnits::Load(m_symbol, symbolUnits) &&
         CMarcoSymbolUnits::Buffer(m_slBufferPips, symbolUnits.pip, slBuffer))
         PrintFormat("[PIP UNITS] %s: pip=%.8f tick=%.8f legacy entry tolerance=%.8f pips -> %.8f price; SL placement uses configured InpSLBufferMode and rounds outward to ticks.",
                     m_symbol, symbolUnits.pip, symbolUnits.tick, m_slBufferPips, slBuffer);
      else
         PrintFormat("[PIP UNITS] %s: invalid price units or InpSLBufferPips; entries blocked until valid.", m_symbol);
      m_taken_setups.Clear();
      m_htf_lb_count = 0;
      ArrayResize(m_htf_lbs, 0);

      datetime sessionStart = GetSessionStartTime();
      ResetAndSync(sessionStart);
     }

   bool EnsureHistoryStart()
     {
      if(m_historyStart>0) return true;
      if(!CMarcoHistoryContext::ResolveStart(m_symbol,GetSessionStartTime(),m_historyStart)) return false;
      PrintFormat("[HISTORY WARMUP] %s %s: context from %s; midnight preserves ZigZag and market structure.",
                  m_symbol,EnumToString(m_tradeTF),TimeToString(m_historyStart,TIME_DATE|TIME_SECONDS));
      return true;
     }

   void              ResetAndSync(datetime startTime)
     {
      m_historyStart=0;
      CleanupEngines();
      ArrayResize(m_pivotConfirmations, 0);
      ResetM1EntryEngine();
      m1LBContext = new CMarcoM1LBContext();
      m1LBContext.Init(m_trackSweepsAnywhere, m_trackPostIndCHoCH, m_minTouches, m_proxPips,
                       m_strictOrigin, m_mergeClustered, m_clusterTol, m_expandBounds,
                       m_chkDS, m_chkOB, m_chkSP, m_chkFZ, m_chkBB, SymbolInfoDouble(m_symbol,SYMBOL_POINT),
                       m_applyEntryPolicyToPreventionExits,EntryFrame());

      Settings* sHtf = new Settings(m_zzDev, m_zzDepth, clrNONE, true, false, false, false, m_priceDiff);
      sHtf.draw = false;
      zzHtf = newInstance(sHtf);
      zzHtf.zoneStartTime = GetSessionStartTime();
      msHtf = new CMarketStructure();
      msHtf.Init(false, false, m_tradeTF);
      dsHtf = new CDemandSupplyLogic();
      spHtf = new CSwingPOILogic();
      obHtf = new COrderBlockLogic();
      fzHtf = new CFlipZoneLogic();
      bbHtf = new CBreakerBlockLogic();
      indHtf = new CInducementLogic();
      indHtf.Init(m_minTouches, m_proxPips, m_chkDS, m_chkOB, m_chkSP, m_chkFZ, m_chkBB, m_strictOrigin, m_mergeClustered, m_clusterTol, m_expandBounds);
      lbLogicHtf = new CLiquidityBlockLogic();
      lbLogicHtf.Init(m_trackSweepsAnywhere, m_trackPostIndCHoCH, SymbolInfoDouble(m_symbol,SYMBOL_POINT));

      Settings* sLtf = new Settings(m_zzDev, m_zzDepth, clrNONE, true, false, false, false, m_priceDiff);
      sLtf.draw = false;
      zzLtf = newInstance(sLtf);
      zzLtf.zoneStartTime = GetSessionStartTime();
      msLtf = new CMarketStructure();
      msLtf.Init(false, false, m_tpTF);
      dsLtf = new CDemandSupplyLogic();
      spLtf = new CSwingPOILogic();
      obLtf = new COrderBlockLogic();
      fzLtf = new CFlipZoneLogic();
      bbLtf = new CBreakerBlockLogic();
      indLtf = new CInducementLogic();
      indLtf.Init(m_minTouches, m_proxPips, m_chkDS, m_chkOB, m_chkSP, m_chkFZ, m_chkBB, m_strictOrigin, m_mergeClustered, m_clusterTol, m_expandBounds);
      lbLogicLtf = new CLiquidityBlockLogic();
      lbLogicLtf.Init(m_trackSweepsAnywhere, m_trackPostIndCHoCH, SymbolInfoDouble(m_symbol,SYMBOL_POINT));

      m_htf_lb_count   = 0;
      m_htf_bars_count = 0;
      m_ltf_bars_count = 0;
      m_last_htf_bar   = 0;
      m_last_ltf_bar   = 0;
      ArrayResize(m_htf_lbs, 0);

      if(!EnsureHistoryStart())
        {
         PrintFormat("[HISTORY WARMUP] %s %s: waiting for previous-day history; entries blocked.",m_symbol,EnumToString(m_tradeTF));
         return;
        }
      SyncTimeframe(m_tradeTF, m_historyStart, TimeCurrent(), zzHtf, msHtf, dsHtf, spHtf, obHtf, fzHtf, bbHtf, indHtf, lbLogicHtf, true);
      SyncTimeframe(m_tpTF,    m_historyStart, TimeCurrent(), zzLtf, msLtf, dsLtf, spLtf, obLtf, fzLtf, bbLtf, indLtf, lbLogicLtf, false);
      UpdateM1EntryEngine();
     }

   void              SyncTimeframe(ENUM_TIMEFRAMES tf, datetime startT, datetime endT,
                                   ZigZag* zz, CMarketStructure* ms, CDemandSupplyLogic* ds,
                                   CSwingPOILogic* sp, COrderBlockLogic* ob, CFlipZoneLogic* fz,
                                   CBreakerBlockLogic* bb, CInducementLogic* ind, CLiquidityBlockLogic* lbLgc,
                                   bool isHTF)
     {
      datetime currentBar = iTime(m_symbol, tf, 0);
      if(currentBar <= 0)
         return;
      if(endT >= currentBar)
         endT = currentBar - 1;
      if(endT < startT)
         return;
      MqlRates closedRates[];
      int rates_total = g_marcoCalculations.Rates(m_symbol, tf, startT, endT, closedRates);
      if(rates_total <= 0 || !CMarcoHistoryContext::HasPriorContext(closedRates[0].time,GetSessionStartTime()))
         return;

      double pipSize = GetPipSize(m_symbol);
      if(pipSize <= 0.0) return;

      if(isHTF)
        {
         m_htf_bars_count = rates_total;
         ArrayResize(m_htf_time, rates_total);
         ArrayResize(m_htf_open, rates_total);
         ArrayResize(m_htf_high, rates_total);
         ArrayResize(m_htf_low, rates_total);
         ArrayResize(m_htf_close, rates_total);
         ArrayResize(m_htf_vol, rates_total);
         for(int r = 0; r < rates_total; r++)
           {
            m_htf_time[r] = closedRates[r].time;
            m_htf_open[r] = closedRates[r].open;
            m_htf_high[r] = closedRates[r].high;
            m_htf_low[r] = closedRates[r].low;
            m_htf_close[r] = closedRates[r].close;
            m_htf_vol[r] = closedRates[r].tick_volume;
           }

         for(int i = 0; i < m_htf_bars_count; i++)
           {
            zz.update(m_htf_high[i], m_htf_low[i], m_htf_time[i], m_htf_vol[i], i, true, false);
            CapturePivotConfirmations(zz, m_htf_time[i] + PeriodSeconds(tf));
            ms.Update(i, m_htf_time, m_htf_high, m_htf_low, m_htf_close, zz);
            ds.DetectPOIs(i, m_htf_time, m_htf_high, m_htf_low, zz);
            ds.UpdateMitigation(m_htf_close[i]);
            sp.DetectPOIs(i, m_htf_time, m_htf_high, m_htf_low, zz);
            sp.UpdateMitigation(m_htf_close[i]);
            ob.DetectPOIs(i, m_htf_time, m_htf_high, m_htf_low, zz);
            ob.UpdateMitigation(m_htf_close[i]);
            fz.DetectFlipZones(i, m_htf_time, m_htf_high, m_htf_low, m_htf_close, zz, ms, ds);
            fz.UpdateMitigation(m_htf_close[i]);
            bb.DetectBreakers(zz, ds, sp, ob, fz);
            bb.UpdateMitigation(m_htf_high[i], m_htf_low[i], m_htf_time[i]);
            ind.Process(i, m_htf_time, m_htf_open, m_htf_high, m_htf_low, m_htf_close, zz, ms, ds, sp, ob, fz, bb, pipSize);

            if(lbLgc != NULL)
              {
               lbLgc.Process(i, m_htf_time, m_htf_high, m_htf_low, ms, sp, ind, zz);
               int cur_count  = lbLgc.m_liquidity_blocks.Total();

               if(cur_count > 0)
                 {
                  for(int b = 0; b < cur_count; b++)
                    {
                     CLiquidityBlock* src = (CLiquidityBlock*)lbLgc.m_liquidity_blocks.At(b);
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
                     m_htf_lbs[sz].confirmedTime        = m_htf_time[i];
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

                     double buffer = m_slBufferPips * pipSize;
                     bool isMit = false;
                     datetime mitTime = 0;

                     for(int j = i; j < m_htf_bars_count; j++)
                       {
                        if(src.isBullish)
                          {
                           if(m_htf_low[j] < src.zoneLow - buffer)
                             {
                              isMit = true;
                              mitTime = m_htf_time[j];
                              break;
                             }
                          }
                        else
                          {
                           if(m_htf_high[j] > src.zoneHigh + buffer)
                             {
                              isMit = true;
                              mitTime = m_htf_time[j];
                              break;
                             }
                          }
                       }

                     datetime fpTime = 0, fpConfTime = 0;
                     double fpPrice = 0.0;
                     int pivotTouches = CountTouchingPivots(src.isBullish, src.zoneHigh, src.zoneLow, buffer,
                                                            m_htf_time[i], endT, zz, fpTime, fpPrice, fpConfTime);
                     if(m_entryTF != ENTRY_TF_LB)
                        pivotTouches = 0;

                     if(!m_riskyMode)
                       {
                        if(isMit || pivotTouches > 0)
                          {
                           m_htf_lbs[sz].touchCount     = MathMax(1, pivotTouches);
                           m_htf_lbs[sz].isMitigated    = true;
                           m_htf_lbs[sz].mitigationTime = mitTime > 0 ? mitTime : fpTime;
                          }
                        else
                          {
                           m_htf_lbs[sz].touchCount     = 0;
                           m_htf_lbs[sz].isMitigated    = false;
                           m_htf_lbs[sz].mitigationTime = 0;
                          }
                       }
                     else
                       {
                        m_htf_lbs[sz].touchCount     = pivotTouches;
                        m_htf_lbs[sz].isMitigated    = isMit;
                        m_htf_lbs[sz].mitigationTime = mitTime;
                       }

                     m_htf_lbs[sz].nomenclature   = src.GetNomenclature(ms.tf_str());
                     m_htf_lb_count++;
                    }
                 }

               // Reconstruct the same entry arm time during bootstrap. The
               // optional guardrail policy uses this same chronological latch.
               for(int cached = 0; cached < ArraySize(m_htf_lbs); cached++)
                 {
                  if(m_htf_lbs[cached].entryTriggerTime > 0 || !m_htf_lbs[cached].sourceActive)
                     continue;
                  for(int b = 0; b < lbLgc.m_liquidity_blocks.Total(); b++)
                    {
                     CLiquidityBlock* src = (CLiquidityBlock*)lbLgc.m_liquidity_blocks.At(b);
                     if(src == NULL || CheckPointer(src) != POINTER_DYNAMIC || src.id != m_htf_lbs[cached].id)
                        continue;
                     m_htf_lbs[cached].triggerType = src.triggerType;
                     m_htf_lbs[cached].sweepLineTime = src.sweepLineTime;
                     break;
                    }
                  datetime structureTime = lbLgc.RegisteredQualificationTime(m_htf_lbs[cached].id,ms,m_htf_time[i]);
                  if(structureTime > 0)
                     m_htf_lbs[cached].entryTriggerTime = m_htf_time[i];
                 }

               for(int cached = 0; cached < ArraySize(m_htf_lbs); cached++)
                 {
                  bool foundSource = false;
                  for(int b = 0; b < lbLgc.m_liquidity_blocks.Total(); b++)
                    {
                     CLiquidityBlock* src = (CLiquidityBlock*)lbLgc.m_liquidity_blocks.At(b);
                     if(src == NULL || CheckPointer(src) != POINTER_DYNAMIC || src.id != m_htf_lbs[cached].id)
                        continue;

                     foundSource = true;
                     m_htf_lbs[cached].triggerType          = src.triggerType;
                     m_htf_lbs[cached].zoneHigh             = src.zoneHigh;
                     m_htf_lbs[cached].zoneLow              = src.zoneLow;
                     m_htf_lbs[cached].sweepLineTime        = src.sweepLineTime;
                     m_htf_lbs[cached].inducementOriginTime = src.inducementOriginTime;
                     m_htf_lbs[cached].causalChochTime = src.causalChochTime;
                     m_htf_lbs[cached].nomenclature         = src.GetNomenclature(ms.tf_str());
                     break;
                    }
                  if(!foundSource && m_htf_lbs[cached].sourceActive)
                    {
                     m_htf_lbs[cached].sourceActive = false;
                  if(NearbyPending(cached))
                    {
                     bool physicallyMitigated=m_htf_lbs[cached].isMitigated;
                     for(int z=0;z<lbLogicHtf.m_candidates.Total();z++)
                       {
                        CLiquidityBlock *source=(CLiquidityBlock*)lbLogicHtf.m_candidates.At(z);
                        if(source!=NULL && source.id==m_htf_lbs[cached].id && source.isMitigated) physicallyMitigated=true;
                       }
                     if(CMarcoNearbyIndWait::KeepAfterRemoval(m_htf_lbs[cached].opposingWait,physicallyMitigated))
                       { m_htf_lbs[cached].isMitigated=true; continue; }
                    }
                     CTradeRejection::Retire(m_htf_lbs[cached].touchCount, m_htf_lbs[cached].isMitigated,
                                             m_htf_lbs[cached].mitigationTime, m_htf_time[i] + PeriodSeconds(tf));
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
                                 TimeToString(m_htf_time[i] + PeriodSeconds(tf), TIME_DATE|TIME_SECONDS));
                    }
                 }
               m_setupOpposingLBEntry.Capture(lbLgc,ms,m_htf_time[i]+PeriodSeconds(tf),m_htf_low[i],m_htf_high[i]);
            CaptureSetupIndContext(ind,ms,m_htf_time[i]+PeriodSeconds(tf),m_htf_low[i],m_htf_high[i]);
               CaptureRejectionContext(ms, lbLgc, ind, m_htf_time[i] + PeriodSeconds(tf), m_htfRejection);
               AuditChochTouches(m_htf_time[i], m_htf_low[i], m_htf_high[i], m_htf_time[i] + PeriodSeconds(tf), zz, tf, m_htfRejection);
              }
           }
         m_last_htf_bar = m_htf_time[m_htf_bars_count - 1];
        }
      else
        {
         m_ltf_bars_count = rates_total;
         ArrayResize(m_ltf_time, rates_total);
         ArrayResize(m_ltf_open, rates_total);
         ArrayResize(m_ltf_high, rates_total);
         ArrayResize(m_ltf_low, rates_total);
         ArrayResize(m_ltf_close, rates_total);
         ArrayResize(m_ltf_vol, rates_total);
         for(int r = 0; r < rates_total; r++)
           {
            m_ltf_time[r] = closedRates[r].time;
            m_ltf_open[r] = closedRates[r].open;
            m_ltf_high[r] = closedRates[r].high;
            m_ltf_low[r] = closedRates[r].low;
            m_ltf_close[r] = closedRates[r].close;
            m_ltf_vol[r] = closedRates[r].tick_volume;
           }

         for(int i = 0; i < m_ltf_bars_count; i++)
           {
            zz.update(m_ltf_high[i], m_ltf_low[i], m_ltf_time[i], m_ltf_vol[i], i, true, false);
            ms.Update(i, m_ltf_time, m_ltf_high, m_ltf_low, m_ltf_close, zz);
            ds.DetectPOIs(i, m_ltf_time, m_ltf_high, m_ltf_low, zz);
            ds.UpdateMitigation(m_ltf_close[i]);
            sp.DetectPOIs(i, m_ltf_time, m_ltf_high, m_ltf_low, zz);
            sp.UpdateMitigation(m_ltf_close[i]);
            ob.DetectPOIs(i, m_ltf_time, m_ltf_high, m_ltf_low, zz);
            ob.UpdateMitigation(m_ltf_close[i]);
            fz.DetectFlipZones(i, m_ltf_time, m_ltf_high, m_ltf_low, m_ltf_close, zz, ms, ds);
            fz.UpdateMitigation(m_ltf_close[i]);
            bb.DetectBreakers(zz, ds, sp, ob, fz);
            bb.UpdateMitigation(m_ltf_high[i], m_ltf_low[i], m_ltf_time[i]);
            ind.Process(i, m_ltf_time, m_ltf_open, m_ltf_high, m_ltf_low, m_ltf_close, zz, ms, ds, sp, ob, fz, bb, pipSize);
            if(lbLgc != NULL)
               lbLgc.Process(i, m_ltf_time, m_ltf_high, m_ltf_low, ms, sp, ind, zz);
           }
         m_last_ltf_bar = m_ltf_time[m_ltf_bars_count - 1];
        }
     }

   void              UpdateM1EntryEngine()
     {
      if(!EnsureHistoryStart()) return;
      if(zzEntry == NULL)
         return;
      datetime currentBar = g_marcoCalculations.BarTime(m_symbol, EntryFrame());
      datetime from = m_last_entry_bar > 0 ? m_last_entry_bar + 1 : m_historyStart;
      if(currentBar <= 0 || from >= currentBar ||
         (m_last_entry_bar > 0 && m_last_entry_bar + PeriodSeconds(EntryFrame()) >= currentBar))
         return;
      MqlRates closedRates[];
      int count = g_marcoCalculations.Rates(m_symbol, EntryFrame(), from, currentBar - 1, closedRates);
      if(m_last_entry_bar==0 && count>0 && !CMarcoHistoryContext::HasPriorContext(closedRates[0].time,GetSessionStartTime())) return;
      for(int r = 0; r < count; r++)
         FeedM1EntryBar(closedRates[r].time, closedRates[r].open, closedRates[r].high, closedRates[r].low, closedRates[r].close, closedRates[r].tick_volume);
     }

   void              UpdateLiveEngines()
     {
      if(!EnsureHistoryStart()) return;
      double pipSize = GetPipSize(m_symbol);
      if(pipSize <= 0.0) return;

      datetime htfCurrent = g_marcoCalculations.BarTime(m_symbol, m_tradeTF);
      datetime htfFrom = (m_last_htf_bar > 0) ? m_last_htf_bar + 1 : m_historyStart;
      if(htfCurrent > htfFrom && (m_entryTF == ENTRY_TF_LB || m_last_htf_bar == 0 ||
                                  m_last_htf_bar + PeriodSeconds(m_tradeTF) < htfCurrent))
        {
         MqlRates htfRates[];
         int copied = g_marcoCalculations.Rates(m_symbol, m_tradeTF, htfFrom, htfCurrent - 1, htfRates);
         if(m_last_htf_bar==0 && copied>0 && !CMarcoHistoryContext::HasPriorContext(htfRates[0].time,GetSessionStartTime())) return;
         for(int r = 0; r < copied; r++)
           {
            int new_i = m_htf_bars_count;
            m_htf_bars_count++;
            ArrayResize(m_htf_time, m_htf_bars_count);
            ArrayResize(m_htf_open, m_htf_bars_count);
            ArrayResize(m_htf_high, m_htf_bars_count);
            ArrayResize(m_htf_low, m_htf_bars_count);
            ArrayResize(m_htf_close, m_htf_bars_count);
            ArrayResize(m_htf_vol, m_htf_bars_count);

            m_htf_time[new_i]  = htfRates[r].time;
            m_htf_open[new_i]  = htfRates[r].open;
            m_htf_high[new_i]  = htfRates[r].high;
            m_htf_low[new_i]   = htfRates[r].low;
            m_htf_close[new_i] = htfRates[r].close;
            m_htf_vol[new_i]   = htfRates[r].tick_volume;

            zzHtf.update(m_htf_high[new_i], m_htf_low[new_i], m_htf_time[new_i], m_htf_vol[new_i], new_i, true, false);
            CapturePivotConfirmations(zzHtf, m_htf_time[new_i] + PeriodSeconds(m_tradeTF));

            msHtf.Update(new_i, m_htf_time, m_htf_high, m_htf_low, m_htf_close, zzHtf);
            dsHtf.DetectPOIs(new_i, m_htf_time, m_htf_high, m_htf_low, zzHtf);
            dsHtf.UpdateMitigation(m_htf_close[new_i]);
            spHtf.DetectPOIs(new_i, m_htf_time, m_htf_high, m_htf_low, zzHtf);
            spHtf.UpdateMitigation(m_htf_close[new_i]);
            obHtf.DetectPOIs(new_i, m_htf_time, m_htf_high, m_htf_low, zzHtf);
            obHtf.UpdateMitigation(m_htf_close[new_i]);
            fzHtf.DetectFlipZones(new_i, m_htf_time, m_htf_high, m_htf_low, m_htf_close, zzHtf, msHtf, dsHtf);
            fzHtf.UpdateMitigation(m_htf_close[new_i]);
            bbHtf.DetectBreakers(zzHtf, dsHtf, spHtf, obHtf, fzHtf);
            bbHtf.UpdateMitigation(m_htf_high[new_i], m_htf_low[new_i], m_htf_time[new_i]);
            indHtf.Process(new_i, m_htf_time, m_htf_open, m_htf_high, m_htf_low, m_htf_close, zzHtf, msHtf, dsHtf, spHtf, obHtf, fzHtf, bbHtf, pipSize);

            lbLogicHtf.Process(new_i, m_htf_time, m_htf_high, m_htf_low, msHtf, spHtf, indHtf, zzHtf);
            int curCount  = lbLogicHtf.m_liquidity_blocks.Total();

            if(curCount > 0)
              {
               for(int b = 0; b < curCount; b++)
                 {
                  CLiquidityBlock* src = (CLiquidityBlock*)lbLogicHtf.m_liquidity_blocks.At(b);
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
                  m_htf_lbs[sz].confirmedTime        = m_htf_time[new_i];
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
                  m_htf_lbs[sz].nomenclature         = src.GetNomenclature(msHtf.tf_str());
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
               for(int b = 0; b < lbLogicHtf.m_liquidity_blocks.Total(); b++)
                 {
                  CLiquidityBlock* src = (CLiquidityBlock*)lbLogicHtf.m_liquidity_blocks.At(b);
                  if(src == NULL || CheckPointer(src) != POINTER_DYNAMIC || src.id != m_htf_lbs[cached].id)
                     continue;
                  m_htf_lbs[cached].triggerType = src.triggerType;
                  m_htf_lbs[cached].sweepLineTime = src.sweepLineTime;
                  break;
                 }
               datetime structureTime = lbLogicHtf.RegisteredQualificationTime(m_htf_lbs[cached].id,msHtf,m_htf_time[new_i]);
               if(structureTime <= 0)
                  continue;
               m_htf_lbs[cached].entryTriggerTime = m_htf_time[new_i];
               PrintFormat("[ENTRY LB ARMED] %s %s LB=%s side=%s trigger=%s entry_structure=%s available=%s",
                           m_symbol,EnumToString(m_tradeTF),m_htf_lbs[cached].id,
                           m_htf_lbs[cached].isBullish ? "BL" : "BR",
                           EnumToString(m_htf_lbs[cached].triggerType),
                           TimeToString(structureTime,TIME_DATE|TIME_MINUTES),
                           TimeToString(m_htf_time[new_i]+PeriodSeconds(m_tradeTF),TIME_DATE|TIME_MINUTES));
              }

            for(int cached = 0; cached < ArraySize(m_htf_lbs); cached++)
              {
               bool foundSource = false;
               for(int b = 0; b < lbLogicHtf.m_liquidity_blocks.Total(); b++)
                 {
                  CLiquidityBlock* src = (CLiquidityBlock*)lbLogicHtf.m_liquidity_blocks.At(b);
                  if(src == NULL || CheckPointer(src) != POINTER_DYNAMIC || src.id != m_htf_lbs[cached].id)
                     continue;

                  foundSource = true;
                  m_htf_lbs[cached].triggerType          = src.triggerType;
                  m_htf_lbs[cached].zoneHigh             = src.zoneHigh;
                  m_htf_lbs[cached].zoneLow              = src.zoneLow;
                  m_htf_lbs[cached].sweepLineTime        = src.sweepLineTime;
                  m_htf_lbs[cached].inducementOriginTime = src.inducementOriginTime;
                  m_htf_lbs[cached].causalChochTime = src.causalChochTime;
                  m_htf_lbs[cached].nomenclature         = src.GetNomenclature(msHtf.tf_str());
                  break;
                 }
               if(!foundSource && m_htf_lbs[cached].sourceActive)
                 {
                  m_htf_lbs[cached].sourceActive = false;
                  if(NearbyPending(cached))
                    {
                     bool physicallyMitigated=m_htf_lbs[cached].isMitigated;
                     for(int z=0;z<lbLogicHtf.m_candidates.Total();z++)
                       {
                        CLiquidityBlock *source=(CLiquidityBlock*)lbLogicHtf.m_candidates.At(z);
                        if(source!=NULL && source.id==m_htf_lbs[cached].id && source.isMitigated) physicallyMitigated=true;
                       }
                     if(CMarcoNearbyIndWait::KeepAfterRemoval(m_htf_lbs[cached].opposingWait,physicallyMitigated))
                       { m_htf_lbs[cached].isMitigated=true; continue; }
                    }
                  CTradeRejection::Retire(m_htf_lbs[cached].touchCount, m_htf_lbs[cached].isMitigated,
                                          m_htf_lbs[cached].mitigationTime, m_htf_time[new_i] + PeriodSeconds(m_tradeTF));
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
                              TimeToString(m_htf_time[new_i] + PeriodSeconds(m_tradeTF), TIME_DATE|TIME_SECONDS));
                 }
              }
            m_setupOpposingLBEntry.Capture(lbLogicHtf,msHtf,m_htf_time[new_i]+PeriodSeconds(m_tradeTF),m_htf_low[new_i],m_htf_high[new_i]);
            CaptureSetupIndContext(indHtf,msHtf,m_htf_time[new_i]+PeriodSeconds(m_tradeTF),m_htf_low[new_i],m_htf_high[new_i]);
            CaptureRejectionContext(msHtf, lbLogicHtf, indHtf, m_htf_time[new_i] + PeriodSeconds(m_tradeTF), m_htfRejection);
            AuditChochTouches(m_htf_time[new_i], m_htf_low[new_i], m_htf_high[new_i], m_htf_time[new_i] + PeriodSeconds(m_tradeTF), zzHtf, m_tradeTF, m_htfRejection);
            m_last_htf_bar = htfRates[r].time;
           }
        }

      datetime ltfCurrent = g_marcoCalculations.BarTime(m_symbol, m_tpTF);
      datetime ltfFrom = (m_last_ltf_bar > 0) ? m_last_ltf_bar + 1 : m_historyStart;
      if(ltfCurrent > ltfFrom && (m_entryTF == ENTRY_TF_LB || m_last_ltf_bar == 0 ||
                                  m_last_ltf_bar + PeriodSeconds(m_tpTF) < ltfCurrent))
        {
         MqlRates ltfRates[];
         int copied = g_marcoCalculations.Rates(m_symbol, m_tpTF, ltfFrom, ltfCurrent - 1, ltfRates);
         if(m_last_ltf_bar==0 && copied>0 && !CMarcoHistoryContext::HasPriorContext(ltfRates[0].time,GetSessionStartTime())) return;
         for(int r = 0; r < copied; r++)
           {
            int new_ltf_i = m_ltf_bars_count;
            m_ltf_bars_count++;
            ArrayResize(m_ltf_time, m_ltf_bars_count);
            ArrayResize(m_ltf_open, m_ltf_bars_count);
            ArrayResize(m_ltf_high, m_ltf_bars_count);
            ArrayResize(m_ltf_low, m_ltf_bars_count);
            ArrayResize(m_ltf_close, m_ltf_bars_count);
            ArrayResize(m_ltf_vol, m_ltf_bars_count);

            m_ltf_time[new_ltf_i]  = ltfRates[r].time;
            m_ltf_open[new_ltf_i]  = ltfRates[r].open;
            m_ltf_high[new_ltf_i]  = ltfRates[r].high;
            m_ltf_low[new_ltf_i]   = ltfRates[r].low;
            m_ltf_close[new_ltf_i] = ltfRates[r].close;
            m_ltf_vol[new_ltf_i]   = ltfRates[r].tick_volume;

            zzLtf.update(m_ltf_high[new_ltf_i], m_ltf_low[new_ltf_i], m_ltf_time[new_ltf_i], m_ltf_vol[new_ltf_i], new_ltf_i, true, false);

            msLtf.Update(new_ltf_i, m_ltf_time, m_ltf_high, m_ltf_low, m_ltf_close, zzLtf);
            dsLtf.DetectPOIs(new_ltf_i, m_ltf_time, m_ltf_high, m_ltf_low, zzLtf);
            dsLtf.UpdateMitigation(m_ltf_close[new_ltf_i]);
            spLtf.DetectPOIs(new_ltf_i, m_ltf_time, m_ltf_high, m_ltf_low, zzLtf);
            spLtf.UpdateMitigation(m_ltf_close[new_ltf_i]);
            obLtf.DetectPOIs(new_ltf_i, m_ltf_time, m_ltf_high, m_ltf_low, zzLtf);
            obLtf.UpdateMitigation(m_ltf_close[new_ltf_i]);
            fzLtf.DetectFlipZones(new_ltf_i, m_ltf_time, m_ltf_high, m_ltf_low, m_ltf_close, zzLtf, msLtf, dsLtf);
            fzLtf.UpdateMitigation(m_ltf_close[new_ltf_i]);
            bbLtf.DetectBreakers(zzLtf, dsLtf, spLtf, obLtf, fzLtf);
            bbLtf.UpdateMitigation(m_ltf_high[new_ltf_i], m_ltf_low[new_ltf_i], m_ltf_time[new_ltf_i]);
            indLtf.Process(new_ltf_i, m_ltf_time, m_ltf_open, m_ltf_high, m_ltf_low, m_ltf_close, zzLtf, msLtf, dsLtf, spLtf, obLtf, fzLtf, bbLtf, pipSize);
            lbLogicLtf.Process(new_ltf_i, m_ltf_time, m_ltf_high, m_ltf_low, msLtf, spLtf, indLtf, zzLtf);

            m_last_ltf_bar = ltfRates[r].time;
           }
        }
     }

   //+------------------------------------------------------------------+
   //| Active TP Vicinity & Opposite Candle Exit Engine              |
   //+------------------------------------------------------------------+
   void              CheckTPVicinityRejection(CTrade &trade, CWhatsAppAgent &wa, bool sendWaAlert)
     {
      if(!m_enableVicinityExit)
         return;

      CPositionInfo pos;
      int total = PositionsTotal();
      if(total == 0)
         return;

      double pipSize = GetPipSize(m_symbol);
      if(pipSize <= 0.0) return;
      double bid = SymbolInfoDouble(m_symbol, SYMBOL_BID);
      double ask = SymbolInfoDouble(m_symbol, SYMBOL_ASK);

      for(int i = total - 1; i >= 0; i--)
        {
         if(!pos.SelectByIndex(i))
            continue;

         if(pos.Symbol() != m_symbol || pos.Magic() != m_magic)
            continue;

         if(FileIsExist(CMarcoLiveStagedTP::Path(m_magic,(ulong)PositionGetInteger(POSITION_IDENTIFIER)))) continue;
         ulong  ticket  = pos.Ticket();
         double posTP   = pos.TakeProfit();
         double posOpen = pos.PriceOpen();
         double vicinityDistance=0.0;
         if(!CMarcoTPVicinity::Distance(m_tpVicinityPips,pipSize,posOpen,vicinityDistance)) continue;

         if(posTP <= 0.0)
            continue;

         ENUM_POSITION_TYPE pType = pos.PositionType();
         string gvKey = "MIE_Vic_" + IntegerToString(ticket);

         // 1. Arm Vicinity State within the configured price distance of TP
         bool isCurrentlyInVicinity = false;
         if(pType == POSITION_TYPE_BUY)
           {
            if(bid >= (posTP - vicinityDistance))
               isCurrentlyInVicinity = true;
           }
         else if(pType == POSITION_TYPE_SELL)
           {
            if(ask <= (posTP + vicinityDistance))
               isCurrentlyInVicinity = true;
           }

         if(isCurrentlyInVicinity && !GlobalVariableCheck(gvKey))
           {
            GlobalVariableSet(gvKey, (double)TimeCurrent());
            PrintFormat("🎯 [TP VICINITY ARMED] %s Position #%I64u reached within %.8f price units of TP (TP: %.5f). Monitoring %s closed candle rejection...",
                        m_symbol, ticket, vicinityDistance, posTP, EnumToString(m_tpVicinityTF));
           }

         // 2. Check for Rejection on Candle Close
         if(GlobalVariableCheck(gvKey))
           {
            datetime barTime = iTime(m_symbol, m_tpVicinityTF, 1);
            if(barTime == 0)
               continue;

            string gvBarKey = "MIE_VicBar_" + IntegerToString(ticket);
            datetime lastBarChecked = (datetime)GlobalVariableGet(gvBarKey);

            if(barTime != lastBarChecked)
              {
               GlobalVariableSet(gvBarKey, (double)barTime);

               double open1  = iOpen(m_symbol, m_tpVicinityTF, 1);
               double close1 = iClose(m_symbol, m_tpVicinityTF, 1);

               bool rejectionTriggered = false;

               // BUY Position: Bearish candle rejection (Close < Open)
               if(pType == POSITION_TYPE_BUY && close1 < open1)
                  rejectionTriggered = true;

               // SELL Position: Bullish candle rejection (Close > Open)
               if(pType == POSITION_TYPE_SELL && close1 > open1)
                  rejectionTriggered = true;

               if(rejectionTriggered)
                 {
                  PrintFormat("⚡ [TP VICINITY REJECTION] %s Position #%I64u formed opposite candle on %s after reaching 1-pip TP zone! Closing at market.",
                              m_symbol, ticket, EnumToString(m_tpVicinityTF));

                  trade.SetAsyncMode(false);
                  if(trade.PositionClose(ticket))
                    {
                     GlobalVariableDel(gvKey);
                     GlobalVariableDel(gvBarKey);

                     double realizedPnl = pos.Profit() + pos.Swap() + pos.Commission();

                     if(sendWaAlert)
                       {
                        string msg = GetWAHeader() + StringFormat(
                           "🎯 *TP VICINITY EXIT (REJECTION)*\n"
                           "━━━━━━━━━━━━━━━━━━━━━━\n"
                           "📌 *Symbol:* %s\n"
                           "🎫 *Ticket:* #%I64u\n"
                           "🕯️ *Trigger:* Opposite %s Candle Rejection\n"
                           "💵 *Exit Price:* %.5f (Near TP: %.5f)\n"
                           "💰 *Realized P/L:* %s$%.2f",
                           m_symbol, ticket, EnumToString(m_tpVicinityTF),
                           (pType == POSITION_TYPE_BUY ? bid : ask), posTP,
                           (realizedPnl >= 0 ? "+" : "-"), MathAbs(realizedPnl));
                        wa.SendMessage(msg);
                       }
                    }
                 }
              }
           }
        }
     }

   string m_replacementSetup;

   bool CandidatePositionsReady(bool isBull)
     {
      MqlTick quote={}; bool opposite=false;
      if(!SymbolInfoTick(m_symbol,quote) ||
         !CMarcoQualifiedReversal::Ready(m_symbol,m_magic,isBull,quote,opposite)) return false;
      CPositionInfo position;
      for(int p=PositionsTotal()-1;p>=0;p--)
        {
         if(!position.SelectByIndex(p)) return false;
         if(position.Symbol()!=m_symbol) continue;
         bool same=position.PositionType()==(isBull ? POSITION_TYPE_BUY : POSITION_TYPE_SELL);
         // Netting may replace a losing opposite, but must never merge a same-side plan.
         if(same && AccountInfoInteger(ACCOUNT_MARGIN_MODE)!=ACCOUNT_MARGIN_MODE_RETAIL_HEDGING) return false;
         if(!same || position.Magic()!=m_magic) continue;
         double target=position.TakeProfit(); SMarcoLiveTPState state;
         if(CMarcoLiveStagedTP::Load(m_magic,(ulong)PositionGetInteger(POSITION_IDENTIFIER),state))
            target=state.plan.price[CMarcoStagedTP::Primary(state.plan)];
         double direction=isBull ? 1.0 : -1.0;
         if(CTradeRejection::Overlap(m_allowOverlappingTrades,direction*(target-position.PriceOpen()),
                                    direction*(position.PriceCurrent()-position.PriceOpen()))) return false;
        }
      return true;
     }

   void              ProcessLive(CTrade &trade, CWhatsAppAgent &wa, bool sendWaAlert, bool clusterStateReady, bool replacementRecheck=false)
     {
      string replacementSetup=m_replacementSetup;
      if(replacementRecheck || !CMarcoQualifiedReversal::Pending(m_symbol,m_magic)) m_replacementSetup="";
      if(GetPipSize(m_symbol) <= 0.0) return;
      UpdateLiveEngines();
      UpdateM1EntryEngine();
      bool entryAllowed = clusterStateReady && CTradeRejection::ExecutionAllowed(TerminalInfoInteger(TERMINAL_TRADE_ALLOWED), MQLInfoInteger(MQL_TRADE_ALLOWED),
                          AccountInfoInteger(ACCOUNT_TRADE_ALLOWED), AccountInfoInteger(ACCOUNT_TRADE_EXPERT),
                          TimeCurrent(), m_nextEntryAttempt) &&
                          m_historyStart>0 && m_last_htf_bar>0 && m_last_ltf_bar>0 &&
                          m_last_entry_bar > 0 && m_last_entry_bar >= iTime(m_symbol, EntryFrame(), 1);
      // Direction-dependent concurrency is checked after the candidate's entry filters.
      // Rejection tracking still runs while execution is temporarily blocked.

      double ask = SymbolInfoDouble(m_symbol, SYMBOL_ASK);
      double bid = SymbolInfoDouble(m_symbol, SYMBOL_BID);
      MqlTick scanTick = {};
      if(m_entryTF != ENTRY_TF_LB)
        {
         if(!SymbolInfoTick(m_symbol, scanTick) || scanTick.bid <= 0.0 || scanTick.ask <= 0.0)
            return;
         bid = scanTick.bid;
         ask = scanTick.ask;
        }
      if(m_entryTF == ENTRY_TF_LB && !entryAllowed)
        {
         // Apply the new permanent guard without changing legacy retry/expiry behavior.
         AuditChochTouches(TimeCurrent(), bid, bid, TimeCurrent(), zzHtf, m_tradeTF, m_htfRejection);
         if(m1LBContext != NULL)
            AuditChochTouches(TimeCurrent(), bid, bid, TimeCurrent(), zzEntry, EntryFrame(), m1LBContext.rejectionHistory);
         return;
        }
      int digits = (int)SymbolInfoInteger(m_symbol, SYMBOL_DIGITS);
      double pipSize = GetPipSize(m_symbol);
      if(pipSize <= 0.0) return;
      double point = SymbolInfoDouble(m_symbol, SYMBOL_POINT);
      long stopsLevel = SymbolInfoInteger(m_symbol, SYMBOL_TRADE_STOPS_LEVEL);
      double minStopDist = stopsLevel * point;

      datetime sessionStart = GetSessionStartTime(); // Sharp 00:00:00 of current day
      datetime sessionEnd   = sessionStart + 86399;   // 23:59:59 of current day

      for(int k = 0; k < m_htf_lb_count; k++)
        {
         if(replacementSetup!="" && m_htf_lbs[k].id!=replacementSetup) continue;
         if(m_htf_lbs[k].entryTriggerTime <= 0)
            continue;
         if(EntryUnavailable(k))
            continue;

         // Strict 00:00:00 Daily Structural Creation Enforcement
         if(m_htf_lbs[k].triggerType == LB_TRIGGER_BL_BSL || m_htf_lbs[k].triggerType == LB_TRIGGER_BR_SSL ||
            m_htf_lbs[k].triggerType == LB_TRIGGER_BL_IND_BSL || m_htf_lbs[k].triggerType == LB_TRIGGER_BR_IND_SSL)
           {
            if(CTradeRejection::OutsideSession(m_htf_lbs[k].sweepLineTime, m_htf_lbs[k].createdTime, m_htf_lbs[k].confirmedTime, sessionStart))
               continue;
           }

         if(m_htf_lbs[k].triggerType == LB_TRIGGER_BL_IND || m_htf_lbs[k].triggerType == LB_TRIGGER_BR_IND)
           {
            if(CTradeRejection::OutsideSession(m_htf_lbs[k].inducementOriginTime, m_htf_lbs[k].createdTime, m_htf_lbs[k].confirmedTime, sessionStart))
               continue;
           }

         datetime eligibleTime = m_htf_lbs[k].entryTriggerTime + PeriodSeconds(m_tradeTF);
         if(CTradeRejection::Unconfirmed(m_htf_lbs[k].entryTriggerTime, PeriodSeconds(m_tradeTF), TimeCurrent()))
            continue;

         double buffer = m_slBufferPips * pipSize;
         bool isBull   = m_htf_lbs[k].isBullish;
         double zHigh  = m_htf_lbs[k].zoneHigh;
         double zLow   = m_htf_lbs[k].zoneLow;

         int preConfTouches = 0;
         bool preConfMitigated = false;

         for(int j = 0; j < m_htf_bars_count; j++)
           {
            if(m_htf_time[j] <= m_htf_lbs[k].createdTime)
               continue;
            if(m_htf_time[j] > m_htf_lbs[k].entryTriggerTime)
               break;

            if(isBull)
              {
               if(m_htf_low[j] <= zHigh)
                  preConfTouches++;
               if(m_htf_low[j] < (zLow - buffer))
                  preConfMitigated = true;
              }
            else
              {
               if(m_htf_high[j] >= zLow)
                  preConfTouches++;
               if(m_htf_high[j] > (zHigh + buffer))
                  preConfMitigated = true;
              }
           }

         datetime dummyFpTime = 0, dummyConfTime = 0;
         double dummyFpPrice = 0.0;
         int preConfPivots = CountTouchingPivots(isBull, zHigh, zLow, buffer,
                                                 m_htf_lbs[k].createdTime, m_htf_lbs[k].entryTriggerTime,
                                                 zzHtf, dummyFpTime, dummyFpPrice, dummyConfTime);

         if(!m_riskyMode)
           {
            if(CTradeRejection::PreConfirmation(false, preConfTouches, preConfPivots, preConfMitigated))
              {
               m_htf_lbs[k].touchCount     = MathMax(1, preConfTouches);
               m_htf_lbs[k].isMitigated    = true;
               m_htf_lbs[k].mitigationTime = m_htf_lbs[k].entryTriggerTime;
               continue;
              }
           }
         else
           {
            if(CTradeRejection::PreConfirmation(true, 0, 0, preConfMitigated))
              {
               m_htf_lbs[k].isMitigated    = true;
               m_htf_lbs[k].mitigationTime = m_htf_lbs[k].entryTriggerTime;
               continue;
              }
           }

         string setupNomenclature = m_htf_lbs[k].nomenclature;
         string setupKey = m_symbol + "_" + setupNomenclature + "_" + TimeToString(m_htf_lbs[k].createdTime);
         if(HasTakenSetup(setupKey))
            continue;
         int recoveryMode=g_marcoRecovery.Mode(m_symbol,(int)m_tradeTF,m_htf_lbs[k].id,eligibleTime,TimeCurrent(),m_htf_lbs[k].setupTouchTime);
         if(recoveryMode<0) continue;
         bool recovering=(recoveryMode==1);

         if(isBull)
           {
            if(!NearbyPending(k) && CTradeRejection::BoundaryBroken(true, bid, ask, zLow, zHigh, buffer))
              {
               m_htf_lbs[k].isMitigated = true;
               continue;
              }
           }
         else
           {
            if(!NearbyPending(k) && CTradeRejection::BoundaryBroken(false, bid, ask, zLow, zHigh, buffer))
              {
               m_htf_lbs[k].isMitigated = true;
               continue;
              }
           }

            ObserveSetupTouch(k,scanTick.time,bid,bid,scanTick.time);
            if(!SetupTouched(k,scanTick.time)) continue;
            if(m_applyEntryPolicyToPreventionExits && !CaptureEntryMomentum(k,TimeCurrent())) continue;
            ObserveOpposingEntry(k,TimeCurrent(),bid,bid,TimeCurrent(),m_tradeTF);
            ObserveOpposingEntry(k,TimeCurrent(),bid,bid,TimeCurrent(),EntryFrame());
            if(!m_htf_lbs[k].opposingWait.required && CMarcoPivotEntry::Enabled())
              {
               if(ObservePivotEntryRange(k,TimeCurrent(),bid,bid)) continue;
               datetime latestPivot=0,latestConfirmed=0; double latestPrice=0;
               ZigZag* currentZZ=m_entryTF != ENTRY_TF_LB ? zzEntry : zzHtf;
               if(m_entryTF == ENTRY_TF_LB || m_htf_lbs[k].m1TouchTime>0)
                  GetLatestEntryPivot(k,TimeCurrent(),currentZZ,m_entryTF != ENTRY_TF_LB,latestPivot,latestPrice,latestConfirmed);
              }
         if(CheckIndWaitBoundary(k,TimeCurrent(),bid,ask)) continue;

         ObserveRejectionTouch(k, TimeCurrent(), bid, bid, TimeCurrent(), m_tradeTF);
         ObserveRejectionTouch(k, TimeCurrent(), bid, bid, TimeCurrent(), EntryFrame());
         if(CheckChochRejection(k, TimeCurrent(), zzHtf, m_tradeTF, m_htfRejection) ||
            (m1LBContext != NULL && CheckChochRejection(k, TimeCurrent(), zzEntry, EntryFrame(), m1LBContext.rejectionHistory))) continue;
         if(DeferToLowerTF(k,TimeCurrent())) continue;
         double firstPivotPrice = 0.0;
         datetime firstPivotTime = 0;
         datetime firstPivotConfirmTime = 0;
         int pivotTouches = 0;
         ZigZag* entryZigZag = zzHtf;
         bool reversalEntry=m_applyEntryPolicyToPreventionExits && m_htf_lbs[k].opposingWait.required;
         SRejectionEvent reversalEvent;
         if(reversalEntry)
           {
            if(!ResolveOpposingEntry(k,TimeCurrent(),isBull ? ask : bid,reversalEvent)) continue;
            firstPivotTime=reversalEvent.originTime; firstPivotPrice=reversalEvent.originPrice;
            firstPivotConfirmTime=reversalEvent.available; pivotTouches=1;
            entryZigZag=MomentumZigZag(m_htf_lbs[k].opposingWait);
           }
         else if(m_entryTF != ENTRY_TF_LB)
           {
            // Bid defines chart pivots in both directions; executable entry remains Ask/ Bid.
            ArmM1Entry(k, scanTick.time, bid, bid);
            bool pivotReady=recovering ? GetLatestEntryPivot(k,TimeCurrent(),zzEntry,true,firstPivotTime,firstPivotPrice,firstPivotConfirmTime) :
                                         GetM1EntryPivot(k,TimeCurrent(),firstPivotTime,firstPivotPrice,firstPivotConfirmTime);
            if(!pivotReady)
               continue;
            if(!CMarcoPivotEntry::Prepare(m_htf_lbs[k].pivotEntry,m_symbol,EntryFrame(),isBull,
                                         firstPivotTime,firstPivotConfirmTime,TimeCurrent())) continue;
            if(!CMarcoPivotEntry::Enabled() && (recovering || !CTradeRejection::M1Expired(m_last_entry_bar,firstPivotConfirmTime,EntryFrame())) &&
               SkipIndEntryPrice(k,TimeCurrent(),isBull ? ask : bid)) continue;
            if(!CMarcoPivotEntry::Waiting(m_htf_lbs[k].pivotEntry) &&
                  CTradeRejection::M1Expired(m_last_entry_bar, firstPivotConfirmTime,EntryFrame()) && !recovering)
              {
               // Only the elapsed entry window is deferred. Every structural,
               // valid-touch and prevention rejection remains authoritative.
               g_marcoRecovery.Missed(m_symbol,(int)m_tradeTF,m_htf_lbs[k].id);
               continue;
              }
            pivotTouches = 1;
            entryZigZag = zzEntry;
           }
         else
           {
            if(CMarcoPivotEntry::Enabled())
              {
               if(!GetLatestEntryPivot(k,TimeCurrent(),zzHtf,false,firstPivotTime,firstPivotPrice,firstPivotConfirmTime)) continue;
               pivotTouches=1;
              }
            else if(EntryZoneWaiting(k))
              {
               if(!GetSetupIndWaitPivot(k,TimeCurrent(),zzHtf,firstPivotTime,firstPivotPrice,firstPivotConfirmTime)) continue;
               pivotTouches=1;
              }
            else
               pivotTouches = CountTouchingPivots(isBull, zHigh, zLow, buffer,
                                                   SetupTouchPivotCutoff(k), TimeCurrent(),
                                                   zzHtf, firstPivotTime, firstPivotPrice, firstPivotConfirmTime);

            if(CTradeRejection::MultiplePivots(pivotTouches))
              {
               CTradeRejection::Consume(m_htf_lbs[k].touchCount, pivotTouches);
               continue;
              }

            if(m_requireZZConfirmation || CMarcoPivotEntry::Enabled() || EntryZoneWaiting(k))
              {
               if(CTradeRejection::NeedsPivot(pivotTouches))
                  continue;

               if(TimeCurrent() < firstPivotConfirmTime)
                  continue;

               if(!CMarcoPivotEntry::Prepare(m_htf_lbs[k].pivotEntry,m_symbol,m_tradeTF,isBull,
                                           firstPivotTime,firstPivotConfirmTime,TimeCurrent())) continue;

               if(!CMarcoPivotEntry::Waiting(m_htf_lbs[k].pivotEntry) &&
                  CTradeRejection::Expired(TimeCurrent(), firstPivotConfirmTime, PeriodSeconds(m_tradeTF)) && !recovering)
                 {
                  g_marcoRecovery.Missed(m_symbol,(int)m_tradeTF,m_htf_lbs[k].id);
                  continue;
                 }
              }
            else
              {
               bool priceInZone = CTradeRejection::DirectEntry(isBull, bid, ask, zLow, zHigh, buffer);
               if(!priceInZone)
                  continue;
              }

           }

         if(recovering && !reversalEntry && firstPivotTime>0 && !RecoveryPivotCurrent(entryZigZag,firstPivotTime,firstPivotPrice)) continue;
         if(!reversalEntry && !CMarcoPivotEntry::Quote(m_htf_lbs[k].pivotEntry,isBull,bid)) continue;

         if((reversalEntry || m_entryTF == ENTRY_TF_LB) &&
            (SkipIndPivot(k,firstPivotTime,firstPivotPrice,firstPivotConfirmTime) ||
             !IndEntryReady(k,firstPivotTime,firstPivotPrice,firstPivotConfirmTime,TimeCurrent()) ||
             SkipIndEntryPrice(k,TimeCurrent(),isBull ? ask : bid,firstPivotTime,firstPivotConfirmTime))) continue;

         if(!CandidatePositionsReady(isBull)) continue;
         if(!entryAllowed || m_clusterSyncedBar==0)
            continue;
         // Opposing Leg Filter (Anti-Bait Trap Guard)
         if(!reversalEntry && IsLegComingFromOppositeLB(isBull, firstPivotTime, entryZigZag, buffer, TimeCurrent()))
           {
            PrintFormat("🛑 [%s] %s Trade BLOCKED: Touching pivot follows a ZigZag leg coming straight from an opposing %s zone! Skipping.",
                        m_symbol, setupNomenclature, isBull ? "BR-LB" : "BL-LB");
            CTradeRejection::Consume(m_htf_lbs[k].touchCount, MathMax(1, pivotTouches));
            continue;
           }

         MqlTick entryTick = {};
         if(!SymbolInfoTick(m_symbol, entryTick) || entryTick.ask <= 0.0 || entryTick.bid <= 0.0)
            continue;
         if(m_entryTF != ENTRY_TF_LB && entryTick.time < firstPivotConfirmTime)
            continue;
         ask = entryTick.ask;
         bid = entryTick.bid;
         if(!m_htf_lbs[k].opposingWait.required && CMarcoPivotEntry::Enabled())
           {
            MqlRates forming[];
            if(CopyRates(m_symbol,EntryFrame(),0,1,forming)!=1) continue;
            // A candle may have closed while the scan was running. Let the next
            // engine update capture its pivot replacement before sending an order.
            if(forming[0].time>m_last_entry_bar+PeriodSeconds(EntryFrame())) continue;
            if(ObservePivotEntryRange(k,forming[0].time,forming[0].low,forming[0].high) ||
               ObservePivotEntryRange(k,entryTick.time,bid,bid) ||
               m_htf_lbs[k].pivotWatch.invalid) continue;
           }
         if(!reversalEntry && !CMarcoPivotEntry::Quote(m_htf_lbs[k].pivotEntry,isBull,bid)) continue;
         if(reversalEntry)
           {
            MqlRates forming[];
            if(CopyRates(m_symbol,EntryFrame(),0,1,forming)!=1 ||
               forming[0].time!=CMarcoOpposingEntryWait::EntryAvailable(m_htf_lbs[k].opposingWait,reversalEvent) ||
               !ResolveOpposingEntry(k,entryTick.time,isBull ? ask : bid,reversalEvent)) continue;
           }
         double entryPx = isBull ? ask : bid;
         // The executable quote is refreshed after overlap checks; apply the same veto again.
         if(CheckIndWaitBoundary(k,entryTick.time,bid,ask) ||
            SkipIndEntryPrice(k,entryTick.time,entryPx,firstPivotTime,firstPivotConfirmTime)) continue;
         // Same entry-only gate as replay, using this setup TF's closed history.
         // Do not reserve a cluster or submit an order while the second
         // adjacent structure after BSL/SSL is still missing or unconfirmed.
         if(!lbLogicHtf.SetupSweepEntryReady(isBull,m_htf_lbs[k].triggerType,
               m_htf_lbs[k].sweepLineTime,msHtf,entryTick.time-PeriodSeconds(m_tradeTF))) continue;
         // IND origin CHoCH/BOS is excluded; input selects one or two additional structures.
         if(!lbLogicHtf.SetupIndEntryReady(isBull,m_htf_lbs[k].triggerType,
               m_htf_lbs[k].causalChochTime,msHtf,entryTick.time-PeriodSeconds(m_tradeTF),m_applySameRuleOnBothTypeOfLBs)) continue;
         double slPx    = 0.0;

         // Dynamic SL Placement, aligned outward to the broker's price grid.
         double slReference = ((reversalEntry || m_slLocation == SL_LOCATION_CONFIRM_PIVOT) && firstPivotPrice > 0.0) ?
                              firstPivotPrice : (isBull ? zLow : zHigh);
         if(!CMarcoSLBuffer::BufferedStop(m_symbol, slReference, m_slBufferPips, isBull, entryPx, slPx)) continue;
         if(CTradeRejection::InvalidSL(isBull, entryPx, slPx))
            continue;
         double riskDist = MathAbs(entryPx - slPx);
         if(CTradeRejection::StopTooClose(riskDist, minStopDist))
            continue;

         SMarcoTPPlan plan;
         double tpSpread=m_adjustTPForSpread ? MathMax(0.0,ask-bid) : 0.0;
         double tickSize=SymbolInfoDouble(m_symbol,SYMBOL_TRADE_TICK_SIZE);
         double lbTP=FindOpposingLB_TP(isBull,entryPx,sessionStart,sessionEnd,riskDist,tpSpread,tickSize,digits);
         double indTP=FindOpposingIND_TP(isBull,entryPx,sessionStart,sessionEnd,riskDist,tpSpread,tickSize,digits);
         if(!CMarcoStagedTP::Build(plan,isBull,entryPx,slPx,lbTP,indTP,m_fallbackRR,(int)m_tpPriority1,tpSpread,tickSize,digits)) continue;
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
         int tpPriority=(int)m_tpPriority1+1;
         double rrRatio=MathAbs(plan.price[primary]-entryPx)/riskDist;
         if(CTradeRejection::LowRR(m_blockLessRR,plan.kind[primary]<2,rrRatio,m_fallbackRR))
           { CTradeRejection::Consume(m_htf_lbs[k].touchCount,1); continue; }
         double tpPx=CMarcoStagedTP::Farthest(plan);
         double lots = 0.0;
         MqlTradeResult entryResult = {};
         datetime entryAttemptTime = TimeCurrent();
         // Set the retry clock only for the actual entry submission, not its close handoff.
         // Reserve durably BEFORE submission, under an exclusive account/symbol/day lock.
         // This also blocks duplicate entries from another chart while the broker responds.
         CMarcoLiveLBClusters clusterState;
         if(!clusterState.Open(m_symbol,entryAttemptTime)) continue;
         ObserveEntryClusters(clusterState.book,entryAttemptTime,lbLogicHtf,0);
         clusterState.book.RetireCompleted();
         ObserveEntryClusters(clusterState.book,entryAttemptTime,lbLogicHtf,1);
         string clusterSource=""; datetime clusterUsed=0;
         if(clusterState.book.Blocked(m_symbol,(int)m_tradeTF,m_htf_lbs[k].id,entryAttemptTime,clusterSource,clusterUsed))
           {
            PrintFormat("[LB CLUSTER BLOCK] %s %s LB=%s: block source=%s recorded_at=%s; a traded cluster remains blocked until all members mitigate or the next broker day.",
                        m_symbol,EnumToString(m_tradeTF),m_htf_lbs[k].id,clusterSource,TimeToString(clusterUsed,TIME_DATE|TIME_SECONDS));
            continue;
           }
         // Final recovery veto: cannot authorize a restricted touch, override a
         // later CHoCH's guards, or close an opposite position before approval.
         if(recovering && !g_marcoRecovery.Ready(m_symbol,(int)m_tradeTF,m_htf_lbs[k].id,
               isBull ? 1 : -1,entryTick,m_proxPips*pipSize)) continue;
         // Nothing is closed until every strategy gate, cluster gate, and broker
         // sizing/check has passed for the opposing candidate.
         if(HasOppositePosition(isBull))
           {
            if(replacementRecheck || !CandidatePositionsReady(isBull)) continue;
            MqlTradeRequest prepared={};
            if(!PrepareCheckedEntry(isBull,entryPx,slPx,tpPx,setupKey,lots,entryResult,prepared,true)) continue;
            if(recovering)
              {
               MqlTick checkedQuote={};
               if(!SymbolInfoTick(m_symbol,checkedQuote) || (isBull ? checkedQuote.ask : checkedQuote.bid)!=entryPx ||
                  !g_marcoRecovery.Permit(m_symbol,(int)m_tradeTF,m_htf_lbs[k].id,isBull ? 1 : -1,checkedQuote,m_proxPips*pipSize)) continue;
              }
            bool pending=false;
            bool closed=CMarcoQualifiedReversal::Close(trade,m_symbol,m_magic,isBull,pending);
            if(closed || pending) m_replacementSetup=m_htf_lbs[k].id;
            clusterState.Close();
            if(closed)
              {
               // No timer/candle wait. Refresh quote, filters, SL/TP and cash risk
               // in this same callback before the opposite order is submitted.
               ProcessLive(trade,wa,sendWaAlert,clusterStateReady,true);
              }
            return;
           }
         if(!CandidatePositionsReady(isBull)) continue;
         m_replacementSetup="";
         if(!recovering) m_nextEntryAttempt = entryAttemptTime + 5;
         if(!clusterState.book.Consume(m_symbol,(int)m_tradeTF,m_htf_lbs[k].id,entryAttemptTime) || !clusterState.Save()) continue;
         bool recoverySubmitted=false;
         bool entrySent=recovering ? SendRecoveryCheckedEntry(trade,isBull,entryPx,slPx,tpPx,setupKey,m_htf_lbs[k].id,lots,entryResult,recoverySubmitted) :
                                    SendCheckedEntry(trade,isBull,entryPx,slPx,tpPx,setupKey,lots,entryResult);
         if(recoverySubmitted) m_nextEntryAttempt=entryAttemptTime+5;
         if(entrySent || CTradeRejection::ConsumeOrderResult(entryResult.retcode))
            g_marcoRecovery.Entered(m_symbol,(int)m_tradeTF,m_htf_lbs[k].id);
         if(!entrySent && !CTradeRejection::ConsumeOrderResult(entryResult.retcode))
           {
            clusterState.book.ReleaseReservation(m_symbol,(int)m_tradeTF,m_htf_lbs[k].id,entryAttemptTime);
            if(!clusterState.Save()) Print("[LB CLUSTER STATE ERROR] Rejected entry reservation could not be released; cluster remains blocked.");
           }
         clusterState.Close();
         if(!entrySent)
           {
            if(!CMarcoBrokerExecution::Record(m_symbol,(int)m_tradeTF,m_htf_lbs[k].id,isBull,entryAttemptTime,entryResult.retcode,lots))
               PrintFormat("[BROKER RECORD ERROR] %s: could not save rejection for historical replay.",m_symbol);
            // Accepted or ambiguous requests must not be resubmitted as duplicate entries.
            if(CTradeRejection::ConsumeOrderResult(entryResult.retcode) || CMarcoBrokerExecution::Supported(entryResult.retcode))
              {
               m_taken_setups.Add(setupKey);
               CTradeRejection::Consume(m_htf_lbs[k].touchCount, 1);
               if(EntryVolumeRejected(entryResult.retcode))
                  PrintFormat("[ENTRY VOLUME BLOCK] %s LB=%s code=%u: broker rejected volume; setup skipped instead of retrying the same rejected order.",
                              m_symbol,m_htf_lbs[k].id,entryResult.retcode);
              }
            return;
           }
         entryPx = entryResult.price;
         lots = entryResult.volume;
         riskDist = MathAbs(entryPx - slPx);
         CMarcoStagedTP::RebaseFill(plan,entryPx,m_fallbackRR,tpSpread,tickSize,digits);
         // Slippage can turn a preflight 1R zone into a sub-1R partial.
         // Re-select from the same currently-known zones using the actual fill.
         if(m_fallbackRR!=1.0 && CMarcoStagedTP::ZoneTargetsBelowOneR(plan))
           {
            lbTP=FindOpposingLB_TP(isBull,entryPx,sessionStart,sessionEnd,riskDist,tpSpread,tickSize,digits);
            indTP=FindOpposingIND_TP(isBull,entryPx,sessionStart,sessionEnd,riskDist,tpSpread,tickSize,digits);
            if(!CMarcoStagedTP::RefreshEntryZoneTargets(plan,lbTP,indTP,m_fallbackRR,(int)m_tpPriority1,tpSpread,tickSize,digits))
               Print("[TP PLAN ERROR] Could not refresh zone targets after the entry fill; existing broker protection retained.");
           }
         CMarcoStagedTP::FitLadderVolumes(plan,lots,SymbolInfoDouble(m_symbol,SYMBOL_VOLUME_STEP),SymbolInfoDouble(m_symbol,SYMBOL_VOLUME_MIN));
         tpPx=CMarcoStagedTP::Farthest(plan);
         double riskCash=0.0;
         if(OrderCalcProfit(isBull ? ORDER_TYPE_BUY : ORDER_TYPE_SELL,m_symbol,lots,entryPx,slPx,riskCash)) riskCash=MathAbs(riskCash);


         if(isBull)
           {
            if(entryResult.deal > 0)
              {
               m_taken_setups.Add(setupKey);
               CTradeRejection::Consume(m_htf_lbs[k].touchCount, 1);
               ulong ticket = entryResult.order;
               RegisterTrade(ticket, 1, setupNomenclature, entryPx, slPx, tpPx, lots, riskCash, plan);
               ManageStagedTP(trade);
               if(sendWaAlert)
                 {
                  string msg = GetWAHeader() + StringFormat(
                                  "🟢 *BUY EXECUTED* | %s\n"
                                  "📌 *Setup:* %s\n"
                                  "💵 *Entry:* %.5f\n"
                                  "🛡️ *SL:* %.5f\n"
                                  "🎯 *TP (Priority #%d):* %.5f (%.2fR)\n"
                                  "📦 *Lots:* %.2f",
                                  m_symbol, setupNomenclature, entryPx, slPx, tpPriority, tpPx, rrRatio, lots);
                  wa.SendMessage(msg);
                 }
               return;
              }
           }
         else
           {
            if(entryResult.deal > 0)
              {
               m_taken_setups.Add(setupKey);
               CTradeRejection::Consume(m_htf_lbs[k].touchCount, 1);
               ulong ticket = entryResult.order;
               RegisterTrade(ticket, -1, setupNomenclature, entryPx, slPx, tpPx, lots, riskCash, plan);
               ManageStagedTP(trade);
               if(sendWaAlert)
                 {
                  string msg = GetWAHeader() + StringFormat(
                                  "🔴 *SELL EXECUTED* | %s\n"
                                  "📌 *Setup:* %s\n"
                                  "💵 *Entry:* %.5f\n"
                                  "🛡️ *SL:* %.5f\n"
                                  "🎯 *TP (Priority #%d):* %.5f (%.2fR)\n"
                                  "📦 *Lots:* %.2f",
                                  m_symbol, setupNomenclature, entryPx, slPx, tpPriority, tpPx, rrRatio, lots);
                  wa.SendMessage(msg);
                 }
               return;
              }
           }
        }
     }
  };

//+------------------------------------------------------------------+
//| Master Multi-Symbol Live Auto-Trading Engine with Persistent CSV |
//+------------------------------------------------------------------+
class CMarcoLiveAutoEngine
  {
private:
   CMarcoLiveAutoInstance* m_instances[];
   int                     m_total_instances;
   string m_groupSymbols[];
   int m_groupFirst[],m_groupEnd[],m_instanceGroup[];
   bool m_groupPrepared[],m_groupOK[];
   void BuildSymbolGroups()
     {
      ArrayResize(m_groupSymbols,0); ArrayResize(m_groupFirst,0); ArrayResize(m_groupEnd,0);
      ArrayResize(m_instanceGroup,m_total_instances);
      for(int i=0;i<m_total_instances;i++)
        {
         int g=-1;
         for(int n=0;n<ArraySize(m_groupSymbols);n++)
            if(m_groupSymbols[n]==m_instances[i].m_symbol) { g=n; break; }
         if(g<0)
           {
            g=ArraySize(m_groupSymbols); ArrayResize(m_groupSymbols,g+1); ArrayResize(m_groupFirst,g+1); ArrayResize(m_groupEnd,g+1);
            m_groupSymbols[g]=m_instances[i].m_symbol; m_groupFirst[g]=i;
           }
         m_groupEnd[g]=i+1; m_instanceGroup[i]=g;
        }
      ArrayResize(m_groupPrepared,ArraySize(m_groupSymbols)); ArrayResize(m_groupOK,ArraySize(m_groupSymbols));
     }
   CTrade                  m_trade;
   CWhatsAppAgent          m_wa;
   CPositionInfo           m_pos;

   int                     m_scanSpeed;
   ENUM_MARCO_ENTRY_TF      m_entryTF;
   int                     m_current_scan_idx;
   bool                    m_sendWa;
   string                  m_startTime;
   string                  m_endTime;
   bool                    m_blockManual;
   ulong                   m_magic;
   bool                    m_riskyMode;
   bool                    m_requireZZConfirmation;
   bool                    m_useFallbackTP;
   double                  m_fallbackRR;
   bool                    m_blockLessRR;
   ENUM_TP_PRIORITY        m_tpPriority1;
   bool                    m_allowOverlappingTrades;
   ENUM_SL_LOCATION        m_slLocation;
   string                  m_priceDiff;

   bool                    m_adjustTPForSpread;
   bool                    m_enableVicinityExit;
   double                  m_tpVicinityPips;
   ENUM_TIMEFRAMES         m_tpVicinityTF;

   datetime                m_current_day_start;
   bool                    m_daily_report_sent;
   double                  m_report_starting_balance;
   CBacktestReportManager  m_report_manager;

   string            GetDailyJournalPath(datetime dayStart)
     {
      MqlDateTime dt;
      TimeToStruct(dayStart, dt);
      return StringFormat("marcotrades\\LiveEA\\%04d-%02d-%02d.csv", dt.year, dt.mon, dt.day);
     }

public:
                     CMarcoLiveAutoEngine()
     {
      m_total_instances         = 0;
      m_current_scan_idx        = 0;
      m_daily_report_sent       = false;
      m_current_day_start       = 0;
      m_report_starting_balance = 0.0;
      m_riskyMode               = false;
      m_requireZZConfirmation   = true;
      m_useFallbackTP           = true;
      m_fallbackRR              = 1.0;
      m_blockLessRR             = false;
      m_tpPriority1             = TP_PRIORITY_IND;
      m_allowOverlappingTrades  = false;
      m_slLocation             = SL_LOCATION_LB_BOUNDARIES;
      m_priceDiff               = "Absolute";

      m_adjustTPForSpread       = true;
      m_enableVicinityExit      = true;
      m_tpVicinityPips          = 1.0;
      m_tpVicinityTF            = PERIOD_M1;
     }

                    ~CMarcoLiveAutoEngine() { Deinit(); }

   void              Deinit()
     {
      g_marcoCalculations.Clear();
      for(int i = 0; i < m_total_instances; i++)
        {
         if(CheckPointer(m_instances[i]) == POINTER_DYNAMIC)
            delete m_instances[i];
        }
      ArrayResize(m_instances, 0);
      m_total_instances = 0;
     }

   void              SaveDailyJournal(datetime dayStart)
     {
      FolderCreate("marcotrades");
      FolderCreate("marcotrades\\LiveEA");

      string filePath = GetDailyJournalPath(dayStart);
      int fh = FileOpen(filePath, FILE_WRITE | FILE_TXT | FILE_ANSI);
      if(fh == INVALID_HANDLE)
        {
         PrintFormat("❌ Failed to open daily journal for writing: %s (Error: %d)", filePath, GetLastError());
         return;
        }

      FileWriteString(fh, StringFormat("#START_BALANCE,%.2f\r\n", m_report_starting_balance));
      FileWriteString(fh, "Ticket,PositionId,Symbol,Timeframe,SetupType,Direction,OpenTime,OpenPrice,SL,TP,Lots,RiskAmount,IsOpen,CloseTime,ClosePrice,RealizedProfit\r\n");

      for(int i = 0; i < m_total_instances; i++)
        {
         CMarcoLiveAutoInstance* inst = m_instances[i];
         for(int t = 0; t < ArraySize(inst.m_trades); t++)
           {
            SLiveAutoTrade tr = inst.m_trades[t];
            if(tr.openTime < dayStart)
               continue;

            string line = StringFormat("%I64u,%I64u,%s,%s,%s,%d,%I64d,%.5f,%.5f,%.5f,%.2f,%.2f,%d,%I64d,%.5f,%.2f\r\n",
                                       tr.ticket,
                                       tr.positionId,
                                       tr.symbol,
                                       EnumToString(tr.tf),
                                       tr.setupType,
                                       tr.direction,
                                       (long)tr.openTime,
                                       tr.openPrice,
                                       tr.slPrice,
                                       tr.tpPrice,
                                       tr.lots,
                                       tr.riskAmount,
                                       tr.isOpen ? 1 : 0,
                                       (long)tr.closeTime,
                                       tr.closePrice,
                                       tr.realizedProfit);
            FileWriteString(fh, line);
           }
        }

      FileClose(fh);
     }

   void              LoadDailyJournal(datetime dayStart, bool preserveOpen = false)
     {
      FolderCreate("marcotrades");
      FolderCreate("marcotrades\\LiveEA");

      string filePath = GetDailyJournalPath(dayStart);

      for(int i = 0; i < m_total_instances; i++)
        {
         int keep=0;
         if(preserveOpen)
           {
            for(int t=0;t<ArraySize(m_instances[i].m_trades);t++)
              {
               if(!m_instances[i].m_trades[t].isOpen) continue;
               m_instances[i].RefreshTradeHistory(t);
               if(!m_instances[i].m_trades[t].isOpen) continue;
               if(keep!=t) m_instances[i].m_trades[keep]=m_instances[i].m_trades[t];
               keep++;
              }
           }
         ArrayResize(m_instances[i].m_trades, keep);
         m_instances[i].m_taken_setups.Clear();
        }

      if(!FileIsExist(filePath))
        {
         double closedProfitToday = 0.0;
         HistorySelect(dayStart, TimeCurrent());
         int totalDeals = HistoryDealsTotal();
         for(int d = 0; d < totalDeals; d++)
           {
            ulong d_ticket = HistoryDealGetTicket(d);
            if(d_ticket > 0)
              {
               long d_entry = HistoryDealGetInteger(d_ticket, DEAL_ENTRY);
               if(d_entry == DEAL_ENTRY_OUT || d_entry == DEAL_ENTRY_INOUT)
                 {
                  long magic = HistoryDealGetInteger(d_ticket, DEAL_MAGIC);
                  if(magic == m_magic)
                    {
                     closedProfitToday += HistoryDealGetDouble(d_ticket, DEAL_PROFIT) +
                                          HistoryDealGetDouble(d_ticket, DEAL_SWAP) +
                                          HistoryDealGetDouble(d_ticket, DEAL_COMMISSION);
                    }
                 }
              }
           }

         m_report_starting_balance = AccountInfoDouble(ACCOUNT_BALANCE) - closedProfitToday;
         PrintFormat("📝 Fresh daily journal initiated for %s | 00:00 Starting Balance: $%.2f",
                     TimeToString(dayStart, TIME_DATE), m_report_starting_balance);

         SaveDailyJournal(dayStart);
         return;
        }

      int fh = FileOpen(filePath, FILE_READ | FILE_TXT | FILE_ANSI);
      if(fh == INVALID_HANDLE)
        {
         PrintFormat("❌ Failed to open daily journal for reading: %s (Error: %d)", filePath, GetLastError());
         return;
        }

      int loadedCount = 0;
      while(!FileIsEnding(fh))
        {
         string line = FileReadString(fh);
         StringTrimLeft(line);
         StringTrimRight(line);
         if(line == "" || StringLen(line) < 5)
            continue;

         if(StringFind(line, "#START_BALANCE") == 0)
           {
            string bParts[];
            StringSplit(line, ',', bParts);
            if(ArraySize(bParts) >= 2)
               m_report_starting_balance = StringToDouble(bParts[1]);
            continue;
           }

         if(StringFind(line, "Ticket") == 0)
            continue;

         string parts[];
         int cnt = StringSplit(line, ',', parts);
         if(cnt >= 16)
           {
            SLiveAutoTrade tr; ZeroMemory(tr);
            tr.ticket         = (ulong)StringToInteger(parts[0]);
            tr.positionId     = (ulong)StringToInteger(parts[1]);
            tr.symbol         = parts[2];
            tr.tf             = StringToEnumTF(parts[3]);
            tr.setupType      = parts[4];
            tr.direction      = (int)StringToInteger(parts[5]);
            tr.openTime       = (datetime)StringToInteger(parts[6]);
            tr.openPrice      = StringToDouble(parts[7]);
            tr.slPrice        = StringToDouble(parts[8]);
            tr.tpPrice        = StringToDouble(parts[9]);
            tr.lots           = StringToDouble(parts[10]);
            tr.riskAmount     = StringToDouble(parts[11]);
            tr.isOpen         = (StringToInteger(parts[12]) != 0);
            tr.closeTime      = (datetime)StringToInteger(parts[13]);
            tr.closePrice     = StringToDouble(parts[14]);
            tr.realizedProfit = StringToDouble(parts[15]);
            tr.hasEnteredVicinity = false;
            tr.lastVicinityCheckedBar = 0;

            for(int i = 0; i < m_total_instances; i++)
              {
               if(m_instances[i].m_symbol == tr.symbol && m_instances[i].m_tradeTF == tr.tf)
                 {
                  bool alreadyTracked=false;
                  for(int t=0;t<ArraySize(m_instances[i].m_trades);t++)
                    {
                     if(m_instances[i].m_trades[t].positionId==tr.positionId)
                       { alreadyTracked=true; break; }
                    }
                  if(alreadyTracked) break;
                  int sz = ArraySize(m_instances[i].m_trades);
                  ArrayResize(m_instances[i].m_trades, sz + 1);
                  m_instances[i].m_trades[sz] = tr;
                  m_instances[i].RefreshTradeHistory(sz);

                  string setupKey = tr.symbol + "_" + tr.setupType + "_" + TimeToString(tr.openTime);
                  m_instances[i].m_taken_setups.Add(setupKey);
                  loadedCount++;
                  break;
                 }
              }
           }
        }

      FileClose(fh);

      PrintFormat("📂 Loaded %d trade(s) from daily journal [%s] | Preserved 00:00 Starting Balance: $%.2f",
                  loadedCount, filePath, m_report_starting_balance);

      SaveDailyJournal(dayStart);
     }

   void              Init(string &symbols[], ENUM_TIMEFRAMES &tfs[], ENUM_TIMEFRAMES tpTF,
                          int scanSpeed, bool sendWa, string startTime, string endTime,
                          double riskPct, double slPips, int zzDep, double zzDev, ulong magic,
                          bool blockManual, bool trkSwp, bool trkPost, int minTch, double prox,
                          bool strctOrg, bool mrgCls, double clsTol, bool expBnd,
                          bool cDS, bool cOB, bool cSP, bool cFZ, bool cBB, bool riskyMode = false, bool requireZZConf = true,
                          bool useFallbackTP = true, double fallbackRR = 1.0, string priceDiff = "Absolute",
                          bool blockLessRR = false, ENUM_TP_PRIORITY tpPriority1 = TP_PRIORITY_IND,
                          bool allowOverlapping = false, ENUM_SL_LOCATION slLocation = SL_LOCATION_LB_BOUNDARIES,
                          bool adjustTPForSpread = true, bool enableVicinityExit = true,
                          double tpVicinityPips = 1.0, ENUM_TIMEFRAMES tpVicinityTF = PERIOD_M1,
                          ENUM_MARCO_ENTRY_TF entryTF = ENTRY_TF_LB,
                          bool applyEntryPolicyToPreventionExits = false,
                          bool applySameRuleOnBothTypeOfLBs = false)
     {
      Deinit();

      m_scanSpeed              = scanSpeed;
      m_entryTF                = entryTF;
      m_sendWa                 = sendWa;
      m_startTime              = startTime;
      m_endTime                = endTime;
      m_blockManual            = blockManual;
      m_magic                  = magic;
      m_riskyMode              = riskyMode;
      m_requireZZConfirmation  = requireZZConf;
      m_useFallbackTP          = useFallbackTP;
      m_fallbackRR             = fallbackRR;
      m_blockLessRR            = blockLessRR;
      m_tpPriority1            = tpPriority1;
      m_allowOverlappingTrades = allowOverlapping;
      m_slLocation             = slLocation;
      m_priceDiff              = priceDiff;

      m_adjustTPForSpread      = adjustTPForSpread;
      m_enableVicinityExit     = enableVicinityExit;
      m_tpVicinityPips         = tpVicinityPips;
      m_tpVicinityTF           = tpVicinityTF;

      m_trade.SetExpertMagicNumber(m_magic);
      m_trade.SetMarginMode();
      m_trade.SetTypeFillingBySymbol(_Symbol);

      if(m_sendWa)
         m_wa.Init();

      int sCount = ArraySize(symbols);
      int tCount = ArraySize(tfs);
      m_total_instances = sCount * tCount;
      ArrayResize(m_instances, m_total_instances);

      int counter = 0;
      for(int s = 0; s < sCount; s++)
        {
         SymbolSelect(symbols[s], true);
         for(int t = 0; t < tCount; t++)
           {
            m_instances[counter] = new CMarcoLiveAutoInstance();
            m_instances[counter].Init(symbols[s], tfs[t], tpTF, riskPct, slPips, zzDep, zzDev, magic,
                                      m_startTime, m_endTime,
                                      trkSwp, trkPost, minTch, prox, strctOrg, mrgCls, clsTol, expBnd,
                                      cDS, cOB, cSP, cFZ, cBB, riskyMode, requireZZConf,
                                      useFallbackTP, fallbackRR, m_priceDiff, m_blockLessRR, m_tpPriority1,
                                      m_allowOverlappingTrades, m_slLocation,
                                      m_adjustTPForSpread, m_enableVicinityExit, m_tpVicinityPips, m_tpVicinityTF, entryTF,
                                      applyEntryPolicyToPreventionExits,applySameRuleOnBothTypeOfLBs);
            counter++;
           }
        }

      datetime now = TimeCurrent();
      m_current_day_start = now - (now % 86400);

      LoadDailyJournal(m_current_day_start);

      string p1Str = "IND";
      if(m_tpPriority1 == TP_PRIORITY_LB)
         p1Str = "LB";
      else
         if(m_tpPriority1 == TP_PRIORITY_FALLBACK)
            p1Str = "Fallback";

      BuildSymbolGroups();
      string slStr = (m_slLocation == SL_LOCATION_CONFIRM_PIVOT) ? "Confirmation Pivot" : "LB Boundaries";

      Print(StringFormat("🚀 Marcotrades LIVE Auto-Trader initialized with %d instances | Window: %s - %s | TP #1: %s | SL: %s | Spread TP: %s | Vicinity: %s (configured distance on %s)",
                  m_total_instances, m_startTime, m_endTime, p1Str, slStr,
                  m_adjustTPForSpread ? "ENABLED" : "DISABLED",
                  m_enableVicinityExit ? "ENABLED" : "DISABLED",
                  EnumToString(m_tpVicinityTF)));
     }

   datetime          GetDailyReportTime(datetime dayStart)
     {
      int h = (int)StringToInteger(StringSubstr(m_endTime, 0, 2));
      int m = (int)StringToInteger(StringSubstr(m_endTime, 3, 2));
      return dayStart + h * 3600 + m * 60 + 59;
     }

   void              GenerateDailyReport(datetime dayStart, datetime reportTime)
     {
      SaveDailyJournal(dayStart);

      m_report_manager.Reset(m_report_starting_balance);

      for(int i = 0; i < m_total_instances; i++)
        {
         CMarcoLiveAutoInstance* inst = m_instances[i];
         int trades = 0;
         int wins = 0;
         int losses = 0;
         int openTrades = 0;
         double contracts = 0.0;
         double rewards = 0.0;
         double netProfit = 0.0;
         string setups = "";
         string timeslots = "";

         for(int t = 0; t < ArraySize(inst.m_trades); t++)
           {
            SLiveAutoTrade trade = inst.m_trades[t];
            if(trade.openTime < dayStart || trade.openTime > reportTime)
               continue;

            trades++;
            bool openAtCutoff = trade.isOpen || trade.closeTime == 0 || trade.closeTime > reportTime;
            netProfit += trade.realizedProfit; // Include realized partial exits on positions still open.
            SMarcoLiveTPState state;
            bool staged=CMarcoLiveStagedTP::Load(m_magic,trade.positionId,state);
            if(staged && state.riskCash>0) rewards+=trade.realizedProfit/state.riskCash;
            if(openAtCutoff)
              {
               openTrades++;
               if(staged) contracts+=trade.lots*(1.0-state.plan.remaining);
              }
            else
              {
               contracts += trade.lots;
               if(!staged || state.riskCash<=0)
                 {
                  double riskDist=MathAbs(trade.openPrice-trade.slPrice);
                  rewards+=trade.realizedProfit>=0 ? (riskDist>0 ? MathAbs(trade.closePrice-trade.openPrice)/riskDist : 0) : -1.0;
                 }
               if(trade.realizedProfit>1e-8) wins++;
               else if(trade.realizedProfit < -1e-8) losses++;
              }

            if(setups != "")
               setups += "<br style=\"mso-data-placement:same-cell;\" />";
            setups += trade.setupType;

            if(timeslots != "")
               timeslots += "<br style=\"mso-data-placement:same-cell;\" />";
            string openText = TimeToString(trade.openTime, TIME_DATE | TIME_MINUTES);
            if(openAtCutoff)
               timeslots += "<span style=\"background-color:#FFF59D; color:#7A5A00; font-weight:bold;\">" + openText + "</span>";
            else
               timeslots += openText + " &rarr; " + TimeToString(trade.closeTime, TIME_DATE | TIME_MINUTES);
           }

         if(setups == "")
            setups = "-";
         if(timeslots == "")
            timeslots = "-";

         double winRate = (trades > 0) ? ((double)wins / trades) * 100.0 : 0.0;
         m_report_manager.AddScenarioResult(inst.m_symbol, inst.m_tradeTF, trades, wins, losses, openTrades, winRate,
                                            contracts, rewards, setups, timeslots,
                                            m_report_starting_balance + netProfit, netProfit);
        }

      string savedFileName = "";
      string waCaption = "";
      if(m_report_manager.GenerateAndSave("marcotrades", "Marcotrades_Live_Auto", dayStart, reportTime,
                                          savedFileName, waCaption, "Marcotrades SMC Live Auto Daily Report") && m_sendWa)
         m_wa.SendMessageWithFile(savedFileName, waCaption, "document", "application/vnd.ms-excel");
     }

   bool PrepareSymbolClusters(string symbol)
     {
      int group=-1;
      for(int g=0;g<ArraySize(m_groupSymbols);g++) if(m_groupSymbols[g]==symbol) { group=g; break; }
      if(group<0) return false;
      int first=m_groupFirst[group],end=m_groupEnd[group];
      datetime now=TimeCurrent(),day=CMarcoLBEntryClusters::Day(now);
      bool changed=false;
      // Update every setup TF for this symbol before any of them can enter.
      for(int i=first;i<end;i++)
        {
         CMarcoLiveAutoInstance* inst=m_instances[i];
         if(inst.m_symbol!=symbol) continue;
         inst.UpdateLiveEngines();
         inst.UpdateM1EntryEngine();
         if(inst.m_last_htf_bar<=0 || inst.m_last_entry_bar<=0) return false;
         if(inst.m_clusterSyncedBar!=inst.m_last_htf_bar || inst.m_clusterSyncedDay!=day) changed=true;
        }
      if(!changed && !CMarcoLBTFPreference::Enabled()) return true;
      CMarcoLiveLBClusters state;
      if(!state.Open(symbol,now)) return false;
      if(changed)
        {
         for(int pass=0;pass<2;pass++)
           {
            if(pass==1) state.book.RetireCompleted();
            for(int i=first;i<end;i++)
              {
               CMarcoLiveAutoInstance* inst=m_instances[i];
               if(inst.m_symbol==symbol) inst.ObserveEntryClusters(state.book,now,inst.lbLogicHtf,pass);
              }
           }
         if(!state.Save()) return false;
        }
      // All TFs are updated before publishing; never let scan order select the HTF first.
      if(CMarcoLBTFPreference::Enabled())
         for(int i=first;i<end;i++)
            if(m_instances[i].m_symbol==symbol)
               m_instances[i].ObserveTFPreferences(state.book,now,m_instances[i].lbLogicHtf);
      for(int i=first;i<end;i++)
         if(m_instances[i].m_symbol==symbol)
           {
            m_instances[i].m_clusterSyncedBar=m_instances[i].m_last_htf_bar;
            m_instances[i].m_clusterSyncedDay=day;
           }
      return true;
     }

   void              OnTick()
     {
      g_marcoCalculations.BeginCycle();
      if(m_blockManual)
        {
         for(int p = PositionsTotal() - 1; p >= 0; p--)
           {
            if(m_pos.SelectByIndex(p))
              {
               if(m_pos.Magic() != m_magic)
                 {
                  ulong ticket = m_pos.Ticket();
                  m_trade.PositionClose(ticket);
                  PrintFormat("🚨 Manual Trade #%d on %s killed: Only EA trades allowed!", ticket, m_pos.Symbol());
                 }
              }
           }
        }

      int processed = 0;
      bool tpChanged=false;
      for(int n=0;n<m_total_instances;n++)
         if(m_instances[n].ManageStagedTP(m_trade)) tpChanged=true;
      if(tpChanged) SaveDailyJournal(m_current_day_start);
      ArrayInitialize(m_groupPrepared,false); ArrayInitialize(m_groupOK,false);
      int scanCount = m_entryTF != ENTRY_TF_LB ? m_total_instances : m_scanSpeed;
      while(processed < scanCount && m_total_instances > 0)
        {
         if(m_current_scan_idx >= m_total_instances)
            m_current_scan_idx = 0;

         int beforeTrades = ArraySize(m_instances[m_current_scan_idx].m_trades);

         string symbol=m_instances[m_current_scan_idx].m_symbol;
         int prepared=m_instanceGroup[m_current_scan_idx];
         if(!m_groupPrepared[prepared])
           { m_groupPrepared[prepared]=true; m_groupOK[prepared]=PrepareSymbolClusters(symbol); }
         // 1. Process Live Scan & Signal Execution
         m_instances[m_current_scan_idx].ProcessLive(m_trade, m_wa, m_sendWa,m_groupOK[prepared]);
          if(m_instances[m_current_scan_idx].m_clusterSyncedBar==0)
             m_groupOK[prepared]=PrepareSymbolClusters(symbol);

         // 2. Active 1-Pip Vicinity Rejection Exit Evaluation
         m_instances[m_current_scan_idx].CheckTPVicinityRejection(m_trade, m_wa, m_sendWa);

         int afterTrades = ArraySize(m_instances[m_current_scan_idx].m_trades);

         if(afterTrades > beforeTrades)
            SaveDailyJournal(m_current_day_start);

         m_current_scan_idx++;
         processed++;
        }
     }

   void              CheckDailyRollover()
     {
      datetime now = TimeCurrent();
      datetime dayStart = now - (now % 86400);

      datetime reportTime = GetDailyReportTime(m_current_day_start);
      if(!m_daily_report_sent && now >= reportTime)
        {
         GenerateDailyReport(m_current_day_start, reportTime);
         m_daily_report_sent = true;

         Print("[DAY CARRY] Daily report complete. ZigZag swings and market structure remain active for the next day on every symbol/timeframe.");
        }

      if(dayStart > m_current_day_start)
        {
         Print("[DAY CARRY] New day: continuing the existing M1, setup-TF and TP-TF engines; no structure or swing reset.");
         m_current_day_start = dayStart;
         m_daily_report_sent = false;
         LoadDailyJournal(m_current_day_start,true);
        }
     }

   void ResumeQualifiedReplacement(string symbol)
     {
      for(int i=0;i<m_total_instances;i++)
        {
         if(m_instances[i].m_symbol!=symbol || m_instances[i].m_replacementSetup=="") continue;
         // Reconcile partial/uncertain broker fills before allowing another close.
         for(int j=0;j<m_total_instances;j++)
            if(m_instances[j].m_symbol==symbol) m_instances[j].ManageStagedTP(m_trade);
         bool ready=PrepareSymbolClusters(symbol);
         m_instances[i].ProcessLive(m_trade,m_wa,m_sendWa,ready);
        }
     }

   void              OnTradeTransaction(const MqlTradeTransaction &trans, const MqlTradeRequest &request, const MqlTradeResult &result)
     {
      if(trans.type == TRADE_TRANSACTION_DEAL_ADD)
        {
         ulong deal = trans.deal;
         if(HistoryDealSelect(deal))
           {
            long entry = HistoryDealGetInteger(deal, DEAL_ENTRY);
            if(entry == DEAL_ENTRY_OUT || entry == DEAL_ENTRY_OUT_BY || entry == DEAL_ENTRY_INOUT)
              {
               double profit = HistoryDealGetDouble(deal, DEAL_PROFIT) +
                               HistoryDealGetDouble(deal, DEAL_SWAP) +
                               HistoryDealGetDouble(deal, DEAL_COMMISSION);
               string sym = HistoryDealGetString(deal, DEAL_SYMBOL);
               ulong positionId = (ulong)HistoryDealGetInteger(deal, DEAL_POSITION_ID);
               datetime closeTime = (datetime)HistoryDealGetInteger(deal, DEAL_TIME);
               double closePrice = HistoryDealGetDouble(deal, DEAL_PRICE);

               for(int i = 0; i < m_total_instances; i++)
                  if(m_instances[i].m_symbol == sym)
                     m_instances[i].RecordClosedTrade(positionId, closeTime, closePrice, profit);

               ResumeQualifiedReplacement(sym);
               SaveDailyJournal(m_current_day_start);

               if(m_sendWa)
                 {
                  string outcomeStr = (profit >= 0) ? "🟢 *EXIT DEAL PROFIT*" : "🔴 *EXIT DEAL LOSS*";
                  string msg = GetWAHeader() + StringFormat(
                                  "%s | %s\n"
                                  "Ticket: #%I64u\n"
                                  "P/L: %s$%.2f",
                                  outcomeStr, sym, positionId, (profit >= 0 ? "+" : "-"), MathAbs(profit));
                  m_wa.SendMessage(msg);
                 }
              }
           }
        }
     }
  };

#endif
//+------------------------------------------------------------------+

// END FILE: Include\Custom\Marcotrades\marco_live_auto.mqh
