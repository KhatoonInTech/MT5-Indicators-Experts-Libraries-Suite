//+------------------------------------------------------------------+
//|                           gold_deVanci_backtest.mqh                |
//|                 SMC Dual-Timeframe LB & Inducement Backtester    |
//|                 Strict Wave-Touch Audit & HTF ZigZag Pivot Entry |
//|                 With Opposing Leg Filter & Dynamic TP Priorities |
//|                 With 50% TP Overlap Progress & Pure Exit SL Mode |
//|                 With Spread-Inclusive TP & Vicinity Rejection    |
//+------------------------------------------------------------------+
#property copyright "Marcotrades SMC Architecture"
#property version   "2.10"

#ifndef GOLD_DEVANCI_BACKTEST_MQH
#define GOLD_DEVANCI_BACKTEST_MQH

#include <Custom\Marcotrades\gold_deVanci_inducements.mqh>
#include <Custom\Marcotrades\gold_deVanci_entry.mqh>
#include <Custom\Marcotrades\gold_deVanci_exits.mqh>
#include <Custom\Marcotrades\gold_deVanci_entry_candle_sl.mqh>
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
#include <Custom\Marcotrades\raw_exit_context.mqh>
#include <Custom\Marcotrades\momentum_context.mqh>
#include <Custom\Marcotrades\lb_extension.mqh>
#include <Custom\Marcotrades\symbol_units.mqh>
#include <Custom\Marcotrades\sl_buffer.mqh>
#include <Custom\Marcotrades\tp_vicinity.mqh>
#include <Custom\Marcotrades\staged_tp.mqh>
#include <Custom\Marcotrades\liquidity_blocks.mqh>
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
   CInducementLogic goldGuardInd; // Independent configured-touch history for IND entry/exit guards.
   CLiquidityBlockLogic* lbs;
   datetime times[];
   datetime goldLowStarts[], goldHighStarts[];
   datetime goldBuySweepLinks[], goldSellSweepLinks[];
   SMarcoEntryInd goldSweepIndZones[]; // Historical guard IND bounds, independent of entry-filter mode.
   SRejectionIndMitigation goldChainIndMitigations[];
   string goldChainIndIds[];
   datetime goldStructureEvents[];
   int goldStructureDirections[];
   double opens[], highs[], lows[], closes[];
   string knownIds[];
   datetime availableTimes[];
   string entryPolicyIds[];
   datetime entryPolicyTimes[];
   bool applyEntryPolicyToPreventionExits;
   ENUM_TIMEFRAMES frame;
   int goldGuardTouches;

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
   CMarcoM1LBContext(ENUM_TIMEFRAMES entryFrame)
     {
      frame=entryFrame;
      goldGuardTouches=2;
      ms = new CMarketStructure();
      ms.Init(false, false, frame);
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
             bool applyEntryPolicy, ENUM_TIMEFRAMES entryFrame, int guardMinTouches=2)
     {
      frame=entryFrame;
      goldGuardTouches=guardMinTouches;
      ms.Init(false,false,frame);
      applyEntryPolicyToPreventionExits=applyEntryPolicy;
      ind.Init(minTouches, proximity, checkDS, checkOB, checkSP, checkFZ, checkBB,
               strictOrigin, mergeClusters, tolerance, expandBounds);
      ArrayResize(goldSweepIndZones,0);
      ArrayResize(goldChainIndMitigations,0); ArrayResize(goldChainIndIds,0);
      goldGuardInd.ResetState();
      goldGuardInd.Init(guardMinTouches, proximity, checkDS, checkOB, checkSP, checkFZ, checkBB,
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
      int priorTrend=ms.trend;
      int priorEventCount=ms.all_event_names.Total();
      datetime priorProtected=ms.protected_level_time,priorTarget=ms.target_level_time,priorBreak=ms.last_breakout_time;
      ms.Update(i, times, highs, lows, closes, zz);
      CaptureGoldStructure(i,priorEventCount);
      bool newStructure=ms.last_breakout_time==barTime && ms.last_breakout_time!=priorBreak;
      ArrayResize(goldLowStarts,i+1,2048); ArrayResize(goldHighStarts,i+1,2048);
      goldLowStarts[i]=EntryStructureScanStart(false,CGoldDeVanciEntry::MitigationAnchor(false,newStructure,
         priorTrend,priorProtected,priorTarget,ms.trend,ms.protected_level_time,ms.target_level_time),zz);
      goldHighStarts[i]=EntryStructureScanStart(true,CGoldDeVanciEntry::MitigationAnchor(true,newStructure,
         priorTrend,priorProtected,priorTarget,ms.trend,ms.protected_level_time,ms.target_level_time),zz);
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
      goldGuardInd.Process(i, times, opens, highs, lows, closes, zz, ms, ds, sp, ob, fz, bb, pipSize);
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
      CaptureGoldChainIndMitigations(available);
      CaptureGoldSweepIndZones(available);
      // Freeze names as known at this close: sweep renaming on later bars must
      // neither add nor remove a veto on an already mitigated setup.
      ArrayResize(goldBuySweepLinks,i+1,2048); ArrayResize(goldSellSweepLinks,i+1,2048);
      goldBuySweepLinks[i]=SweepContinuation(true,barTime);
      goldSellSweepLinks[i]=SweepContinuation(false,barTime);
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

   datetime EntryStructureScanStart(bool high,datetime pivotTime,ZigZag* zz)
     {
      if(pivotTime<=0 || zz==NULL) return pivotTime;
      // Include the incoming leg that formed this exact structural pivot,
      // not the most recent internal pivot and not an unrelated older swing.
      for(int p=zz.pivots.Total()-1;p>=0;p--)
        {
         Pivot* pv=(Pivot*)zz.pivots.At(p);
         if(pv==NULL || pv==zz.projection || pv.start==NULL || pv.end==NULL ||
            StringFind(pv.ln,"ZZ_Proj")>=0 || pv.isHigh!=high || pv.end.time!=pivotTime) continue;
         if(pv.start.time>0 && pv.start.time<pivotTime) return pv.start.time;
        }
      return pivotTime;
     }

   bool OpposingIndMitigation(bool buy,datetime from,datetime through,double setupLow,double setupHigh,
                               datetime now,string &opposingId)
     {
      opposingId="";
      int seconds=PeriodSeconds(frame);
      // Locate the closed entry-TF candle that actually mitigated the setup
      // during its setup-TF mitigation candle. Never use a future/current bar.
      for(int i=0;i<ArraySize(times);i++)
        {
         if(times[i]>=through) break;
         if(times[i]+seconds<=from || times[i]+seconds>now) continue;
         if(!CGoldIndMitigation::Breached(buy,setupLow,setupHigh,highs[i],lows[i],closes[i])) continue;
         datetime anchor=buy ? goldHighStarts[i] : goldLowStarts[i];
         for(int z=0;z<goldGuardInd.m_zones.Total();z++)
           {
            CInducementZone* opposite=(CInducementZone*)goldGuardInd.m_zones.At(z);
            if(opposite==NULL) continue;
            if(CGoldDeVanciEntry::ProtectedMitigationLinked(buy,times[i],anchor,
                  opposite.isBullish,opposite.isInducement,opposite.structureRejected,opposite.isMitigated,
                  opposite.qualifiedTime,opposite.mitigationTime))
              { opposingId=opposite.id; return true; }
           }
         return false; // Only the first actual mitigation, not a later re-cross.
        }
      return false;
     }

   void CaptureGoldChainIndMitigations(datetime available)
     {
      for(int pool=0;pool<2;pool++)
      for(int z=0;z<(pool==0 ? goldGuardInd.m_zones.Total() : ind.m_zones.Total());z++)
        {
         CInducementZone* zone=(CInducementZone*)(pool==0 ? goldGuardInd.m_zones.At(z) : ind.m_zones.At(z));
         if(zone==NULL || !CGoldDeVanciEntry::MitigationReady(zone.isInducement,zone.structureRejected,
               zone.isMitigated,zone.qualifiedTime,zone.mitigationTime,PeriodSeconds(frame),available)) continue;
         string id=(pool==0 ? "guard|" : "entry|")+zone.id;
         bool seen=false;
         for(int n=ArraySize(goldChainIndIds)-1;n>=0;n--)
            if(goldChainIndIds[n]==id) { seen=true; break; }
         if(seen) continue;
         // A completed-chart zone first qualified after mitigation cannot
         // become a historical source. It must have been captured active.
         bool activeBefore=false;
         for(int n=ArraySize(goldSweepIndZones)-1;n>=0;n--)
            if(goldSweepIndZones[n].id==id && goldSweepIndZones[n].available<=zone.mitigationTime &&
               (goldSweepIndZones[n].until==0 || goldSweepIndZones[n].until>zone.mitigationTime))
              { activeBefore=true; break; }
         if(!activeBefore) continue;
         int n=ArraySize(goldChainIndIds);
         ArrayResize(goldChainIndIds,n+1); ArrayResize(goldChainIndMitigations,n+1);
         goldChainIndIds[n]=id; goldChainIndMitigations[n].bull=zone.isBullish;
         goldChainIndMitigations[n].time=zone.mitigationTime;
         goldChainIndMitigations[n].available=available;
        }
     }

   bool GoldIndStructureChain(bool buy,datetime sourceMitigation,datetime targetMitigation,datetime knownAt)
     {
      int matching=0,counter=0;
      datetime cursor=targetMitigation+1;
      while(cursor>sourceMitigation)
        {
         SRejectionEvent prior; ZeroMemory(prior);
         for(int e=0;e<rejectionHistory.EventCount();e++)
           {
            SRejectionEvent event;
            if(!rejectionHistory.EventAt(e,knownAt,event) || event.time>=cursor ||
               event.time<=sourceMitigation || event.time<=prior.time ||
               CTradeRejectionHistory::StructureDirection(event.name)==0) continue;
            prior=event;
           }
         if(prior.time<=0) break;
         cursor=prior.time;
         // BSL-Swept remains BL; SSL-Swept remains BR. In this IND-to-IND
         // chain, sweeps obey the same directional continuity rules as BOS/CHoCH.
         int direction=CTradeRejectionHistory::StructureDirection(prior.name);
         if(direction==(buy ? -1 : 1)) { matching++; counter=0; }
         else if(++counter>2 || (matching==0 && counter==2)) return false;
        }
      // One unbracketed counter is allowed at either end; two need brackets.
      return matching>0 && counter<=1;
     }

   bool LinkedIndStructureMitigation(bool buy,datetime from,datetime through,double setupLow,double setupHigh,
                                      datetime now,string &sourceId,datetime &sourceTime)
     {
      sourceId=""; sourceTime=0;
      int seconds=PeriodSeconds(frame);
      for(int i=0;i<ArraySize(times);i++)
        {
         if(times[i]>=through) break;
         datetime closedAt=times[i]+seconds;
         if(closedAt<=from || closedAt>now) continue;
         if(!CGoldIndMitigation::Breached(buy,setupLow,setupHigh,highs[i],lows[i],closes[i])) continue;
         // Freeze the chain at the FIRST actual mitigating candle's close,
         // even when the setup TF recognises mitigation several candles later.
         for(int z=ArraySize(goldChainIndMitigations)-1;z>=0;z--)
           {
            SRejectionIndMitigation source=goldChainIndMitigations[z];
            if(source.bull==buy || source.time>=times[i] || source.available>closedAt) continue;
            if(!GoldIndStructureChain(buy,source.time,times[i],closedAt)) continue;
            sourceId=goldChainIndIds[z]; sourceTime=source.time; return true;
           }
         return false; // A later re-cross must never repair an earlier broken chain.
        }
      return false;
     }

   // Count distinct structures strictly between the two valid mitigations.
   // Use names known at target mitigation; later confirmations cannot rescue it.
   bool GoldIndTooFewStructures(bool buy,datetime from,datetime through,double setupLow,double setupHigh,
                                datetime now,string &sourceId,datetime &sourceTime,int &matching)
     {
      sourceId=""; sourceTime=0; matching=0;
      int seconds=PeriodSeconds(frame);
      for(int i=0;i<ArraySize(times);i++)
        {
         if(times[i]>=through) break;
         datetime known=times[i]+seconds;
         if(known<=from || known>now) continue;
         if(!CGoldIndMitigation::Breached(buy,setupLow,setupHigh,highs[i],lows[i],closes[i])) continue;
         for(int z=0;z<ArraySize(goldChainIndMitigations);z++)
           {
            SRejectionIndMitigation source=goldChainIndMitigations[z];
            if(source.bull==buy || source.time>=times[i] || source.available>known || source.time<=sourceTime) continue;
            sourceId=goldChainIndIds[z]; sourceTime=source.time;
           }
         if(sourceTime<=0) return false;
         datetime cursor=sourceTime;
         while(matching<3)
           {
            SRejectionEvent next; ZeroMemory(next);
            for(int e=0;e<rejectionHistory.EventCount();e++)
              {
               SRejectionEvent event;
               if(!rejectionHistory.EventAt(e,known,event) || event.time<=cursor || event.time>=times[i] ||
                  CTradeRejectionHistory::StructureDirection(event.name)==0 ||
                  (next.time>0 && event.time>=next.time)) continue;
               next=event;
              }
            if(next.time<=0) break;
            cursor=next.time;
            if(CTradeRejectionHistory::StructureDirection(next.name)==(buy ? 1 : -1)) matching++;
           }
         return matching<3;
        }
      return false;
     }

   double GoldStructureProtectedPrice(datetime eventTime,datetime knownAt,int direction)
     {
      for(int e=0;e<rejectionHistory.EventCount();e++)
        {
         SRejectionEvent event;
         if(!rejectionHistory.EventAt(e,knownAt,event) || event.time!=eventTime || event.time>=knownAt) continue;
         bool matches=direction==1 ? (event.name=="BL-BOS" || event.name=="BL-CHoCH") :
                                     (event.name=="BR-BOS" || event.name=="BR-CHoCH");
         if(matches && event.originTime>0 && event.originTime<=event.time && event.originPrice>0)
            return event.originPrice;
        }
      return 0;
     }

   // Record only qualified, active guard zones. Bounds and retirement are
   // versioned at the candle close when they become known, never at origin.
   void CaptureGoldSweepIndZones(datetime available)
     {
      for(int i=0;i<ArraySize(goldSweepIndZones);i++) goldSweepIndZones[i].seen=false;
      for(int pool=0;pool<2;pool++)
      for(int z=0;z<(pool==0 ? goldGuardInd.m_zones.Total() : ind.m_zones.Total());z++)
        {
         CInducementZone* zone=(CInducementZone*)(pool==0 ? goldGuardInd.m_zones.At(z) : ind.m_zones.At(z));
         if(zone==NULL || !zone.isInducement || zone.isMitigated) continue;
         string zoneId=(pool==0 ? "guard|" : "entry|")+zone.id;
         int found=-1;
         for(int i=ArraySize(goldSweepIndZones)-1;i>=0;i--)
            if(goldSweepIndZones[i].id==zoneId && goldSweepIndZones[i].until==0)
              { found=i; break; }
         if(found>=0 && (goldSweepIndZones[found].bull!=zone.isBullish ||
                        goldSweepIndZones[found].low!=zone.zoneLow || goldSweepIndZones[found].high!=zone.zoneHigh))
           { goldSweepIndZones[found].until=available; found=-1; }
         if(found<0)
           {
            found=ArraySize(goldSweepIndZones); ArrayResize(goldSweepIndZones,found+1);
            goldSweepIndZones[found].id=zoneId; goldSweepIndZones[found].bull=zone.isBullish;
            goldSweepIndZones[found].low=zone.zoneLow; goldSweepIndZones[found].high=zone.zoneHigh;
            goldSweepIndZones[found].available=available; goldSweepIndZones[found].until=0;
           }
         goldSweepIndZones[found].seen=true;
        }
      for(int i=0;i<ArraySize(goldSweepIndZones);i++)
         if(!goldSweepIndZones[i].seen && goldSweepIndZones[i].until==0) goldSweepIndZones[i].until=available;
     }

   bool GoldSweepPivotFormedInsideInd(datetime sweepTime,int direction,datetime knownAt)
     {
      for(int e=0;e<rejectionHistory.EventCount();e++)
        {
         SRejectionEvent source;
         if(!rejectionHistory.EventAt(e,knownAt,source) || source.time!=sweepTime ||
            source.name!=(direction==1 ? "BSL-Swept" : "SSL-Swept")) continue;
         datetime pivotTime=0; double pivotPrice=0;
         GoldSweepProtectedPivot(source.time,source.available,direction,pivotTime,pivotPrice);
         if(pivotTime<=0 || pivotPrice<=0) return false;
         // Pivot times identify candle opens; use the completed pivot candle,
         // as with the existing pivot-in-IND guard, not sweep confirmation time.
         datetime formed=pivotTime+PeriodSeconds(frame);
         if(formed>source.available) return false;
         for(int z=0;z<ArraySize(goldSweepIndZones);z++)
           {
            SMarcoEntryInd zone=goldSweepIndZones[z];
            if(zone.bull==(direction==1) && zone.available<=formed &&
               (zone.until==0 || formed<zone.until) && pivotPrice>=zone.low && pivotPrice<=zone.high) return true;
           }
         return false;
        }
      return false;
     }

   datetime SweepContinuation(bool buy,datetime through)
     {
      bool followed=false; int counterStructures=0;
      string sweep=buy ? "SSL-Swept" : "BSL-Swept";
      string bos=buy ? "BR-BOS" : "BL-BOS";
      string choch=buy ? "BR-CHoCH" : "BL-CHoCH";
      // Trace the continuous structural approach across internal ZigZag swings.
      // One counter-direction BOS/CHoCH needs no bracket. Two require
      // matching-direction structures on both sides; three break the chain.
      for(int e=ms.all_event_names.Total()-1;e>=0;e--)
        {
         datetime at=(datetime)ms.all_event_times.At(e);
         if(at>through) continue;
         string name=ms.all_event_names.At(e);
         if(name==bos || name==choch) { followed=true; counterStructures=0; continue; }
         if(name==(buy ? "BL-BOS" : "BR-BOS") || name==(buy ? "BL-CHoCH" : "BR-CHoCH"))
           {
            if(++counterStructures>2 || (!followed && counterStructures==2)) return 0;
            continue;
           }
         if(name==sweep && followed && counterStructures<=1 && at>0 && at<through)
            return GoldSweepPivotFormedInsideInd(at,buy ? -1 : 1,through+PeriodSeconds(frame)) ? 0 : at;
         return 0;
        }
      return 0;
     }

   bool LinkedSweepMitigation(bool buy,datetime from,datetime through,double setupLow,double setupHigh,
                               datetime now,datetime &sweepTime)
     {
      sweepTime=0;
      int seconds=PeriodSeconds(frame);
      for(int i=0;i<ArraySize(times);i++)
        {
         if(times[i]>=through) break;
         if(times[i]+seconds<=from || times[i]+seconds>now) continue;
         if(!CGoldIndMitigation::Breached(buy,setupLow,setupHigh,highs[i],lows[i],closes[i])) continue;
         // Match the first actual crossing, including its closed-bar structure.
         // Never replace it with a later re-cross or a later sweep confirmation.
         sweepTime=buy ? goldBuySweepLinks[i] : goldSellSweepLinks[i];
         return sweepTime>0;
        }
      return false;
     }

   void CaptureGoldStructure(int i,int priorEventCount)
     {
      ArrayResize(goldStructureEvents,i+1,2048); ArrayResize(goldStructureDirections,i+1,2048);
      goldStructureEvents[i]=0; goldStructureDirections[i]=0;
      if(ms.all_event_names.Total()>priorEventCount)
        {
         int last=ms.all_event_names.Total()-1;
         string name=ms.all_event_names.At(last);
         goldStructureDirections[i]=(name=="BL-BOS" || name=="BL-CHoCH") ? 1 :
                                    ((name=="BR-BOS" || name=="BR-CHoCH") ? -1 : 0);
         goldStructureEvents[i]=(datetime)ms.all_event_times.At(last);
        }
     }

   bool GoldStructureAtClose(datetime now,datetime &eventTime,int &direction,double &price)
     {
      eventTime=0; direction=0; price=0;
      for(int i=ArraySize(times)-1;i>=0;i--)
        {
         datetime available=times[i]+PeriodSeconds(frame);
         if(available>now) continue;
         if(available!=now) return false;
         eventTime=goldStructureEvents[i]; direction=goldStructureDirections[i]; price=closes[i];
         return eventTime>0 && direction!=0;
        }
      return false;
     }

   datetime GoldSignalClose(datetime now)
     {
      for(int i=ArraySize(times)-1;i>=0;i--)
         if(times[i]+PeriodSeconds(frame)<=now) return times[i]+PeriodSeconds(frame);
      return 0;
     }

   void GoldSweepProtectedPivot(datetime sweepTime,datetime available,int direction,
                                datetime &pivotTime,double &pivotPrice)
     {
      pivotTime=0; pivotPrice=0;
      datetime confirmationTime=0;
      for(int j=0;j<rejectionHistory.EventCount();j++)
        {
         SRejectionEvent confirmation;
         if(!rejectionHistory.EventAt(j,available,confirmation) || confirmation.available!=available ||
            confirmation.time<=sweepTime || confirmation.time>=available || confirmation.time<=confirmationTime) continue;
         bool sameDirection=direction==1 ?
            (confirmation.name=="BL-BOS" || confirmation.name=="BL-CHoCH") :
            (confirmation.name=="BR-BOS" || confirmation.name=="BR-CHoCH");
         if(!sameDirection) continue;
         confirmationTime=confirmation.time;
         pivotTime=confirmation.originTime; pivotPrice=confirmation.originPrice;
        }
     }

   void ExtendGoldSweepLeg(SGoldSweepSignal &signal)
     {
      signal.legStart=signal.time;
      if(signal.pivotTime<=0 || signal.pivotPrice<=0) return;
      datetime cursor=signal.time;
      bool buy=signal.direction==1;
      while(cursor>0)
        {
         SRejectionEvent previous; ZeroMemory(previous);
         for(int e=0;e<rejectionHistory.EventCount();e++)
           {
            SRejectionEvent event;
            if(!rejectionHistory.EventAt(e,signal.available,event) || event.time>=cursor ||
               event.time<=previous.time || CTradeRejectionHistory::StructureDirection(event.name)==0) continue;
            previous=event;
           }
         if(previous.time<=0 || CTradeRejectionHistory::StructureDirection(previous.name)!=signal.direction) break;
         cursor=previous.time;
         if(previous.name!=(buy ? "BSL-Swept" : "SSL-Swept")) continue;
         datetime pivotTime=0; double pivotPrice=0;
         GoldSweepProtectedPivot(previous.time,previous.available,signal.direction,pivotTime,pivotPrice);
         if(pivotTime<=0 || pivotPrice<=0) break;
         // A broken older protected pivot starts a new leg. Internal higher
         // lows / lower highs must not tighten an unbroken sweep anchor.
         bool broken=buy ? signal.pivotPrice<pivotPrice : signal.pivotPrice>pivotPrice;
         for(int b=0;!broken && b<ArraySize(times);b++)
           {
            if(times[b]<previous.available || times[b]+PeriodSeconds(frame)>signal.available) continue;
            broken=buy ? lows[b]<pivotPrice : highs[b]>pivotPrice;
           }
         if(broken) break;
         signal.legStart=previous.time;
         signal.pivotTime=pivotTime; signal.pivotPrice=pivotPrice;
        }
     }

   bool GoldSweepSingleStructure(const SGoldSweepSignal &signal)
     {
      if(signal.time<=0 || signal.available<=signal.time || (signal.direction!=1 && signal.direction!=-1)) return false;
      // Inspect the frozen chain before the sweep, excluding exactly its two
      // immediately preceding BOS/CHoCH events. The nearest must match the
      // sweep direction; the next may be either direction. Then count three
      // matching BOS/CHoCH events, bridging at most two opposite structures
      // with a bracket required only for two. A lone counter is tolerated
      // without a bracket. Sweeps end the chain.
      datetime cursor=signal.time;
      int position=0,matching=0,counter=0;
      while(cursor>0)
        {
         SRejectionEvent prior; ZeroMemory(prior);
         for(int e=0;e<rejectionHistory.EventCount();e++)
           {
            SRejectionEvent event;
            if(!rejectionHistory.EventAt(e,signal.available,event) || event.time>=cursor ||
               event.time<=prior.time || CTradeRejectionHistory::StructureDirection(event.name)==0) continue;
            prior=event;
           }
         if(prior.time<=0) return false;
         int direction=(prior.name=="BL-BOS" || prior.name=="BL-CHoCH") ? 1 :
                       (prior.name=="BR-BOS" || prior.name=="BR-CHoCH") ? -1 : 0;
         if(direction==0) return false;
         cursor=prior.time;
         if(position<2)
           {
            if(position==0 && direction!=signal.direction) return false;
            position++;
            continue;
           }
         if(direction==signal.direction)
           {
            counter=0;
            if(++matching>=3) return true;
           }
         else if(++counter>2 || (matching==0 && counter==2)) return false;
        }
      return false;
     }

   bool GoldSweepAtClose(datetime now,SGoldSweepSignal &signal)
     {
      ZeroMemory(signal);
      for(int i=0;i<rejectionHistory.EventCount();i++)
        {
         SRejectionEvent event;
         if(!rejectionHistory.EventAt(i,now,event) || event.available!=now || event.time>=now ||
            (event.name!="SSL-Swept" && event.name!="BSL-Swept") || event.time<=signal.time) continue;
         signal.time=event.time; signal.available=event.available;
         signal.sweepPrice=event.linePrice;
         signal.direction=event.name=="BSL-Swept" ? 1 : -1;
         signal.pivotTime=0; signal.pivotPrice=0;
         // A renamed CHoCH retains its OLD direction's protected pivot. The
         // structure that confirms the sweep records the NEW protected high
         // for SSL / low for BSL. Read its frozen history, not today's pivot.
         GoldSweepProtectedPivot(event.time,event.available,signal.direction,signal.pivotTime,signal.pivotPrice);
        }
      if(signal.time>0)
        {
         ExtendGoldSweepLeg(signal);
         signal.singleStructure=GoldSweepSingleStructure(signal);
        }
      return signal.time>0;
     }

   bool GoldSweepCounterRun(const SGoldSweepSignal &signal,datetime now,datetime &linkedSweep)
     {
      linkedSweep=0;
      if(signal.time<=0 || signal.available<=0 || signal.available>now) return false;
      datetime cursor=signal.time;
      bool previous=true; int opposingStructures=0,counterStructures=0;
      while(cursor>0)
        {
         SRejectionEvent prior; ZeroMemory(prior);
         for(int e=0;e<rejectionHistory.EventCount();e++)
           {
            SRejectionEvent event;
            // Freeze the chain at discovery; later relabelling cannot repair it.
            if(!rejectionHistory.EventAt(e,signal.available,event) || event.time>=cursor ||
               event.time<=prior.time || CTradeRejectionHistory::StructureDirection(event.name)==0) continue;
            prior=event;
           }
         if(prior.time<=0) return false;
         cursor=prior.time;
         if(previous)
           {
            previous=false;
            if(signal.direction==1 ? (prior.name!="BL-BOS" && prior.name!="BL-CHoCH") :
                                    (prior.name!="BR-BOS" && prior.name!="BR-CHoCH")) return false;
            continue; // Preserve the existing immediate pre-sweep exception.
           }
         if(prior.name==(signal.direction==1 ? "SSL-Swept" : "BSL-Swept"))
           {
            if(opposingStructures<=0 || counterStructures>1 ||
               GoldSweepPivotFormedInsideInd(prior.time,-signal.direction,signal.available)) return false;
            linkedSweep=prior.time; return true;
           }
         bool matching=signal.direction==1 ? (prior.name=="BR-BOS" || prior.name=="BR-CHoCH") :
                                              (prior.name=="BL-BOS" || prior.name=="BL-CHoCH");
         if(matching) { opposingStructures++; counterStructures=0; continue; }
         bool counter=signal.direction==1 ? (prior.name=="BL-BOS" || prior.name=="BL-CHoCH") :
                                             (prior.name=="BR-BOS" || prior.name=="BR-CHoCH");
         if(!counter || ++counterStructures>2 || (opposingStructures<=0 && counterStructures==2)) return false;
        }
      return false;
     }

   bool GoldSweepRepeatRequired(const SGoldSweepRepeat &state,const SGoldSweepSignal &signal)
     {
      SGoldSweepSignal blocked=signal.direction==1 ? state.blockedBuy : state.blockedSell;
      if(blocked.time<=0 || blocked.time>=signal.time || blocked.available>=signal.available ||
         blocked.available<signal.available-signal.available%86400) return false;
      // Inspect only structures BEFORE sweep #2. Its own confirming structure
      // cannot be counted toward the three-structure exemption.
      datetime cursor=signal.time;
      int count=0;
      while(cursor>blocked.time)
        {
         SRejectionEvent prior; ZeroMemory(prior);
         for(int e=0;e<rejectionHistory.EventCount();e++)
           {
            SRejectionEvent event;
            if(!rejectionHistory.EventAt(e,signal.available,event) || event.time>=cursor ||
               event.time<=prior.time || CTradeRejectionHistory::StructureDirection(event.name)==0) continue;
            prior=event;
           }
         if(prior.time<=0) return false;
         if(prior.time==blocked.time)
            return prior.name==(signal.direction==1 ? "BSL-Swept" : "SSL-Swept") && count<3;
         bool matching=signal.direction==1 ? (prior.name=="BL-BOS" || prior.name=="BL-CHoCH") :
                                            (prior.name=="BR-BOS" || prior.name=="BR-CHoCH");
         if(!matching || ++count>=3) return false;
         cursor=prior.time;
        }
      return false;
     }

   bool GoldSweepAlternatingPattern(const SGoldSweepSignal &signal)
     {
      if(signal.time<=0 || signal.available<=signal.time || (signal.direction!=1 && signal.direction!=-1)) return false;
      datetime cursor=signal.time;
      // Before the renamed middle structure: one supporting structure,
      // immediately preceded by at least three opposite BOS/CHoCH structures.
      for(int n=0;n<4;n++)
        {
         SRejectionEvent prior; ZeroMemory(prior);
         for(int e=0;e<rejectionHistory.EventCount();e++)
           {
            SRejectionEvent event;
            if(!rejectionHistory.EventAt(e,signal.available,event) || event.time>=cursor || event.time<=prior.time ||
               CTradeRejectionHistory::StructureDirection(event.name)==0) continue;
            prior=event;
           }
         int expected=n==0 ? signal.direction : -signal.direction;
         if(prior.time<=0 || (expected==1 ? (prior.name!="BL-BOS" && prior.name!="BL-CHoCH") :
                                             (prior.name!="BR-BOS" && prior.name!="BR-CHoCH"))) return false;
         cursor=prior.time;
        }
      return true;
     }

   void ResolveGoldSweepRepeat(SGoldSweepRepeat &state,datetime now,bool patternWait=false)
     {
      if(state.seen==now || now<=0) return;
      SGoldSweepSignal fresh; GoldSweepAtClose(now,fresh);
      datetime eventTime=0; int direction=0; double close=0;
      GoldStructureAtClose(now,eventTime,direction,close);
      bool valid=state.waiting && GoldSweepStillValid(state.pending,now);
      bool replaces=state.waiting && fresh.available==now &&
                    GoldSweepReplaces(state.pending.time,state.pending.direction,fresh);
      datetime pivotTime=0; double pivotPrice=0;
      if(fresh.available==now)
         GoldSweepProtectedPivot(fresh.time,fresh.available,fresh.direction,pivotTime,pivotPrice);
      CGoldRepeatedSweep::Step(state,fresh,now,eventTime,direction,
                              (GoldSweepRepeatRequired(state,fresh) || (patternWait && GoldSweepAlternatingPattern(fresh))),valid,replaces,pivotTime,pivotPrice);
     }

   bool GoldSweepStillValid(const SGoldSweepSignal &signal,datetime now)
     {
      for(int i=0;i<rejectionHistory.EventCount();i++)
        {
         SRejectionEvent event;
         if(rejectionHistory.EventAt(i,now,event) && event.time==signal.time)
            return event.name==(signal.direction==1 ? "BSL-Swept" : "SSL-Swept");
        }
      return false;
     }

   static bool SweepOpposingInd(const SGoldSweepSignal &signal,datetime now,ENUM_TIMEFRAMES tf,
                                CTradeRejectionHistory &history,CInducementLogic &guard,
                                const datetime &bars[],const datetime &lowStarts[],const datetime &highStarts[],
                                string &opposingId,int minTouches=0)
     {
      opposingId="";
      if(signal.time<=0 || signal.available>now || (signal.direction!=1 && signal.direction!=-1)) return false;
      bool buy=signal.direction==1;
      datetime sweepStart=signal.legStart>0 ? signal.legStart : signal.time;
      datetime adjacent=0;
      // Freeze the preceding same-direction structure as it was known when
      // this sweep printed. Include that structure, the sweep, and the
      // confirming/following structure, even if their names later change.
      for(int e=0;e<history.EventCount();e++)
        {
         SRejectionEvent event;
         if(!history.EventAt(e,signal.available,event) || event.time>=sweepStart || event.time<=adjacent) continue;
         if(buy ? (event.name=="BL-BOS" || event.name=="BL-CHoCH") :
                  (event.name=="BR-BOS" || event.name=="BR-CHoCH")) adjacent=event.time;
        }
      datetime first=adjacent>0 ? adjacent : sweepStart,from=first;
      int seconds=PeriodSeconds(tf);
      for(int b=0;b<ArraySize(bars);b++)
        {
         if(bars[b]+seconds>now) break; // Never use an unfinished setup-TF candle.
         if(bars[b]+seconds<=first) continue;
         // These snapshots already extend through the incoming ZigZag leg
         // forming the protected/target pivot (e.g. 00:45 before a 00:51 low).
         datetime anchor=buy ? highStarts[b] : lowStarts[b];
         if(anchor>0 && anchor<from) from=anchor;
        }
      for(int z=0;z<guard.m_zones.Total();z++)
        {
         CInducementZone* opposite=(CInducementZone*)guard.m_zones.At(z);
         if(opposite==NULL || opposite.isBullish==buy || opposite.mitigationTime<from || opposite.touchCount<minTouches) continue;
         if(CGoldDeVanciEntry::MitigationReady(opposite.isInducement,opposite.structureRejected,
               opposite.isMitigated,opposite.qualifiedTime,opposite.mitigationTime,seconds,now))
           { opposingId=opposite.id; return true; }
        }
      return false;
     }

   static bool SweepNearSameInd(const SGoldSweepSignal &signal,datetime now,ENUM_TIMEFRAMES tf,
                                CInducementLogic &guard,double distance,string &indId)
     {
      indId="";
      if(signal.time<=0 || signal.available>now) return false;
      bool buy=signal.direction==1;
      for(int z=0;z<guard.m_zones.Total();z++)
        {
         CInducementZone* zone=(CInducementZone*)guard.m_zones.At(z);
         if(zone==NULL || zone.isBullish!=buy || !zone.isInducement || zone.structureRejected ||
            zone.qualifiedTime<=0 || zone.qualifiedTime>now ||
            (zone.isMitigated && (zone.mitigationTime<=0 || zone.mitigationTime+PeriodSeconds(tf)<=now))) continue;
         if(CGoldDeVanciEntry::SweepWithinInd(buy,signal.sweepPrice,zone.zoneLow,zone.zoneHigh,distance))
           { indId=zone.id; return true; }
        }
      return false;
     }

   static void ActiveIndDirections(bool buy,double entry,datetime now,ENUM_TIMEFRAMES tf,
                                   CInducementLogic &zones,string &blocked,string &favoured)
     {
      for(int z=0;z<zones.m_zones.Total();z++)
        {
         CInducementZone* zone=(CInducementZone*)zones.m_zones.At(z);
         if(zone==NULL || !zone.isInducement || zone.structureRejected || zone.qualifiedTime<=0 ||
            zone.qualifiedTime>now || (zone.isMitigated &&
            (zone.mitigationTime<=0 || zone.mitigationTime+PeriodSeconds(tf)<=now))) continue;
         int direction=CGoldDeVanciEntry::ActiveIndDirection(buy,entry,zone.isBullish,zone.zoneLow,zone.zoneHigh);
         if(direction<0 && blocked=="") blocked=zone.id;
         if(direction>0 && favoured=="") favoured=zone.id;
        }
     }

   void GoldActiveIndDirections(bool buy,double entry,datetime now,string &blocked,string &favoured)
     {
      ActiveIndDirections(buy,entry,now,frame,goldGuardInd,blocked,favoured);
      ActiveIndDirections(buy,entry,now,frame,ind,blocked,favoured);
     }

   // Entry containment is inclusive and independent of all entry gate switches.
   static bool EntryEnclosedByActiveInd(bool buy,double entry,datetime now,ENUM_TIMEFRAMES tf,
                                       CInducementLogic &zones,string &id)
     {
      if(!MathIsValidNumber(entry) || entry<=0) return false;
      for(int z=0;z<zones.m_zones.Total();z++)
        {
         CInducementZone* zone=(CInducementZone*)zones.m_zones.At(z);
         if(zone==NULL || zone.isBullish!=buy || !zone.isInducement || zone.structureRejected ||
            zone.qualifiedTime<=0 || zone.qualifiedTime>now ||
            (zone.isMitigated && (zone.mitigationTime<=0 || zone.mitigationTime+PeriodSeconds(tf)<=now))) continue;
         if(entry>=zone.zoneLow && entry<=zone.zoneHigh) { id=zone.id; return true; }
        }
      return false;
     }

   bool GoldEntryEnclosedByActiveInd(bool buy,double entry,datetime now,string &id)
     {
      return EntryEnclosedByActiveInd(buy,entry,now,frame,goldGuardInd,id) ||
             (ind!=NULL && EntryEnclosedByActiveInd(buy,entry,now,frame,ind,id));
     }

   static bool ConversionActiveInd(bool buy,double entry,double pivot,datetime now,ENUM_TIMEFRAMES tf,
                                    CInducementLogic &zones,string &id)
     {
      for(int z=0;z<zones.m_zones.Total();z++)
        {
         CInducementZone* zone=(CInducementZone*)zones.m_zones.At(z);
         if(zone==NULL || !zone.isInducement || zone.structureRejected || zone.qualifiedTime<=0 ||
            zone.qualifiedTime>now || (zone.isMitigated &&
            (zone.mitigationTime<=0 || zone.mitigationTime+PeriodSeconds(tf)<=now))) continue;
         if(CGoldDeVanciEntry::ConversionIndAtReference(buy,entry,pivot,zone.isBullish,zone.zoneLow,zone.zoneHigh))
           { id=zone.id; return true; }
        }
      return false;
     }

   bool GoldConversionActiveInd(bool buy,double entry,double pivot,datetime now,string &id)
     {
      return ConversionActiveInd(buy,entry,pivot,now,frame,goldGuardInd,id) ||
             ConversionActiveInd(buy,entry,pivot,now,frame,ind,id);
     }

   static bool SweepBeyondActiveInd(const SGoldSweepSignal &signal,datetime now,ENUM_TIMEFRAMES tf,
                                    CInducementLogic &ind)
     {
      if(signal.time<=0 || signal.available>now || signal.sweepPrice<=0 ||
         !MathIsValidNumber(signal.sweepPrice)) return false;
      bool buy=signal.direction==1;
      for(int z=0;z<ind.m_zones.Total();z++)
        {
         CInducementZone *zone=(CInducementZone*)ind.m_zones.At(z);
         if(zone==NULL || zone.isBullish!=buy || !zone.isInducement || zone.structureRejected ||
            zone.qualifiedTime<=0 || zone.qualifiedTime>now ||
            (zone.isMitigated && (zone.mitigationTime<=0 || zone.mitigationTime+PeriodSeconds(tf)<=now))) continue;
         if(buy ? signal.sweepPrice>zone.zoneHigh : signal.sweepPrice<zone.zoneLow) return true;
        }
      return false;
     }

   bool GoldSweepBeyondActiveInd(const SGoldSweepSignal &signal,datetime now)
     {
      return ind!=NULL && SweepBeyondActiveInd(signal,now,frame,ind);
     }

   bool GoldSweepNearInd(const SGoldSweepSignal &signal,datetime now,double distance,string &indId,bool includeEntryZones=false)
     {
      if(SweepNearSameInd(signal,now,frame,goldGuardInd,distance,indId)) return true;
      return includeEntryZones && ind!=NULL && SweepNearSameInd(signal,now,frame,ind,distance,indId);
     }

   bool GoldSweepOpposingInd(const SGoldSweepSignal &signal,datetime now,string &opposingId)
     {
      if(SweepOpposingInd(signal,now,frame,rejectionHistory,goldGuardInd,
                         times,goldLowStarts,goldHighStarts,opposingId)) return true;
      // A lower-touch pool can reject a zone before its later valid entry
      // qualification. Include that valid zone if it meets the guard input.
      return ind!=NULL && SweepOpposingInd(signal,now,frame,rejectionHistory,ind,
                             times,goldLowStarts,goldHighStarts,opposingId,goldGuardTouches);
     }

   bool GoldSweepReplaces(datetime originalTime,int originalDirection,const SGoldSweepSignal &signal)
     {
      if(originalTime<=0 || originalDirection!=-signal.direction || originalTime>signal.time || signal.available<=0) return false;
      bool sourceWasSweep=false;
      datetime successor=0;
      for(int e=0;e<rejectionHistory.EventCount();e++)
        {
         SRejectionEvent before;
         if(!rejectionHistory.EventAt(e,signal.available-1,before)) continue;
         if(before.time==originalTime)
            sourceWasSweep=before.name==(originalDirection==1 ? "BSL-Swept" : "SSL-Swept");
         if(before.time>originalTime && CTradeRejectionHistory::StructureDirection(before.name)!=0 &&
            (successor==0 || before.time<successor)) successor=before.time;
        }
      // A simultaneous unrelated rename cannot claim an older position.
      if(!sourceWasSweep || (signal.time!=originalTime && successor!=signal.time)) return false;
      for(int i=0;i<rejectionHistory.EventCount();i++)
        {
         SRejectionEvent event;
         if(!rejectionHistory.EventAt(i,signal.available,event) || event.time!=originalTime ||
            event.available!=signal.available) continue;
         // Rules 3/4 rename the old sweep to CHoCH while its successor becomes
         // the opposite sweep. A direct opposite rename also belongs to it.
         if(event.time==signal.time)
            return event.name==(signal.direction==1 ? "BSL-Swept" : "SSL-Swept");
         return event.name==(signal.direction==1 ? "BL-CHoCH" : "BR-CHoCH");
        }
      return false;
     }

   bool GoldReversalMitigation(bool buy,datetime opened,datetime from,datetime through,
                               double setupLow,double setupHigh,datetime now,
                               datetime &mitigation,int &supportingStructures)
     {
      mitigation=0; supportingStructures=0;
      int seconds=PeriodSeconds(frame);
      for(int i=0;i<ArraySize(times);i++)
        {
         if(times[i]>=through) break;
         datetime available=times[i]+seconds;
         if(available<=from || available>now) continue;
         if(!CGoldIndMitigation::Breached(buy,setupLow,setupHigh,highs[i],lows[i],closes[i])) continue;
         mitigation=times[i];
         // Read the names known at mitigation, never later repaint/renaming.
         // Continuity starts at the first open position, across all internal swings.
         for(int e=0;e<rejectionHistory.EventCount();e++)
           {
            SRejectionEvent event;
            if(!rejectionHistory.EventAt(e,available,event) || event.time<opened || event.available<=opened) continue;
            int direction=CMarcoOpposingSequence::Direction(event.name);
            if(direction==(buy ? 1 : -1)) { supportingStructures=-1; break; }
            if(direction==0 || event.name=="BSL-Swept" || event.name=="SSL-Swept") continue;
            supportingStructures++;
           }
         return true;
        }
      return false;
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
   SL_LOCATION_CONFIRM_PIVOT,     // Confirmation pivot
   SL_LOCATION_ENTRY_CANDLE_HL    // Entry candle high/low (known at entry; percentage buffer)
  };
#endif

struct SSimulatedTrade
  {
#ifdef MARCO_RECOVERY_WORKER
   string recoveryLB;
#endif
   SMarcoTPPlan       tpPlan;
   string goldIndTargets, goldIndSeen;
   string goldIndPaidMitigations,goldDeferredZone;
   bool goldReversalDeferred;
   datetime goldDeferredMitigation;
   int goldIndTargetCount;
   SGoldProfitFallback goldFallback;
   bool goldBreakevenPending; // Stop protection held by an active matching IND.
   datetime goldHalfStopAt; // After mitigation, hold midpoint until a later qualifying profit event.
   SGoldIndExit goldIndExits[];
   SGoldSweepExit goldSweepExit;
   SGoldSweepRepeat goldSweepRepeat;
   datetime goldEntryBar; // Opening bar for stops when its first tick arrives after the nominal bar time.
   int goldSweepEntryTF;
   datetime goldSweepTime;
   double goldSweepEntryPivot; // Freeze original protected pivot; trailing SL must not replace it.
   datetime goldConversionAfter,goldConversionEvent;
   SGoldSweepSignal goldConversionSignal;
   bool goldSweepOpenedFlat,goldStopped,goldSweepReplacementAttempted;
   SGoldSweepSignal goldSweepReplacement;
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
   bool              indEntry; // False: retained LB guard record; true: IND entry candidate.
   datetime          indAvailable, indQualified;
   datetime          indMitigatingStructure, indAttemptPivot;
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
   datetime goldAnchorBar[], goldAnchorLow[], goldAnchorHigh[];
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
   CInducementLogic goldGuardIndHtf; // Does not supply entries, targets, or LB qualification.
   CLiquidityBlockLogic* lbLogicHtf;
   CLiquidityBlockLogic* lbLogicLtf;
   bool prepared;
   datetime fillTime;
   double fillBid,fillAsk;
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
      m_goldSweepEntrySeen=0;
      ZeroMemory(m_goldSweepEntryRepeat);
      ArrayResize(m_goldSweepRejections,0);
      ArrayResize(m_goldSweepConfirmations,0);
      m_wins=0; m_losses=0; m_totalLots=0; m_totalRewards=0; m_htf_lb_count=0;
      ArrayResize(m_trades,0); ArrayResize(m_htf_lbs,0); ArrayResize(m_pivotConfirmations,0);
      ResetM1EntryEngine();
     }
   bool HistoryReady()
     {
      datetime start=0;
      ResetLastError();
      if(!CMarcoHistoryContext::ResolveStart(m_symbol,m_startWindow,start,EntryFrame()))
        {
         int error=GetLastError();
         MqlRates previous[];
         int count=CopyRates(m_symbol,EntryFrame(),(datetime)(CMarcoHistoryContext::DayStart(m_startWindow)-1),1,previous);
         m_historyDiagnostic=StringFormat("%s %s previous-session before=%s count=%d synchronized=%s error=%d/%d",
            m_symbol,EnumToString(EntryFrame()),TimeToString(m_startWindow,TIME_DATE|TIME_SECONDS),count,
            SeriesInfoInteger(m_symbol,EntryFrame(),SERIES_SYNCHRONIZED) ? "yes" : "no",error,GetLastError());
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
         ENUM_TIMEFRAMES intermediate[]; CMarcoMomentumContexts::Timeframes(intermediate,m_tradeTF,EntryFrame());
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
   datetime m_goldSweepEntrySeen;
   bool m_sweepAlternatingPatternWait;
   bool m_slsweptActiveIndConfirmation;
   SGoldSweepConfirmation m_goldSweepConfirmations[];
   SGoldSweepRepeat m_goldSweepEntryRepeat;
   SGoldSweepRejection m_goldSweepRejections[];
   bool m_enableSLSweptEntries;
   bool m_enableSLSweptExits;
   int m_guardIndMinTouches;
   bool m_activeIndEntryOverride;
   bool m_activeIndBlockade;
   bool m_slsweptEntryGuardrails;
   bool m_slsweptExitGuardrails;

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
      m_goldSweepEntrySeen=0;
      ZeroMemory(m_goldSweepEntryRepeat);
      ArrayResize(m_goldSweepRejections,0);
      ArrayResize(m_goldSweepConfirmations,0);
      m_enableSLSweptEntries=true;
      m_enableSLSweptExits=true;
      m_guardIndMinTouches=2;
      m_sweepAlternatingPatternWait=false;
      m_slsweptActiveIndConfirmation=true;
      m_activeIndEntryOverride=true;
      m_activeIndBlockade=true;
      m_slsweptEntryGuardrails=true;
      m_slsweptExitGuardrails=true;
      m_ticketCounter          = 1000;
      m_blockLessRR            = true;
      m_tpPriority1            = TP_PRIORITY_IND;
      m_allowOverlappingTrades = false;
      m_slLocation             = SL_LOCATION_LB_BOUNDARIES;
      m_adjustTPForSpread      = true;
      m_enableVicinityExit     = true;
      m_tpVicinityPips         = 1.0;
      m_tpVicinityTF           = PERIOD_CURRENT; // Resolved by Init from EntryFrame().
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
                          ENUM_TIMEFRAMES tpVicinityTF = PERIOD_CURRENT,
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

   double EntryLow(int k)
     { return m_htf_lbs[k].indEntry && m_htf_lbs[k].isBullish ? 0.0 : m_htf_lbs[k].zoneLow; }
   double EntryHigh(int k)
     { return m_htf_lbs[k].indEntry && !m_htf_lbs[k].isBullish ? DBL_MAX : m_htf_lbs[k].zoneHigh; }
   bool IndPivotReady(int k,datetime pivot,double price,datetime confirmed,datetime now)
     {
      // The extreme may form on the mitigating candle. Its timestamp is
      // distinct from when that candle closes and the setup becomes known.
      return m_htf_lbs[k].indEntry && m_htf_lbs[k].indAvailable>0 &&
             now>=m_htf_lbs[k].indAvailable && CGoldDeVanciEntry::PivotReady(m_htf_lbs[k].isBullish,
                !m_htf_lbs[k].isBullish,m_htf_lbs[k].entryTriggerTime,pivot,price,confirmed,now,
                m_htf_lbs[k].zoneLow,m_htf_lbs[k].zoneHigh);
     }
   bool IndSessionReady(int k,datetime now)
     {
      // Gold trades the new mitigation signal, even when the IND originated
      // before midnight. Do not carry an unfilled signal into another day.
      datetime available=m_htf_lbs[k].indAvailable;
      return m_htf_lbs[k].indEntry && available>0 && available<=now &&
             CMarcoLBEntryClusters::Day(available)==CMarcoLBEntryClusters::Day(now);
     }
   bool IndStructureWindow(int k,datetime now)
     {
      if(!m_htf_lbs[k].indEntry || now<m_htf_lbs[k].indAvailable ||
         CTradeRejection::Used(m_htf_lbs[k].touchCount,m_htf_lbs[k].isMitigated)) return false;
      datetime anchor=m_htf_lbs[k].indMitigatingStructure;
      if(anchor==0)
        {
         // Read the last three distinct structures as known before mitigation.
         // Later renames cannot change the decision. Only BOS/CHoCH count;
         // either sweep interrupts this particular consecutive run.
         // This early-entry exception requires strict adjacency, not the tolerant
         // counter-structure rules used by the separate entry blockers.
         datetime previousTime=0,before=m_htf_lbs[k].entryTriggerTime;
         int previousDirection=0,matchingStructures=0;
         for(int n=0;n<3;n++)
           {
            datetime latest=0;
            int direction=0; bool regular=false;
            for(int e=0;e<m_htfRejection.EventCount();e++)
              {
               SRejectionEvent previous;
               if(!m_htfRejection.EventAt(e,m_htf_lbs[k].entryTriggerTime,previous) ||
                  previous.time>=before || previous.time<=latest) continue;
               int candidate=CTradeRejectionHistory::StructureDirection(previous.name);
               if(candidate==0) continue;
               latest=previous.time; direction=candidate;
               regular=previous.name=="BL-BOS" || previous.name=="BL-CHoCH" ||
                       previous.name=="BR-BOS" || previous.name=="BR-CHoCH";
              }
            if(n==0) { previousTime=latest; previousDirection=direction; }
            if(latest==0 || !regular || direction!=(m_htf_lbs[k].isBullish ? 1 : -1)) break;
            matchingStructures++;
            before=latest;
           }
         bool waitForMitigating=InpAlwaysWaitIndMitigatingStructure || matchingStructures<3;
         // The first structure completing on/after mitigation becomes the anchor,
         // irrespective of its direction. Its successor ends either entry window.
         for(int e=0;e<m_htfRejection.EventCount();e++)
           {
            SRejectionEvent event;
            if(!m_htfRejection.EventAt(e,now,event) ||
               event.time<m_htf_lbs[k].entryTriggerTime || event.available<m_htf_lbs[k].indAvailable ||
               CTradeRejectionHistory::StructureDirection(event.name)==0 ||
               (anchor>0 && event.time>=anchor)) continue;
            anchor=event.time;
           }
         if(anchor==0)
           {
            if(waitForMitigating && now==m_htf_lbs[k].indAvailable)
               PrintFormat("[IND WAIT MITIGATING STRUCTURE] %s setup=%s IND=%s previous=%s/%s matching_run=%d; wait for first structure after mitigation",
                           m_symbol,EnumToString(m_tradeTF),m_htf_lbs[k].id,
                           previousDirection==1 ? "BL" : (previousDirection==-1 ? "BR" : "unknown"),TimeToString(previousTime,TIME_DATE|TIME_SECONDS),matchingStructures);
            return !waitForMitigating;
           }
         m_htf_lbs[k].indMitigatingStructure=anchor;
         PrintFormat("[IND MITIGATING STRUCTURE CONFIRMED] %s setup=%s IND=%s mitigating=%s known=%s; entry window open, expires at next structure",
                     m_symbol,EnumToString(m_tradeTF),m_htf_lbs[k].id,TimeToString(anchor,TIME_DATE|TIME_SECONDS),TimeToString(now,TIME_DATE|TIME_SECONDS));
        }
      for(int e=0;e<m_htfRejection.EventCount();e++)
        {
         SRejectionEvent event;
         if(!m_htfRejection.EventAt(e,now,event) || event.time<=anchor ||
            CTradeRejectionHistory::StructureDirection(event.name)==0) continue;
         m_htf_lbs[k].sourceActive=false;
         CTradeRejection::Retire(m_htf_lbs[k].touchCount,m_htf_lbs[k].isMitigated,m_htf_lbs[k].mitigationTime,now);
         PrintFormat("[IND STRUCTURE WINDOW EXPIRED] %s setup=%s IND=%s mitigating=%s next=%s available=%s; unfilled setup skipped",
                     m_symbol,EnumToString(m_tradeTF),m_htf_lbs[k].id,TimeToString(anchor,TIME_DATE|TIME_SECONDS),
                     TimeToString(event.time,TIME_DATE|TIME_SECONDS),TimeToString(event.available,TIME_DATE|TIME_SECONDS));
         return false;
        }
      return true;
     }

   bool IndPivotUnbroken(bool buy,datetime confirmed,double price,datetime now)
     {
      // Only candles already closed before this attempt. The current candle's
      // pre-crossing OHLC path is checked separately by ObservePivotEntryRange.
      for(int b=ArraySize(m_sim.run_time)-1;b>=0;b--)
        {
         if(m_sim.run_time[b]>=now) continue;
         if(m_sim.run_time[b]<confirmed) break;
         if(buy ? m_sim.run_low[b]<price : m_sim.run_high[b]>price) return false;
        }
      return true;
     }

   int IndPivotAttempts(int k,datetime now,ZigZag* zz,bool entryTF,datetime &attempts[])
     {
      ArrayResize(attempts,0);
      if(zz==NULL) return 0;
      double levels[];
      int count=entryTF ? ArraySize(m_m1PivotConfirmations) : ArraySize(m_pivotConfirmations);
      bool buy=m_htf_lbs[k].isBullish;
      for(int p=0;p<zz.pivots.Total() && p<count;p++)
        {
         Pivot* pv=(Pivot*)zz.pivots.At(p);
         if(pv==NULL || pv==zz.projection || StringFind(pv.ln,"ZZ_Proj")>=0 || pv.isHigh==buy) continue;
         SBacktestPivotConfirmation record;
         if(entryTF) record=m_m1PivotConfirmations[p]; else record=m_pivotConfirmations[p];
         if(record.pivotTime!=pv.end.time || record.price!=pv.end.price || record.isHigh!=pv.isHigh ||
            !IndPivotReady(k,record.pivotTime,record.price,record.availableTime,now) ||
            !IndPivotUnbroken(buy,record.availableTime,record.price,now)) continue;
         SMarcoPivotEntry edge; ZeroMemory(edge);
         if(!CMarcoPivotEntry::Prepare(edge,m_symbol,EntryFrame(),buy,record.pivotTime,record.availableTime,now)) continue;
         int n=ArraySize(attempts); ArrayResize(attempts,n+1); ArrayResize(levels,n+1);
         // The closest trigger in the entry direction crosses first. Try every
         // candidate through the normal checks, even when a newer pivot fails.
         int j=n;
         while(j>0 && (buy ? edge.level<levels[j-1] : edge.level>levels[j-1]))
           { attempts[j]=attempts[j-1]; levels[j]=levels[j-1]; j--; }
         attempts[j]=record.pivotTime; levels[j]=edge.level;
        }
      return ArraySize(attempts);
     }

   bool LastIndInStack(int k,datetime now)
     {
      if(!m_htf_lbs[k].indEntry) return false;
      // Compare all recognised INDs still active for this setup timeframe.
      // A deeper zone already mitigated before this source is not a pending stack.
      for(int z=0;z<m_sim.indHtf.m_zones.Total();z++)
        {
         CInducementZone* src=(CInducementZone*)m_sim.indHtf.m_zones.At(z);
         if(src==NULL || !src.isInducement || src.structureRejected ||
            src.isBullish!=m_htf_lbs[k].isBullish ||
            src.qualifiedTime<=0 || src.qualifiedTime>now ||
            src.createdTime>now ||
            "IND_ENTRY_"+src.id==m_htf_lbs[k].id) continue;
         bool deeper=src.isBullish ?
            (src.zoneLow<m_htf_lbs[k].zoneLow && src.zoneHigh<m_htf_lbs[k].zoneHigh) :
            (src.zoneLow>m_htf_lbs[k].zoneLow && src.zoneHigh>m_htf_lbs[k].zoneHigh);
         if(!deeper) continue;
         if(src.isMitigated && src.mitigationTime>0 &&
            src.mitigationTime<m_htf_lbs[k].entryTriggerTime) continue;
         // The outermost zone owns the entry, including its own mitigation
         // clock and fresh pivot. Never release an older, stale inner pivot.
         return false;
        }
      return true;
     }
   datetime GoldStructureScanStart(bool high,datetime pivotTime,ZigZag* zz)
     {
      if(pivotTime<=0 || zz==NULL) return pivotTime;
      // Include the incoming leg that formed this exact structural pivot,
      // not the most recent internal pivot and not an unrelated older swing.
      for(int p=zz.pivots.Total()-1;p>=0;p--)
        {
         Pivot* pv=(Pivot*)zz.pivots.At(p);
         if(pv==NULL || pv==zz.projection || pv.start==NULL || pv.end==NULL ||
            StringFind(pv.ln,"ZZ_Proj")>=0 || pv.isHigh!=high || pv.end.time!=pivotTime) continue;
         if(pv.start.time>0 && pv.start.time<pivotTime) return pv.start.time;
        }
      return pivotTime;
     }

   bool MitigatingLegFromOpposingInd(CInducementZone* setup,string &opposingId)
     {
      opposingId="";
      if(setup==NULL || m_sim.msHtf==NULL) return false;
      datetime anchor=0;
      // Registration may revisit an older zone: use its mitigation-time
      // snapshot, never whatever structure happens to be current now.
      for(int a=ArraySize(m_sim.goldAnchorBar)-1;a>=0;a--)
        {
         if(m_sim.goldAnchorBar[a]>setup.mitigationTime) continue;
         if(m_sim.goldAnchorBar[a]==setup.mitigationTime)
            anchor=setup.isBullish ? m_sim.goldAnchorHigh[a] : m_sim.goldAnchorLow[a];
         break;
        }
      for(int z=0;z<m_sim.goldGuardIndHtf.m_zones.Total();z++)
        {
         CInducementZone* opposite=(CInducementZone*)m_sim.goldGuardIndHtf.m_zones.At(z);
         if(opposite==NULL || opposite.id==setup.id) continue;
         if(CGoldDeVanciEntry::ProtectedMitigationLinked(setup.isBullish,setup.mitigationTime,
               anchor,opposite.isBullish,opposite.isInducement,opposite.structureRejected,
               opposite.isMitigated,opposite.qualifiedTime,opposite.mitigationTime))
           { opposingId=opposite.id; return true; }
        }
      return false;
     }
   bool SkipEntryTFIndLink(int k,datetime now)
     {
      if(!m_htf_lbs[k].indEntry || m_tradeTF==EntryFrame() || m1LBContext==NULL) return false;
      string opposingId="";
      if(!m1LBContext.OpposingIndMitigation(m_htf_lbs[k].isBullish,m_htf_lbs[k].entryTriggerTime,
            m_htf_lbs[k].indAvailable,m_htf_lbs[k].zoneLow,m_htf_lbs[k].zoneHigh,now,opposingId)) return false;
      m_htf_lbs[k].sourceActive=false;
      CTradeRejection::Retire(m_htf_lbs[k].touchCount,m_htf_lbs[k].isMitigated,m_htf_lbs[k].mitigationTime,now);
      PrintFormat("[IND MITIGATION SKIPPED] %s setup=%s source=%s IND=%s opposing_IND=%s mitigation=%s; entry-TF structural leg linked to opposing IND; permanent skip, no wait",
                  m_symbol,EnumToString(m_tradeTF),EnumToString(EntryFrame()),m_htf_lbs[k].id,opposingId,
                  TimeToString(m_htf_lbs[k].entryTriggerTime,TIME_DATE|TIME_SECONDS));
      return true;
     }

   bool SkipEntryTFIndStructureLink(int k,datetime now)
     {
      if(!m_htf_lbs[k].indEntry || m1LBContext==NULL) return false;
      string sourceId=""; datetime sourceTime=0;
      if(!m1LBContext.LinkedIndStructureMitigation(m_htf_lbs[k].isBullish,m_htf_lbs[k].entryTriggerTime,
            m_htf_lbs[k].indAvailable,m_htf_lbs[k].zoneLow,m_htf_lbs[k].zoneHigh,now,sourceId,sourceTime)) return false;
      m_htf_lbs[k].sourceActive=false;
      CTradeRejection::Retire(m_htf_lbs[k].touchCount,m_htf_lbs[k].isMitigated,m_htf_lbs[k].mitigationTime,now);
      Print(StringFormat("[IND STRUCTURE CHAIN SKIPPED] %s setup=%s source=%s IND=%s opposing_IND=%s source_mitigation=%s target_mitigation=%s; unbroken %s chain; permanent skip, no wait",
                  m_symbol,EnumToString(m_tradeTF),EnumToString(EntryFrame()),m_htf_lbs[k].id,sourceId,
                  TimeToString(sourceTime,TIME_DATE|TIME_SECONDS),TimeToString(m_htf_lbs[k].entryTriggerTime,TIME_DATE|TIME_SECONDS),
                  m_htf_lbs[k].isBullish ? "BR" : "BL"));
      return true;
     }

   bool SkipEntryTFIndFewStructures(int k,datetime now)
     {
      if(!m_htf_lbs[k].indEntry || m1LBContext==NULL) return false;
      string sourceId=""; datetime sourceTime=0; int matching=0;
      if(!m1LBContext.GoldIndTooFewStructures(m_htf_lbs[k].isBullish,m_htf_lbs[k].entryTriggerTime,
            m_htf_lbs[k].indAvailable,m_htf_lbs[k].zoneLow,m_htf_lbs[k].zoneHigh,now,sourceId,sourceTime,matching)) return false;
      m_htf_lbs[k].sourceActive=false;
      CTradeRejection::Retire(m_htf_lbs[k].touchCount,m_htf_lbs[k].isMitigated,m_htf_lbs[k].mitigationTime,now);
      Print(StringFormat("[IND FEWER THAN THREE STRUCTURES SKIPPED] %s IND=%s opposing_IND=%s source=%s target=%s matching=%d; permanent skip",
            m_symbol,m_htf_lbs[k].id,sourceId,TimeToString(sourceTime,TIME_DATE|TIME_SECONDS),
            TimeToString(m_htf_lbs[k].entryTriggerTime,TIME_DATE|TIME_SECONDS),matching));
      return true;
     }

   bool SkipEntryTFSweepLink(int k,datetime now)
     {
      if(!m_htf_lbs[k].indEntry || m1LBContext==NULL) return false;
      datetime sweepTime=0;
      if(!m1LBContext.LinkedSweepMitigation(m_htf_lbs[k].isBullish,m_htf_lbs[k].entryTriggerTime,
            m_htf_lbs[k].indAvailable,m_htf_lbs[k].zoneLow,m_htf_lbs[k].zoneHigh,now,sweepTime)) return false;
      m_htf_lbs[k].sourceActive=false;
      CTradeRejection::Retire(m_htf_lbs[k].touchCount,m_htf_lbs[k].isMitigated,m_htf_lbs[k].mitigationTime,now);
      PrintFormat("[IND SWEEP LINK SKIPPED] %s setup=%s source=%s IND=%s sweep=%s at=%s mitigation=%s; sweep-linked opposing structures into mitigation (up to 2 bracketed counter structures); permanent skip, no wait",
                  m_symbol,EnumToString(m_tradeTF),EnumToString(EntryFrame()),m_htf_lbs[k].id,
                  m_htf_lbs[k].isBullish ? "SSL-Swept" : "BSL-Swept",TimeToString(sweepTime,TIME_DATE|TIME_SECONDS),
                  TimeToString(m_htf_lbs[k].entryTriggerTime,TIME_DATE|TIME_SECONDS));
      return true;
     }

   void RegisterIndMitigations(datetime now)
     {
      for(int z=0;z<m_sim.indHtf.m_zones.Total();z++)
        {
         CInducementZone* src=(CInducementZone*)m_sim.indHtf.m_zones.At(z);
         if(src==NULL || !CGoldDeVanciEntry::MitigationReady(src.isInducement,src.structureRejected,
               src.isMitigated,src.qualifiedTime,src.mitigationTime,PeriodSeconds(m_tradeTF),now)) continue;
         string id="IND_ENTRY_"+src.id;
         if(FindCachedLB(id)>=0) continue;
         int k=ArraySize(m_htf_lbs); ArrayResize(m_htf_lbs,k+1); ZeroMemory(m_htf_lbs[k]);
         m_htf_lbs[k].indEntry=true;
         m_htf_lbs[k].id=id; m_htf_lbs[k].isBullish=src.isBullish;
         m_htf_lbs[k].triggerType=src.isBullish ? LB_TRIGGER_BL_IND : LB_TRIGGER_BR_IND;
         m_htf_lbs[k].zoneLow=src.zoneLow; m_htf_lbs[k].zoneHigh=src.zoneHigh;
         m_htf_lbs[k].createdTime=src.createdTime; m_htf_lbs[k].inducementOriginTime=src.createdTime;
         m_htf_lbs[k].indQualified=src.qualifiedTime;
         m_htf_lbs[k].confirmedTime=src.mitigationTime; m_htf_lbs[k].entryTriggerTime=src.mitigationTime;
         datetime armed=src.mitigationTime+PeriodSeconds(m_tradeTF);
         m_htf_lbs[k].indAvailable=armed;
         m_htf_lbs[k].sourceActive=true;
         m_htf_lbs[k].setupTouchTime=armed; m_htf_lbs[k].setupTouchSampleTime=armed;
         m_htf_lbs[k].m1TouchTime=armed;
         m_htf_lbs[k].rejectionTouchTime=armed; m_htf_lbs[k].rejectionHTFTouchTime=armed;
         CMarcoIndEntryFilter::Reset(m_htf_lbs[k].indWait);
         CMarcoOpposingLBEntryFilter::Reset(m_htf_lbs[k].opposingLBWait);
         m_htf_lbs[k].nomenclature=m_sim.msHtf.tf_str()+(src.isBullish ? "-BL-IND-MITIGATION" : "-BR-IND-MITIGATION");
         m_htf_lb_count++;
         string opposingId="";
         if(!m_activeIndEntryOverride && MitigatingLegFromOpposingInd(src,opposingId))
           {
            // Keep the consumed record so later pivots cannot re-arm this mitigation.
            m_htf_lbs[k].sourceActive=false;
            CTradeRejection::Retire(m_htf_lbs[k].touchCount,m_htf_lbs[k].isMitigated,
                                   m_htf_lbs[k].mitigationTime,armed);
            PrintFormat("[IND MITIGATION SKIPPED] %s setup=%s IND=%s opposing_IND=%s mitigation=%s; opposing IND mitigated since mitigation-time structure high/low; no wait",
                        m_symbol,EnumToString(m_tradeTF),src.id,opposingId,
                        TimeToString(src.mitigationTime,TIME_DATE|TIME_SECONDS));
            continue;
           }
         PrintFormat("[IND MITIGATION ARMED] %s setup=%s IND=%s origin=%s recognised=%s mitigation=%s available=%s; awaiting confirmed pivot beyond mitigated boundary",
               m_symbol,EnumToString(m_tradeTF),src.id,TimeToString(src.createdTime,TIME_DATE|TIME_SECONDS),
               TimeToString(src.qualifiedTime,TIME_DATE|TIME_SECONDS),TimeToString(src.mitigationTime,TIME_DATE|TIME_SECONDS),
               TimeToString(armed,TIME_DATE|TIME_SECONDS));
         PrintFormat("[IND MITIGATION BOUNDS] %s IND=%s low=%.8f high=%.8f",m_symbol,src.id,src.zoneLow,src.zoneHigh);
        }
     }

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
            if(m_activeIndEntryOverride && m_htf_lbs[k].indEntry) continue;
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
         if(m_activeIndEntryOverride && m_htf_lbs[k].indEntry) continue;
         if(CheckIndWaitBoundary(k,barTime+PeriodSeconds(EntryFrame()),low,high)) continue;
         if(m_entryTF == ENTRY_TF_LB) continue;
         if(m_htf_lbs[k].m1TouchTime == 0 || m_htf_lbs[k].m1ConfirmTime != 0 ||
            CTradeRejection::Used(m_htf_lbs[k].touchCount, m_htf_lbs[k].isMitigated))
            continue;
         datetime pivotTime = 0, confirmTime = 0;
         double pivotPrice = 0.0;
         GetM1EntryPivot(k, barTime + PeriodSeconds(EntryFrame()), pivotTime, pivotPrice, confirmTime);
        }
     }

   void              ArmM1Entry(int k, datetime sampleTime, double sampleLow, double sampleHigh)
     {
      // Mitigation registration supplies this clock, never a later LB/zone touch.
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
     { return m_htf_lbs[k].indAvailable-1; }

   bool SetupTouched(int k,datetime now)
     {
      return m_htf_lbs[k].indEntry && m_htf_lbs[k].setupTouchTime>0 && m_htf_lbs[k].setupTouchTime<=now &&
             !CTradeRejection::Used(m_htf_lbs[k].touchCount,m_htf_lbs[k].isMitigated) &&
             LastIndInStack(k,now);
     }

   void ObserveSetupTouch(int k,datetime sampleTime,double low,double high,datetime knownAt)
     {
      // Mitigation registration supplies this clock, never a later LB/zone touch.
     }

   void ObserveRejectionTouch(int k, datetime sampleBar, double low, double high, datetime knownAt, ENUM_TIMEFRAMES tf)
     {
      // Mitigation registration supplies this clock, never a later LB/zone touch.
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
      if(m_htf_lbs[k].indEntry) return true; // Gold IND entries never arm an opposing-structure wait.
      if(!EnsureMomentumContexts(now) || m1LBContext==NULL) return false;
      datetime touch=m_htf_lbs[k].setupTouchSampleTime;
      SMarcoOpposingEntryWait state=m_htf_lbs[k].opposingWait;
      state.entryFrame=(int)EntryFrame();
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
      if(m_htf_lbs[k].indEntry) return; // Mitigation linkage is decided once, without a wait.
      ObserveSetupTouch(k,sampleBar,low,high,now);
      if(!SetupTouched(k,now)) return;
      if(!m_applyEntryPolicyToPreventionExits || !m_htf_lbs[k].sourceActive ||
         CTradeRejection::Used(m_htf_lbs[k].touchCount,m_htf_lbs[k].isMitigated) ||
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
               now,EntryLow(k),EntryHigh(k),buffer,pending);
         m_htf_lbs[k].opposingWait=state;
        }
      // A reversal may close beyond the band after its swing formed inside it.
      // Retain this wait while the setup is valid; Resolve checks that exact swing.
      if(state.waiting) return; // Mitigation arms this check; no return into the former IND is required.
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
      if(!m_htf_lbs[k].indEntry) return;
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
      if(!SetupTouched(k,now)) return false;
      if(!m_applyEntryPolicyToPreventionExits || m1LBContext==NULL || zzEntry==NULL ||
         !m_htf_lbs[k].sourceActive || CTradeRejection::Used(m_htf_lbs[k].touchCount,m_htf_lbs[k].isMitigated)) return false;
      double buffer=m_slBufferPips*GetPipSize(m_symbol);
      if(!MomentumReady(m_htf_lbs[k].opposingWait,
            m_htf_lbs[k].isBullish,now,EntryLow(k),EntryHigh(k),buffer,event) ||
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
      if(m_htf_lbs[k].indEntry) return false; // Replaced by opposing IND mitigation linkage.
      if(!SetupTouched(k,now)) return false;
      if(m_applyEntryPolicyToPreventionExits && m_htf_lbs[k].opposingWait.required) return false;
      datetime touch = tf == EntryFrame() ? m_htf_lbs[k].rejectionTouchTime : m_htf_lbs[k].rejectionHTFTouchTime;
      if(zz == NULL)
        {
         if(diagnostics) Print("[CHOCH AUDIT] decision=ALLOW reason=MISSING_ZIGZAG_CONTEXT");
         return false;
        }
      if(!diagnostics && (touch == 0 ||
         CTradeRejection::Used(m_htf_lbs[k].touchCount, m_htf_lbs[k].isMitigated))) return false;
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
      if(m_htf_lbs[k].indEntry) return false; // Replaced by setup-TF mitigation linkage.
      if(m_applyEntryPolicyToPreventionExits && m_htf_lbs[k].opposingWait.required) return true;
      if(m_entryTF == ENTRY_TF_LB || m1LBContext == NULL || zzEntry == NULL ||
         m_htf_lbs[k].m1TouchTime == 0 || now < m_htf_lbs[k].m1TouchTime)
         return false;
      if(CTradeRejection::Used(m_htf_lbs[k].touchCount, m_htf_lbs[k].isMitigated))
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
      if(!SetupTouched(k,now)) return false;
      if(CTradeRejection::Used(m_htf_lbs[k].touchCount,m_htf_lbs[k].isMitigated)) return false;
      if(!CMarcoOpposingLBEntryFilter::Broken(m_htf_lbs[k].opposingLBWait,m_htf_lbs[k].isBullish,
                                       low,high,EntryLow(k),EntryHigh(k))) return false;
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
                   m_htf_lbs[k].isBullish,pivot,price,available,EntryLow(k),EntryHigh(k),now);
      return m_setupOpposingLBEntry.Ready(m_htf_lbs[k].opposingLBWait,m_htf_lbs[k].isBullish,
                   pivot,price,available,EntryLow(k),EntryHigh(k),now);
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
      if(CheckOpposingLBWaitBoundary(k,now,low,high)) return true;
      if(!SetupTouched(k,now)) return false;
      if(CTradeRejection::Used(m_htf_lbs[k].touchCount,m_htf_lbs[k].isMitigated)) return false;
      if(!CMarcoIndEntryFilter::Broken(m_htf_lbs[k].indWait,m_htf_lbs[k].isBullish,
                                       low,high,EntryLow(k),EntryHigh(k))) return false;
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
                   m_htf_lbs[k].isBullish,pivot,price,available,EntryLow(k),EntryHigh(k),now);
      return m_setupIndEntry.Ready(m_htf_lbs[k].indWait,m_htf_lbs[k].isBullish,
                   pivot,price,available,EntryLow(k),EntryHigh(k),now);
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
         if(m_pivotConfirmations[p].pivotTime!=pv.end.time || m_pivotConfirmations[p].price!=pv.end.price ||
            m_pivotConfirmations[p].isHigh!=pv.isHigh || !IndPivotReady(k,pv.end.time,pv.end.price,available,now) || !IndEntryReady(k,pv.end.time,pv.end.price,available,now)) continue;
         if(confirmed==0 || available<confirmed)
           { pivot=pv.end.time; price=pv.end.price; confirmed=available; }
        }
      return confirmed>0;
     }

   void DiscardPivotEntry(int k, datetime now, string reason)
     {
      // A broken candidate does not retire the IND. Its structure window owns
      // expiry; other unbroken confirmed pivots may still provide an entry.
      if(!m_htf_lbs[k].pivotWatch.invalid && m_htf_lbs[k].pivotWatch.confirmed>0)
         PrintFormat("[IND PIVOT DISCARDED] %s setup=%s IND=%s pivot=%s at=%s reason=%s; other pivots allowed until next structure",
                     m_symbol,EnumToString(m_tradeTF),m_htf_lbs[k].id,
                     TimeToString(m_htf_lbs[k].pivotWatch.pivot,TIME_DATE|TIME_SECONDS),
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
      if(CTradeRejection::Used(m_htf_lbs[k].touchCount,m_htf_lbs[k].isMitigated)) return true;
      bool bull=m_htf_lbs[k].isBullish;
      // A waiting edge entry never receives the SL buffer as extra LB validity.
      if(!m_htf_lbs[k].indEntry && CTradeRejection::BoundaryBroken(bull,low,high,m_htf_lbs[k].zoneLow,m_htf_lbs[k].zoneHigh,0))
        {
         DiscardPivotEntry(k,sampleTime,"SETUP_LB_MITIGATED");
         CTradeRejection::Retire(m_htf_lbs[k].touchCount,m_htf_lbs[k].isMitigated,m_htf_lbs[k].mitigationTime,sampleTime);
         PrintFormat("[PIVOT WAIT CANCELLED] %s setup=%s LB=%s: setup LB boundary broken at %s",
                     m_symbol,EnumToString(m_tradeTF),m_htf_lbs[k].id,TimeToString(sampleTime,TIME_DATE|TIME_SECONDS));
         return true;
        }
      if(m_htf_lbs[k].pivotWatch.confirmed>0 && sampleTime>=m_htf_lbs[k].pivotWatch.confirmed &&
         (bull ? low<m_htf_lbs[k].pivotWatch.price : high>m_htf_lbs[k].pivotWatch.price))
        {
         DiscardPivotEntry(k,sampleTime,"PIVOT_EXTREME_BROKEN");
         return CTradeRejection::Used(m_htf_lbs[k].touchCount,m_htf_lbs[k].isMitigated);
        }
      return false;
     }

   bool GetLatestEntryPivot(int k, datetime now, ZigZag* zz, bool m1,
                            datetime &pivot, double &price, datetime &confirmed)
     {
      if(!m_htf_lbs[k].indEntry) return false;
      if(!SetupTouched(k,now)) return false;
      pivot=0; price=0; confirmed=0;
      if(zz==NULL || CTradeRejection::Used(m_htf_lbs[k].touchCount,m_htf_lbs[k].isMitigated)) return false;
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
         if(m_htf_lbs[k].indAttemptPivot>0 && at!=m_htf_lbs[k].indAttemptPivot) continue;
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
      if(m_htf_lbs[k].indAttemptPivot==0 && previous.confirmed>0 && (latest<previous.pivot || known<previous.confirmed))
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
      if(!IndPivotReady(k,latest,current.end.price,known,now)) return false;
      if(!IndEntryReady(k,latest,current.end.price,known,now) || SkipIndPivot(k,latest,current.end.price,known)) return false;
      pivot=latest; price=current.end.price; confirmed=known;
      if(m1)
        {
         m_htf_lbs[k].m1PivotTime=pivot; m_htf_lbs[k].m1PivotPrice=price; m_htf_lbs[k].m1ConfirmTime=confirmed;
         if(!m_htf_lbs[k].opposingWait.required && BlockM1OpposingLeg(k,now)) return false;
        }
      return true;
     }

   bool              GetM1EntryPivot(int k, datetime now, datetime &pivotTime,
                                     double &pivotPrice, datetime &confirmTime)
     {
      if(!m_htf_lbs[k].indEntry) return false;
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
            if(pv.isHigh==m_htf_lbs[k].isBullish ||
               m_m1PivotConfirmations[p].pivotTime!=pv.end.time || m_m1PivotConfirmations[p].price!=pv.end.price ||
               m_m1PivotConfirmations[p].isHigh!=pv.isHigh || !IndPivotReady(k,pv.end.time,pv.end.price,available,now))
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
      return IndPivotReady(k,pivotTime,pivotPrice,confirmTime,now);
     }

   double            CalculateLotSize(bool isBull, double entryPrice, double slPrice,
                                      double bid, double ask, bool replacingOpposite=false)
     {
      if(!MathIsValidNumber(entryPrice) || !MathIsValidNumber(slPrice) ||
         !MathIsValidNumber(bid) || !MathIsValidNumber(ask) ||
         entryPrice<=0 || slPrice<=0 || bid<=0 || ask<=0 || ask<bid ||
         (isBull ? slPrice>=entryPrice : slPrice<=entryPrice)) return 0.0;
      // Each scenario owns its simulated account. Never consult real positions
      // or orders for historical risk/capacity; this simulator has no pending orders.
      double usedMargin=0.0, floatingProfit=0.0, directionalUsed=0.0, reversalProfit=0.0;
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
         if(replacingOpposite && (m_trades[t].direction==1)!=isBull)
           { reversalProfit+=profit; continue; }
         usedMargin+=margin; floatingProfit+=profit;
         if((m_trades[t].direction==1)==isBull) directionalUsed+=openLots;
        }
      double projectedBalance=m_currentBalance+reversalProfit;
      double equity=projectedBalance+floatingProfit;
      double freeMargin=equity-usedMargin;
      double riskCapital=CMarcoRiskCapital::Select(projectedBalance,equity,freeMargin,usedMargin);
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
         datetime entryBar=m_trades[t].goldEntryBar>0 ? m_trades[t].goldEntryBar : m_trades[t].openTime;
         if(!m_trades[t].isOpen || barTime<entryBar) continue;
         // Completed candles resolve actual stops and track peak executable reward.
         SMarcoTPPlan plan=m_trades[t].tpPlan;
         double offset=plan.direction==1 ? 0.0 : spread;
         double before=plan.realizedR, lastExit=0;
         double segmentOpen=barOpen, segmentHigh=barHigh, segmentLow=barLow;
         if(!minuteSlice && m_trades[t].edgeIntrabar && barTime==entryBar)
           {
            segmentOpen=m_trades[t].edgeBid;
            segmentHigh=m_trades[t].edgeHigh;
            segmentLow=m_trades[t].edgeLow;
           }
         CMarcoStagedTP::Bar(plan,closedAt,segmentOpen+offset,segmentHigh+offset,segmentLow+offset,barClose+offset,
                            false,0.0,false,0,lastExit);
         CGoldDeVanciExits::ObservePeak(plan,m_trades[t].goldFallback,
                                      (plan.direction==1 ? segmentHigh : segmentLow)+offset);
         // Book only this bar's realized share; the original risk never changes at BE.
         double profit=(plan.realizedR-before)*m_trades[t].riskAmount;
         m_currentBalance+=profit;
         m_trades[t].realizedProfit+=profit;
         m_trades[t].tpPlan=plan;
         m_trades[t].slPrice=CMarcoStagedTP::Stop(plan);
         if(plan.remaining<=1e-9)
           {
            m_trades[t].goldStopped=plan.direction*(lastExit-CMarcoStagedTP::Stop(plan))<=1e-9;
            m_trades[t].isOpen=false;
            m_trades[t].closeTime=closedAt;
            m_trades[t].closePrice=lastExit;
            m_trades[t].outcome=m_trades[t].realizedProfit>1e-8 ? "WIN" : (m_trades[t].realizedProfit < -1e-8 ? "LOSS" : "BE");
            if(m_trades[t].outcome=="WIN") m_wins++;
            else if(m_trades[t].outcome=="LOSS") m_losses++;
           }
        }
     }

   bool GoldFirstExecutionTick(datetime from,datetime through,datetime &at,double &bid,double &ask)
     {
      // CopyTicks is inclusive at from: a tick stamped exactly at the boundary
      // belongs to the new candle and is the first executable post-close quote.
      static string cachedSymbol="";
      static datetime cachedFrom=0,cachedThrough=0,cachedAt=0;
      static double cachedBid=0,cachedAsk=0;
      if(cachedSymbol==m_symbol && cachedFrom==from && cachedThrough==through)
        { at=cachedAt; bid=cachedBid; ask=cachedAsk; return true; }
      MqlTick ticks[];
      ulong first=(ulong)from*1000;
      if(through<=from || CopyTicks(m_symbol,ticks,COPY_TICKS_ALL,first,1)!=1 ||
         ticks[0].time_msc<(long)first || ticks[0].time_msc>=(long)through*1000 ||
         !MathIsValidNumber(ticks[0].bid) || !MathIsValidNumber(ticks[0].ask) ||
         ticks[0].bid<=0 || ticks[0].ask<ticks[0].bid)
        {
         PrintFormat("[GOLD TICK HISTORY REQUIRED] %s from=%s through=%s; cannot simulate the first post-close tick; no estimated fill substituted",
                     m_symbol,TimeToString(from,TIME_DATE|TIME_SECONDS),TimeToString(through,TIME_DATE|TIME_SECONDS));
         return false;
        }
      at=(datetime)(ticks[0].time_msc/1000); bid=ticks[0].bid; ask=ticks[0].ask;
      cachedSymbol=m_symbol; cachedFrom=from; cachedThrough=through; cachedAt=at; cachedBid=bid; cachedAsk=ask;
      return true;
     }

   void RememberGoldSweepRejection(SGoldSweepRepeat &state,const SGoldSweepSignal &signal,datetime now)
     {
      if(signal.time<=0 || signal.available<=0 || now<signal.available ||
         (signal.direction!=1 && signal.direction!=-1)) return;
      CGoldRepeatedSweep::Block(state,signal);
      for(int i=0;i<ArraySize(m_goldSweepRejections);i++)
         if(m_goldSweepRejections[i].signal.time==signal.time &&
            m_goldSweepRejections[i].signal.available==signal.available &&
            m_goldSweepRejections[i].signal.direction==signal.direction) return;
      int n=ArraySize(m_goldSweepRejections); ArrayResize(m_goldSweepRejections,n+1);
      m_goldSweepRejections[n].signal=signal; m_goldSweepRejections[n].rejectedAt=now;
     }

   void CopyGoldSweepRejections(SGoldSweepRepeat &state,datetime now)
     {
      for(int i=0;i<ArraySize(m_goldSweepRejections);i++)
        {
         SGoldSweepRejection item=m_goldSweepRejections[i];
         // A veto discovered on this close cannot rewrite an earlier sweep's
         // decision or retroactively arm another action on the same close.
         if(item.rejectedAt>=now || item.signal.available>=now ||
            item.signal.available<now-now%86400) continue;
         CGoldRepeatedSweep::Block(state,item.signal);
        }
     }

   void SyncGoldSweepRepeatBlocks(SGoldSweepRepeat &state,datetime now)
     {
      ZeroMemory(state.blockedBuy); ZeroMemory(state.blockedSell);
      CopyGoldSweepRejections(state,now);
      // All setup scenarios using this entry timeframe observe the same sweeps.
      // Share only rejection premises, never pending actions or guard settings.
      for(int i=0;i<ArraySize(s_replayOwners);i++)
        {
         CMarcoBacktestInstance *owner=s_replayOwners[i];
         if(CheckPointer(owner)==POINTER_INVALID || owner.m_symbol!=m_symbol ||
            owner.EntryFrame()!=EntryFrame()) continue;
         owner.CopyGoldSweepRejections(state,now);
        }
     }

   bool GoldSweepSequenceBlocked(const SGoldSweepSignal &signal,datetime now)
     {
      datetime linked=0;
      if(m1LBContext==NULL || !m1LBContext.GoldSweepCounterRun(signal,now,linked)) return false;
      PrintFormat("[GOLD SWEEP COUNTER RUN SKIPPED] %s source=%s sweep=%s opposing_sweep=%s; one preceding supporting structure after opposite run (up to 2 bracketed counter structures)",
                  m_symbol,EnumToString(EntryFrame()),TimeToString(signal.time,TIME_DATE|TIME_SECONDS),
                  TimeToString(linked,TIME_DATE|TIME_SECONDS));
      return true;
     }

   bool GoldBreakevenIndPresent(int t,datetime now,string &id)
     {
      bool buy=m_trades[t].direction==1;
      double entry=m_trades[t].openPrice;
      if(m1LBContext!=NULL && m1LBContext.GoldEntryEnclosedByActiveInd(buy,entry,now,id)) return true;
      if(m_sim==NULL) return false;
      if(CMarcoM1LBContext::EntryEnclosedByActiveInd(buy,entry,now,m_tradeTF,m_sim.goldGuardIndHtf,id)) return true;
      return m_sim.indHtf!=NULL && CMarcoM1LBContext::EntryEnclosedByActiveInd(buy,entry,now,m_tradeTF,m_sim.indHtf,id);
     }

   void GuardGoldBreakeven(int t,SMarcoTPPlan &plan,datetime knownAt,datetime filledAt,bool profitEvent=false)
     {
      // Preserve fills and sequence progression; only defer the stop transition.
      SMarcoTPPlan previous=m_trades[t].tpPlan;
      if(plan.remaining<=1e-9 || plan.direction*(CMarcoStagedTP::Stop(previous)-plan.entry)>=0 ||
         plan.direction*(CMarcoStagedTP::Stop(plan)-plan.entry)<0) return;
      bool awaitingProfit=m_trades[t].goldHalfStopAt>0 &&
                          (!profitEvent || knownAt<=m_trades[t].goldHalfStopAt);
      string id="";
      bool activeInd=GoldBreakevenIndPresent(t,knownAt,id);
      if(!activeInd && !awaitingProfit)
        {
         plan.extensionTime=filledAt; m_trades[t].goldBreakevenPending=false;
         m_trades[t].goldHalfStopAt=0; return;
        }
      plan.breakeven=previous.breakeven;
      plan.protectedSL=previous.protectedSL; plan.extensionTime=previous.extensionTime;
      // Do not draw a third-structure SL move which has not actually happened.
      plan.sequence.time[1]=previous.sequence.time[1];
      plan.sequence.price[1]=previous.sequence.price[1];
      if(!activeInd)
        {
         PrintFormat("[GOLD MIDPOINT STOP HELD] %s #%I64u at=%s; wait for a later opposite sweep or IND profit-taking event",
                     m_symbol,m_trades[t].ticket,TimeToString(filledAt,TIME_DATE|TIME_SECONDS));
         return;
        }
      m_trades[t].goldBreakevenPending=true;
      PrintFormat("[GOLD BREAKEVEN HELD] %s #%I64u entry=%.8f IND=%s at=%s; partial fills preserved, wait for mitigation",
                  m_symbol,m_trades[t].ticket,plan.entry,id,TimeToString(filledAt,TIME_DATE|TIME_SECONDS));
     }

   void ApplyGoldPendingBreakeven(datetime knownAt,datetime filledAt,double bid,double ask)
     {
      if(filledAt<knownAt) return;
      for(int t=0;t<ArraySize(m_trades);t++)
        {
         if(!m_trades[t].goldBreakevenPending) continue;
         if(!m_trades[t].isOpen) { m_trades[t].goldBreakevenPending=false; m_trades[t].goldHalfStopAt=0; continue; }
         SMarcoTPPlan plan=m_trades[t].tpPlan;
         if(plan.direction*(CMarcoStagedTP::Stop(plan)-plan.entry)>=0)
           { m_trades[t].goldBreakevenPending=false; m_trades[t].goldHalfStopAt=0; continue; }
         string id="";
         if(GoldBreakevenIndPresent(t,knownAt,id)) continue;
         double fill=plan.direction==1 ? bid : ask;
         double midpoint=(plan.initialSL+plan.entry)/2.0;
         double tick=SymbolInfoDouble(m_symbol,SYMBOL_TRADE_TICK_SIZE);
         if(!MathIsValidNumber(tick) || tick<=0) continue;
         midpoint=MathRound(midpoint/tick)*tick;
         double stop=CMarcoStagedTP::Stop(plan);
         double candidate=plan.direction*(midpoint-stop)>0 ? midpoint : stop;
         if(!MathIsValidNumber(fill) || fill<=0 || plan.direction*(fill-candidate)<=0) continue;
         // TightenStop clamps to entry, so retain the original risk and set the
         // loss-side protected stop directly. Never halve it again or loosen it.
         if(plan.direction*(candidate-stop)>0)
           { plan.protectedSL=candidate; plan.extensionTime=filledAt; }
         m_trades[t].tpPlan=plan; m_trades[t].slPrice=CMarcoStagedTP::Stop(plan);
         m_trades[t].goldBreakevenPending=false; m_trades[t].goldHalfStopAt=knownAt;
         PrintFormat("[GOLD MIDPOINT STOP APPLIED] %s #%I64u entry=%.8f stop=%.8f at=%s; await a later opposite sweep or IND profit-taking event for breakeven",
                     m_symbol,m_trades[t].ticket,plan.entry,CMarcoStagedTP::Stop(plan),TimeToString(filledAt,TIME_DATE|TIME_SECONDS));
        }
     }

   bool GoldConversionIndPresent(int t,datetime now,string &id)
     {
      bool buy=m_trades[t].direction==1;
      double entry=m_trades[t].openPrice,pivot=m_trades[t].goldSweepEntryPivot;
      if(m1LBContext!=NULL && m1LBContext.GoldConversionActiveInd(buy,entry,pivot,now,id)) return true;
      if(m_sim==NULL) return false;
      if(CMarcoM1LBContext::ConversionActiveInd(buy,entry,pivot,now,m_tradeTF,m_sim.goldGuardIndHtf,id)) return true;
      return m_sim.indHtf!=NULL && CMarcoM1LBContext::ConversionActiveInd(buy,entry,pivot,now,m_tradeTF,m_sim.indHtf,id);
     }

   void ApplyGoldSweepConversions(const SGoldSweepSignal &signal,datetime knownAt,datetime filledAt,double bid,double ask)
     {
      if(!m_enableSLSweptExits || m1LBContext==NULL || knownAt<=0 || filledAt<knownAt) return;
      datetime eventTime=0; int direction=0; double price=0;
      bool structure=m1LBContext.GoldStructureAtClose(knownAt,eventTime,direction,price);
      for(int t=0;t<ArraySize(m_trades);t++)
        {
         if(!m_trades[t].isOpen || m_trades[t].openTime>filledAt ||
            m_trades[t].goldSweepEntryTF!=(int)EntryFrame()) continue;
         if(m_trades[t].goldSweepRepeat.held) continue;
         SGoldSweepSignal observed=m_trades[t].goldSweepRepeat.result;
         bool released=m_trades[t].goldSweepRepeat.released;
         bool fresh=observed.time>0 && (observed.available==knownAt || released);
         bool delayed=m_trades[t].goldConversionAfter>0;
         SGoldSweepSignal converted=observed;
         if(delayed)
           {
            // Freeze the conversion decision. Its confirming candle cannot count
            // again; the next distinct BOS/CHoCH may be in either direction.
            if(knownAt<=m_trades[t].goldConversionAfter || !structure ||
               eventTime<=m_trades[t].goldConversionEvent) continue;
            converted=m_trades[t].goldConversionSignal;
           }
         else
           {
            if(!fresh ||
               !m1LBContext.GoldSweepReplaces(m_trades[t].goldSweepTime,m_trades[t].direction,observed)) continue;
            if(m_slsweptExitGuardrails && GoldSweepIndBlocked(observed,knownAt))
              { RememberGoldSweepRejection(m_trades[t].goldSweepRepeat,observed,knownAt); continue; }
            string id="";
            if(!released && !GoldConversionIndPresent(t,knownAt,id))
              {
               m_trades[t].goldConversionAfter=knownAt;
               m_trades[t].goldConversionEvent=structure ? eventTime : observed.time;
               m_trades[t].goldConversionSignal=observed;
               m_trades[t].goldSweepExit.active=false; m_trades[t].goldSweepExit.count=0;
               PrintFormat("[GOLD SOURCE CONVERSION WAIT] %s #%I64u source=%s known=%s entry=%.8f original_pivot=%.8f; no active matching IND below/above or enclosing either reference; wait for next BOS/CHoCH",
                           m_symbol,m_trades[t].ticket,EnumToString(EntryFrame()),TimeToString(knownAt,TIME_DATE|TIME_SECONDS),
                           m_trades[t].openPrice,m_trades[t].goldSweepEntryPivot);
               continue;
              }
           }
         SMarcoTPPlan plan=m_trades[t].tpPlan;
         double fill=plan.direction==1 ? bid : ask,before=plan.realizedR;
         CGoldDeVanciExits::Fill(plan,plan.remaining,fill,filledAt,false,5);
         double profit=(plan.realizedR-before)*m_trades[t].riskAmount;
         m_currentBalance+=profit; m_trades[t].realizedProfit+=profit; m_trades[t].tpPlan=plan;
         m_trades[t].isOpen=false; m_trades[t].closeTime=filledAt; m_trades[t].closePrice=fill;
         m_trades[t].goldSweepReplacement=converted; m_trades[t].goldSweepReplacementAttempted=true;
         m_trades[t].goldConversionAfter=0; m_trades[t].goldConversionEvent=0;
         CGoldDeVanciExits::DisableFallback(m_trades[t].goldFallback);
         m_trades[t].outcome=m_trades[t].realizedProfit>1e-8 ? "WIN" : (m_trades[t].realizedProfit < -1e-8 ? "LOSS" : "BE");
         if(m_trades[t].outcome=="WIN") m_wins++;
         else if(m_trades[t].outcome=="LOSS") m_losses++;
         PrintFormat("[GOLD SOURCE SWEEP CONVERTED] %s #%I64u source=%s original=%s opposite=%s fill=%s price=%.8f delayed=%s; replacement subject to entry guards",
                     m_symbol,m_trades[t].ticket,EnumToString(EntryFrame()),TimeToString(m_trades[t].goldSweepTime,TIME_DATE|TIME_SECONDS),
                     TimeToString(converted.time,TIME_DATE|TIME_SECONDS),TimeToString(filledAt,TIME_DATE|TIME_SECONDS),fill,delayed ? "yes" : "no");
        }
      SyncGlobalTrades();
     }

   void ApplyGoldSweepExits(datetime knownAt,datetime filledAt,double bid,double ask)
     {
      if(!m_enableSLSweptExits || m1LBContext==NULL || knownAt<=0) return;
      SGoldSweepSignal sweep; m1LBContext.GoldSweepAtClose(knownAt,sweep);
      for(int t=0;t<ArraySize(m_trades);t++)
        {
         if(!m_trades[t].isOpen || m_trades[t].openTime>=knownAt) continue;
         bool wasWaiting=m_trades[t].goldSweepRepeat.waiting;
         SyncGoldSweepRepeatBlocks(m_trades[t].goldSweepRepeat,knownAt);
         m1LBContext.ResolveGoldSweepRepeat(m_trades[t].goldSweepRepeat,knownAt);
         if(m_trades[t].goldSweepRepeat.held)
           {
            m_trades[t].goldSweepExit.active=false; m_trades[t].goldSweepExit.count=0;
            if(m_slsweptExitGuardrails && GoldSweepIndBlocked(m_trades[t].goldSweepRepeat.pending,knownAt))
              {
               RememberGoldSweepRejection(m_trades[t].goldSweepRepeat,m_trades[t].goldSweepRepeat.pending,knownAt);
               m_trades[t].goldSweepRepeat.waiting=false;
               continue; // A guard veto retires the pending exit; never revive it.
              }
            if(!wasWaiting)
               PrintFormat("[GOLD REPEATED SWEEP EXIT WAIT] %s #%I64u sweep=%s; previous entry/exit blocked, fewer than 3 matching structures; await next structure",
                           m_symbol,m_trades[t].ticket,TimeToString(m_trades[t].goldSweepRepeat.pending.time,TIME_DATE|TIME_SECONDS));
           }
        }
      ApplyGoldSweepConversions(sweep,knownAt,filledAt,bid,ask);
      datetime eventTime=0; int direction=0; double structureClose=0;
      if(!m1LBContext.GoldStructureAtClose(knownAt,eventTime,direction,structureClose)) return;
      for(int t=0;t<ArraySize(m_trades);t++)
        {
         if(!m_trades[t].isOpen || m_trades[t].goldConversionAfter>0 || m_trades[t].goldSweepRepeat.held) continue;
         bool released=m_trades[t].goldSweepRepeat.released;
         SGoldSweepSignal eligible=m_trades[t].goldSweepRepeat.result;
         SGoldSweepSignal guarded=eligible;
         if((guarded.available!=knownAt && !released) || guarded.direction!=-m_trades[t].direction)
           {
            ZeroMemory(guarded);
            if(m_trades[t].goldSweepExit.active)
              {
               guarded.time=m_trades[t].goldSweepExit.sweepTime;
               guarded.available=m_trades[t].goldSweepExit.available;
               guarded.direction=m_trades[t].goldSweepExit.direction;
               guarded.legStart=m_trades[t].goldSweepExit.legStart;
              }
           }
         if(m_slsweptExitGuardrails && guarded.time>0 && GoldSweepIndBlocked(guarded,knownAt))
           {
            RememberGoldSweepRejection(m_trades[t].goldSweepRepeat,guarded,knownAt);
            m_trades[t].goldSweepExit.available=guarded.available;
            m_trades[t].goldSweepExit.active=false; m_trades[t].goldSweepExit.count=0;
            continue; // Cancel this sweep exit permanently; actual SL stays active.
           }
         SMarcoTPPlan plan=m_trades[t].tpPlan;
         double fill=plan.direction==1 ? bid : ask;
         double close=structureClose+(plan.direction==1 ? 0.0 : ask-bid);
         double before=plan.realizedR;
         // The extra wait is already satisfied. Do not add another confirmation
         // on release; keep the original sweep identity for guards and payment.
         if(released) { eligible.available=knownAt; eligible.singleStructure=true; }
         if(!CGoldDeVanciExits::SweepExit(plan,m_trades[t].goldSweepExit,m_trades[t].openTime,
                  eligible,eventTime,direction,knownAt,filledAt,close,fill,m_trades[t].lots,
                  SymbolInfoDouble(m_symbol,SYMBOL_VOLUME_STEP),SymbolInfoDouble(m_symbol,SYMBOL_VOLUME_MIN)))
           {
            SGoldSweepExit failed=m_trades[t].goldSweepExit;
            if(!failed.active && failed.count>=(failed.singleStructure ? 1 : 2) &&
               failed.sweepTime>failed.paidSweep && guarded.time==failed.sweepTime)
               RememberGoldSweepRejection(m_trades[t].goldSweepRepeat,guarded,knownAt);
            continue;
           }
         GuardGoldBreakeven(t,plan,knownAt,filledAt,true);
         double profit=(plan.realizedR-before)*m_trades[t].riskAmount;
         m_currentBalance+=profit; m_trades[t].realizedProfit+=profit; m_trades[t].tpPlan=plan;
         CGoldDeVanciExits::DisableFallback(m_trades[t].goldFallback);
         if(plan.remaining<=1e-9)
           {
            m_trades[t].isOpen=false; m_trades[t].closeTime=filledAt; m_trades[t].closePrice=fill;
            m_trades[t].outcome=m_trades[t].realizedProfit>1e-8 ? "WIN" : (m_trades[t].realizedProfit < -1e-8 ? "LOSS" : "BE");
            if(m_trades[t].outcome=="WIN") m_wins++;
            else if(m_trades[t].outcome=="LOSS") m_losses++;
           }
         Print(StringFormat("[GOLD SWEEP CONFIRMED EXIT] %s #%I64u source=%s signal=%s fill=%s price=%.8f remaining=%.8f stop=%.8f structures=%d",
                     m_symbol,m_trades[t].ticket,EnumToString(EntryFrame()),TimeToString(knownAt,TIME_DATE|TIME_SECONDS),
                     TimeToString(filledAt,TIME_DATE|TIME_SECONDS),fill,plan.remaining,CMarcoStagedTP::Stop(plan),m_trades[t].goldSweepExit.count));
        }
     }

   bool GoldSweepEntryOwner()
     {
      // Each selected entry-TF sweep creates at most one trade, even when many
      // setup-TF scenarios observe the same signal in the chronological batch.
      for(int i=0;i<ArraySize(s_replayOwners);i++)
        {
         CMarcoBacktestInstance *owner=s_replayOwners[i];
         if(CheckPointer(owner)!=POINTER_INVALID && owner.m_enableSLSweptEntries && !owner.m_simFailed && owner.m_symbol==m_symbol &&
            owner.EntryFrame()==EntryFrame() && (int)owner.m_tradeTF<(int)m_tradeTF) return false;
        }
      return true;
     }

   bool GoldSweepIndBlocked(const SGoldSweepSignal &signal,datetime now)
     {
      string opposingId="";
      bool blocked=m1LBContext!=NULL && m1LBContext.GoldSweepOpposingInd(signal,now,opposingId);
      ENUM_TIMEFRAMES source=EntryFrame();
      // The setup and entry contexts can retain different source-zone sets
      // even at equal TFs; check both independent guard histories.
      if(!blocked && m_sim!=NULL)
        {
         blocked=CMarcoM1LBContext::SweepOpposingInd(signal,now,m_tradeTF,m_htfRejection,m_sim.goldGuardIndHtf,
                    m_sim.goldAnchorBar,m_sim.goldAnchorLow,m_sim.goldAnchorHigh,opposingId);
         if(!blocked && m_sim.indHtf!=NULL)
            blocked=CMarcoM1LBContext::SweepOpposingInd(signal,now,m_tradeTF,m_htfRejection,m_sim.indHtf,
                       m_sim.goldAnchorBar,m_sim.goldAnchorLow,m_sim.goldAnchorHigh,opposingId,m_guardIndMinTouches);
         source=m_tradeTF;
        }
      if(blocked) PrintFormat("[GOLD SWEEP IND LINK SKIPPED] %s source=%s sweep=%s opposite_IND=%s; no sweep entry/exit wait",
                            m_symbol,EnumToString(source),TimeToString(signal.time,TIME_DATE|TIME_SECONDS),opposingId);
      return blocked;
     }

   bool GoldSweepNearIndBlocked(const SGoldSweepSignal &signal,datetime now)
     {
      double pip=GetPipSize(m_symbol),distance=0;
      if(pip<=0 || !MathIsValidNumber(signal.sweepPrice) || signal.sweepPrice<=0 ||
         !CMarcoSLBuffer::Distance(m_slBufferPips,pip,signal.sweepPrice,distance))
        { Print("[GOLD SWEEP ENTRY PREVENTED] Invalid sweep level or IND proximity buffer."); return true; }
      string indId="";
      bool blocked=m1LBContext!=NULL && m1LBContext.GoldSweepNearInd(signal,now,distance,indId);
      ENUM_TIMEFRAMES source=EntryFrame();
      if(!blocked && m_sim!=NULL)
        {
         blocked=CMarcoM1LBContext::SweepNearSameInd(signal,now,m_tradeTF,m_sim.goldGuardIndHtf,distance,indId);
         source=m_tradeTF;
        }
      if(blocked) PrintFormat("[GOLD SWEEP IND PROXIMITY SKIPPED] %s source=%s sweep=%s level=%.8f buffer=%.8f IND=%s",
                             m_symbol,EnumToString(source),TimeToString(signal.time,TIME_DATE|TIME_SECONDS),signal.sweepPrice,distance,indId);
      return blocked;
     }

   bool GoldSweepPivotIndBlocked(const SGoldSweepSignal &signal,datetime now,double spread)
     {
      // False selects an immediate-entry veto; true retains two-structure confirmation.
      // This mode rule also applies when optional entry guardrails are disabled.
      if(m_slsweptActiveIndConfirmation) return false;
      double distance=0;
      if(!MathIsValidNumber(signal.pivotPrice) || signal.pivotPrice<=0 ||
         !MathIsValidNumber(spread) || spread<0 ||
         !CMarcoSLBuffer::Distance(m_slBufferPips,GetPipSize(m_symbol),signal.pivotPrice,distance)) return true;
      // Entry vicinity only: two SL buffers plus one spread; actual SL is unchanged.
      distance=2.0*distance+spread;
      SGoldSweepSignal pivot=signal; pivot.sweepPrice=signal.pivotPrice;
      string id=""; bool blocked=false; ENUM_TIMEFRAMES source=EntryFrame();
      // Inclusive interval overlap catches a zone partly or wholly within the
      // outward buffer: [high, high+distance] for SELL, [low-distance, low] for BUY.
      if(m1LBContext!=NULL)
         blocked=m1LBContext.GoldSweepNearInd(pivot,now,distance,id,true);
      if(!blocked && m_sim!=NULL)
        {
         source=m_tradeTF;
         blocked=CMarcoM1LBContext::SweepNearSameInd(pivot,now,m_tradeTF,m_sim.goldGuardIndHtf,distance,id);
         if(!blocked && m_sim.indHtf!=NULL)
            blocked=CMarcoM1LBContext::SweepNearSameInd(pivot,now,m_tradeTF,m_sim.indHtf,distance,id);
        }
      if(blocked)
         PrintFormat("[GOLD SWEEP PROTECTED PIVOT IND SKIPPED] %s source=%s sweep=%s protected=%.8f two_buffers_plus_spread=%.8f IND=%s; immediate mode, no wait",
                     m_symbol,EnumToString(source),TimeToString(signal.time,TIME_DATE|TIME_SECONDS),signal.pivotPrice,distance,id);
      return blocked;
     }

   int GoldActiveIndGate(bool buy,double entry,datetime now,bool audit=false)
     {
      if(!m_activeIndEntryOverride && !m_activeIndBlockade) return 0;
      string blocked="",favoured="";
      if(m1LBContext!=NULL) m1LBContext.GoldActiveIndDirections(buy,entry,now,blocked,favoured);
      if(m_sim!=NULL)
        {
         CMarcoM1LBContext::ActiveIndDirections(buy,entry,now,m_tradeTF,m_sim.goldGuardIndHtf,blocked,favoured);
         if(m_sim.indHtf!=NULL)
            CMarcoM1LBContext::ActiveIndDirections(buy,entry,now,m_tradeTF,m_sim.indHtf,blocked,favoured);
        }
      // Each switch controls only its own action. Enabled blockade wins a conflict.
      int result=(m_activeIndBlockade && blocked!="") ? -1 :
                 ((m_activeIndEntryOverride && favoured!="") ? 1 : 0);
      if(audit && result!=0)
         PrintFormat("[GOLD ACTIVE IND DIRECTION] %s %s entry=%.8f at=%s decision=%s IND=%s; no vicinity limit",
                     m_symbol,buy ? "BUY" : "SELL",entry,TimeToString(now,TIME_DATE|TIME_SECONDS),
                     result<0 ? "BLOCK_FRESH_SIGNAL_ONLY" : "OVERRIDE_STRATEGY_BLOCKERS",result<0 ? blocked : favoured);
      return result;
     }

   // Preview a real IND pivot-edge fill before strategy vetoes can consume it.
   // The mitigation signal, confirmed pivot and executable edge are still required.
   // Returns -1 blocked, 0 neutral/off, 1 override, 2 no executable candidate yet.
   int GoldDirectionalIndCandidate(int k,int bar,double bid,double ask,
                                    datetime &pivot,double &price,datetime &confirmed,
                                    double &fillBid,double &fillAsk,bool &intrabar,double &afterHigh,double &afterLow)
     {
      if(!m_activeIndEntryOverride && !m_activeIndBlockade) return 0;
      datetime now=m_sim.run_time[bar]; bool buy=m_htf_lbs[k].isBullish;
      bool useEntry=m_entryTF!=ENTRY_TF_LB;
      ZigZag* zz=useEntry ? zzEntry : m_sim.zzHtf;
      datetime attempts[];
      IndPivotAttempts(k,now,zz,useEntry,attempts);
      int count=useEntry ? ArraySize(m_m1PivotConfirmations) : ArraySize(m_pivotConfirmations);
      bool hasCandidate=false;
      for(int a=0;a<ArraySize(attempts);a++)
         for(int p=0;p<count;p++)
           {
            SBacktestPivotConfirmation record;
            if(useEntry) record=m_m1PivotConfirmations[p]; else record=m_pivotConfirmations[p];
            if(record.pivotTime!=attempts[a] || record.isHigh==buy) continue;
            SMarcoPivotEntry edge; ZeroMemory(edge);
            if(!CMarcoPivotEntry::Prepare(edge,m_symbol,EntryFrame(),buy,record.pivotTime,record.availableTime,now)) continue;
            if(CMarcoPivotEntry::Enabled()) edge.nextOpen=false;
            else if(now!=record.availableTime) continue;
            fillBid=bid; fillAsk=ask; intrabar=false;
            afterHigh=m_sim.run_high[bar]; afterLow=m_sim.run_low[bar];
            if(CMarcoPivotEntry::Enabled())
              {
               if(!CMarcoPivotEntry::Bar(edge,buy,m_sim.run_open[bar],m_sim.run_high[bar],m_sim.run_low[bar],
                                        m_sim.run_close[bar],fillBid,intrabar,afterHigh,afterLow)) continue;
               if(intrabar && now+PeriodSeconds(ExecutionTF())>m_sim.endTime) continue;
               double beforeLow=(buy && m_sim.run_close[bar]>=m_sim.run_open[bar]) ? m_sim.run_low[bar] : m_sim.run_open[bar];
               double beforeHigh=(!buy && m_sim.run_close[bar]<m_sim.run_open[bar]) ? m_sim.run_high[bar] : m_sim.run_open[bar];
               if(intrabar && (buy ? beforeLow<record.price : beforeHigh>record.price)) continue;
               fillAsk=fillBid+m_sim.spreadVal;
              }
            hasCandidate=true;
            int decision=GoldActiveIndGate(buy,buy ? fillAsk : fillBid,now,true);
            if(decision==0) continue;
            pivot=record.pivotTime; price=record.price; confirmed=record.availableTime;
            if(decision<0)
              {
               m_htf_lbs[k].sourceActive=false;
               CTradeRejection::Retire(m_htf_lbs[k].touchCount,m_htf_lbs[k].isMitigated,m_htf_lbs[k].mitigationTime,now);
              }
            return decision;
           }
      return hasCandidate ? 0 : 2; // No executable candidate yet: do not consume it through strategy vetoes.
     }

   bool GoldDeferredMitigationBlock(int k,datetime now)
     {
      if(!m_activeIndEntryOverride) return false;
      for(int z=0;z<m_sim.indHtf.m_zones.Total();z++)
        {
         CInducementZone* src=(CInducementZone*)m_sim.indHtf.m_zones.At(z);
         if(src==NULL || "IND_ENTRY_"+src.id!=m_htf_lbs[k].id) continue;
         string opposing="";
         if(!MitigatingLegFromOpposingInd(src,opposing)) return false;
         CTradeRejection::Retire(m_htf_lbs[k].touchCount,m_htf_lbs[k].isMitigated,m_htf_lbs[k].mitigationTime,now);
         return true;
        }
      return false;
     }

   bool GoldSweepEntryFilters(const SGoldSweepSignal &signal,datetime now,double entry,double spread)
     {
      if(!m_slsweptEntryGuardrails) return true;
      bool buy=signal.direction==1;
      string id="";
      SMarcoIndWait indWait; CMarcoIndEntryFilter::Reset(indWait);
      SMarcoOpposingLBWait lbWait; CMarcoOpposingLBEntryFilter::Reset(lbWait);
      // An immediate signal which fails a prevention rule is skipped, not
      // turned into a delayed IND/pivot entry. Both existing streams are checked.
      if(m_setupIndEntry.SkipPivot(indWait,buy,signal.pivotTime,signal.pivotPrice,signal.available,id,EntryFrame(),spread))
        {
         PrintFormat("[GOLD SWEEP FILTER BLOCK] %s source=%s reason=IND_PIVOT zone=%s sweep=%s known=%s entry=%.8f protected=%.8f",
                     m_symbol,EnumToString(m_tradeTF),id,TimeToString(signal.time,TIME_DATE|TIME_SECONDS),
                     TimeToString(now,TIME_DATE|TIME_SECONDS),entry,signal.pivotPrice);
         return false;
        }
      if(m_setupIndEntry.SkipPrice(indWait,buy,signal.pivotTime,signal.available,now,entry,id,spread))
        {
         PrintFormat("[GOLD SWEEP FILTER BLOCK] %s source=%s reason=IND_PRICE zone=%s sweep=%s known=%s entry=%.8f protected=%.8f",
                     m_symbol,EnumToString(m_tradeTF),id,TimeToString(signal.time,TIME_DATE|TIME_SECONDS),
                     TimeToString(now,TIME_DATE|TIME_SECONDS),entry,signal.pivotPrice);
         return false;
        }
      if(m_setupOpposingLBEntry.SkipPivot(lbWait,buy,signal.pivotTime,signal.pivotPrice,signal.available,id,EntryFrame(),spread))
        {
         PrintFormat("[GOLD SWEEP FILTER BLOCK] %s source=%s reason=OPPOSING_LB_PIVOT zone=%s sweep=%s known=%s entry=%.8f protected=%.8f",
                     m_symbol,EnumToString(m_tradeTF),id,TimeToString(signal.time,TIME_DATE|TIME_SECONDS),
                     TimeToString(now,TIME_DATE|TIME_SECONDS),entry,signal.pivotPrice);
         return false;
        }
      if(m_setupOpposingLBEntry.SkipPrice(lbWait,buy,signal.pivotTime,signal.available,now,entry,id,spread))
        {
         PrintFormat("[GOLD SWEEP FILTER BLOCK] %s source=%s reason=OPPOSING_LB_PRICE zone=%s sweep=%s known=%s entry=%.8f protected=%.8f",
                     m_symbol,EnumToString(m_tradeTF),id,TimeToString(signal.time,TIME_DATE|TIME_SECONDS),
                     TimeToString(now,TIME_DATE|TIME_SECONDS),entry,signal.pivotPrice);
         return false;
        }
      if(EntryFrame()!=m_tradeTF && m1LBContext!=NULL && m1LBContext.indEntry.SkipPivot(indWait,buy,signal.pivotTime,signal.pivotPrice,signal.available,id,EntryFrame(),spread))
        {
         PrintFormat("[GOLD SWEEP FILTER BLOCK] %s source=%s reason=IND_PIVOT zone=%s sweep=%s known=%s entry=%.8f protected=%.8f",
                     m_symbol,EnumToString(EntryFrame()),id,TimeToString(signal.time,TIME_DATE|TIME_SECONDS),
                     TimeToString(now,TIME_DATE|TIME_SECONDS),entry,signal.pivotPrice);
         return false;
        }
      if(EntryFrame()!=m_tradeTF && m1LBContext!=NULL && m1LBContext.indEntry.SkipPrice(indWait,buy,signal.pivotTime,signal.available,now,entry,id,spread))
        {
         PrintFormat("[GOLD SWEEP FILTER BLOCK] %s source=%s reason=IND_PRICE zone=%s sweep=%s known=%s entry=%.8f protected=%.8f",
                     m_symbol,EnumToString(EntryFrame()),id,TimeToString(signal.time,TIME_DATE|TIME_SECONDS),
                     TimeToString(now,TIME_DATE|TIME_SECONDS),entry,signal.pivotPrice);
         return false;
        }
      if(EntryFrame()!=m_tradeTF && m1LBContext!=NULL && m1LBContext.opposingLBEntry.SkipPivot(lbWait,buy,signal.pivotTime,signal.pivotPrice,signal.available,id,EntryFrame(),spread))
        {
         PrintFormat("[GOLD SWEEP FILTER BLOCK] %s source=%s reason=OPPOSING_LB_PIVOT zone=%s sweep=%s known=%s entry=%.8f protected=%.8f",
                     m_symbol,EnumToString(EntryFrame()),id,TimeToString(signal.time,TIME_DATE|TIME_SECONDS),
                     TimeToString(now,TIME_DATE|TIME_SECONDS),entry,signal.pivotPrice);
         return false;
        }
      if(EntryFrame()!=m_tradeTF && m1LBContext!=NULL && m1LBContext.opposingLBEntry.SkipPrice(lbWait,buy,signal.pivotTime,signal.available,now,entry,id,spread))
        {
         PrintFormat("[GOLD SWEEP FILTER BLOCK] %s source=%s reason=OPPOSING_LB_PRICE zone=%s sweep=%s known=%s entry=%.8f protected=%.8f",
                     m_symbol,EnumToString(EntryFrame()),id,TimeToString(signal.time,TIME_DATE|TIME_SECONDS),
                     TimeToString(now,TIME_DATE|TIME_SECONDS),entry,signal.pivotPrice);
         return false;
        }
      return true;
     }

   bool GoldSweepNeedsConfirmation(const SGoldSweepSignal &signal,datetime now)
     {
      if(!m_slsweptActiveIndConfirmation) return false;
      if(m1LBContext!=NULL && m1LBContext.GoldSweepBeyondActiveInd(signal,now)) return true;
      return m_sim!=NULL && m_sim.indHtf!=NULL &&
             CMarcoM1LBContext::SweepBeyondActiveInd(signal,now,m_tradeTF,m_sim.indHtf);
     }

   void DispatchGoldSweepEntry(const SGoldSweepSignal &signal,datetime knownAt,datetime filledAt,
                              datetime entryBar,double bid,double ask)
     {
      int gate=GoldActiveIndGate(signal.direction==1,signal.direction==1 ? ask : bid,knownAt);
      if(gate<0 || (gate==0 && m_slsweptEntryGuardrails &&
         (GoldSweepSequenceBlocked(signal,knownAt) || GoldSweepIndBlocked(signal,knownAt) || GoldSweepNearIndBlocked(signal,knownAt))))
        { RememberGoldSweepRejection(m_goldSweepEntryRepeat,signal,knownAt); return; }
      int before=ArraySize(m_trades);
      OpenGoldSweepEntry(signal,knownAt,filledAt,entryBar,bid,ask);
      // Include pivot/price filters, valid SL, RR, risk, volume and execution vetoes.
      if(ArraySize(m_trades)==before) RememberGoldSweepRejection(m_goldSweepEntryRepeat,signal,knownAt);
     }

   void TryGoldSweepEntry(datetime knownAt,datetime filledAt,datetime entryBar,double bid,double ask)
     {
      if(!m_enableSLSweptEntries || m1LBContext==NULL || !GoldSweepEntryOwner()) return;
      SyncGoldSweepRepeatBlocks(m_goldSweepEntryRepeat,knownAt);
      m1LBContext.ResolveGoldSweepRepeat(m_goldSweepEntryRepeat,knownAt,m_sweepAlternatingPatternWait);
      if(m_goldSweepEntryRepeat.held)
        {
         SGoldSweepSignal pending=m_goldSweepEntryRepeat.pending;
         int gate=GoldActiveIndGate(pending.direction==1,pending.direction==1 ? ask : bid,knownAt);
         if(gate<0 || (gate==0 && m_slsweptEntryGuardrails &&
            (GoldSweepSequenceBlocked(pending,knownAt) || GoldSweepIndBlocked(pending,knownAt) || GoldSweepNearIndBlocked(pending,knownAt))))
           {
            RememberGoldSweepRejection(m_goldSweepEntryRepeat,pending,knownAt);
            m_goldSweepEntryRepeat.waiting=false;
            m_goldSweepEntrySeen=knownAt; return; // Fresh signals only after mitigation.
           }
         if(knownAt>m_goldSweepEntrySeen && m_goldSweepEntryRepeat.pending.available==knownAt)
            PrintFormat("[GOLD REPEATED SWEEP ENTRY WAIT] %s sweep=%s protected=%.8f; repeated blocked sweep or enabled alternating pattern; await next structure",
                        m_symbol,TimeToString(m_goldSweepEntryRepeat.pending.time,TIME_DATE|TIME_SECONDS),m_goldSweepEntryRepeat.pending.pivotPrice);
         m_goldSweepEntrySeen=knownAt; return;
        }
      SGoldSweepSignal signal=m_goldSweepEntryRepeat.result;
      if(knownAt>m_goldSweepEntrySeen && signal.time>0 &&
         (signal.available==knownAt || m_goldSweepEntryRepeat.released))
        {
         m_goldSweepEntrySeen=knownAt; // Discover each closed-candle signal once.
         int gate=GoldActiveIndGate(signal.direction==1,signal.direction==1 ? ask : bid,knownAt,true);
         bool blocked=gate<0 || (gate==0 && m_slsweptEntryGuardrails &&
                      (GoldSweepSequenceBlocked(signal,knownAt) || GoldSweepIndBlocked(signal,knownAt) || GoldSweepNearIndBlocked(signal,knownAt)));
         if(blocked) RememberGoldSweepRejection(m_goldSweepEntryRepeat,signal,knownAt);
         if(!blocked && !m_goldSweepEntryRepeat.released && gate==0 && GoldSweepNeedsConfirmation(signal,knownAt))
           {
            int n=ArraySize(m_goldSweepConfirmations); ArrayResize(m_goldSweepConfirmations,n+1);
            ZeroMemory(m_goldSweepConfirmations[n]);
            m_goldSweepConfirmations[n].signal=signal;
            m_goldSweepConfirmations[n].active=true;
           }
         else if(!blocked)
           {
            if(m_goldSweepEntryRepeat.released)
               PrintFormat("[GOLD REPEATED SWEEP ENTRY RELEASED] %s sweep=%s side=%s at=%s protected=%.8f; next-structure confirmation, normal entry guards apply",
                           m_symbol,TimeToString(signal.time,TIME_DATE|TIME_SECONDS),signal.direction==1 ? "BUY" : "SELL",TimeToString(knownAt,TIME_DATE|TIME_SECONDS),signal.pivotPrice);
            DispatchGoldSweepEntry(signal,knownAt,filledAt,entryBar,bid,ask);
           }
        }
      datetime eventTime=0; int direction=0; double structureClose=0;
      m1LBContext.GoldStructureAtClose(knownAt,eventTime,direction,structureClose);
      for(int n=0;n<ArraySize(m_goldSweepConfirmations);n++)
        {
         if(!m_goldSweepConfirmations[n].active) continue;
         SGoldSweepSignal pending=m_goldSweepConfirmations[n].signal;
         int gate=GoldActiveIndGate(pending.direction==1,pending.direction==1 ? ask : bid,knownAt);
         if(gate<0 || (gate==0 && m_slsweptEntryGuardrails &&
            (GoldSweepSequenceBlocked(pending,knownAt) || GoldSweepIndBlocked(pending,knownAt) || GoldSweepNearIndBlocked(pending,knownAt))))
           { RememberGoldSweepRejection(m_goldSweepEntryRepeat,pending,knownAt); m_goldSweepConfirmations[n].active=false; continue; }
         if(pending.time<knownAt-knownAt%86400 || !m1LBContext.GoldSweepStillValid(pending,knownAt))
           { m_goldSweepConfirmations[n].active=false; continue; }
         if(gate>0)
           { m_goldSweepConfirmations[n].active=false; DispatchGoldSweepEntry(pending,knownAt,filledAt,entryBar,bid,ask); continue; }
         if(eventTime<=pending.time || eventTime<=m_goldSweepConfirmations[n].seenEvent ||
            eventTime>=knownAt || knownAt<pending.available || (direction!=1 && direction!=-1)) continue;
         m_goldSweepConfirmations[n].seenEvent=eventTime;
         if(direction!=pending.direction)
           { m_goldSweepConfirmations[n].active=false; continue; }
         // The closed structure which first prints the sweep counts as one.
         if(++m_goldSweepConfirmations[n].count<(pending.singleStructure ? 1 : 2)) continue;
         m_goldSweepConfirmations[n].active=false; // No retry after rejected execution.
         PrintFormat("[GOLD SWEEP ACTIVE IND CONFIRMED] %s sweep=%s structure=%s count=%d; original protected pivot retained",
                     m_symbol,TimeToString(pending.time,TIME_DATE|TIME_SECONDS),TimeToString(eventTime,TIME_DATE|TIME_SECONDS),m_goldSweepConfirmations[n].count);
         DispatchGoldSweepEntry(pending,knownAt,filledAt,entryBar,bid,ask);
        }
      int retained=0;
      for(int n=0;n<ArraySize(m_goldSweepConfirmations);n++)
         if(m_goldSweepConfirmations[n].active) m_goldSweepConfirmations[retained++]=m_goldSweepConfirmations[n];
      ArrayResize(m_goldSweepConfirmations,retained);

     }

   void OpenGoldSweepEntry(const SGoldSweepSignal &signal,datetime knownAt,datetime filledAt,
                           datetime entryBar,double bid,double ask)
     {
      int gate=GoldActiveIndGate(signal.direction==1,signal.direction==1 ? ask : bid,knownAt);
      if(gate<0 || !m_enableSLSweptEntries ||
         (gate==0 && m_slsweptEntryGuardrails && (GoldSweepSequenceBlocked(signal,knownAt) || GoldSweepIndBlocked(signal,knownAt) || GoldSweepNearIndBlocked(signal,knownAt)))) return;
      datetime dayStart=knownAt-knownAt%86400;
      if(signal.time<dayStart || signal.available>knownAt || signal.pivotTime<=0 || signal.pivotTime>=signal.available ||
         !MathIsValidNumber(signal.pivotPrice) || signal.pivotPrice<=0 || filledAt<knownAt) return;
      if(gate==0 && GoldSweepPivotIndBlocked(signal,knownAt,ask-bid)) return;
      bool buy=signal.direction==1;
      double entry=buy ? ask : bid,sl=0;
      if(gate==0 && !GoldSweepEntryFilters(signal,knownAt,entry,ask-bid))
        { PrintFormat("[GOLD SWEEP ENTRY PREVENTED] %s source=%s sweep=%s; IND/LB pivot or price prevention",m_symbol,EnumToString(EntryFrame()),TimeToString(signal.time,TIME_DATE|TIME_SECONDS)); return; }
      // Explicit sweep anchor overrides the normal IND-entry SL location.
      if(!CGoldEntryCandleSL::SweepStop(m_symbol,buy,entry,signal.pivotPrice,sl) ||
         CTradeRejection::InvalidSL(buy,entry,sl)) return;
      SyncGlobalTrades();
      bool openedFlat=true;
      for(int g=0;g<ArraySize(s_global_trades);g++)
         if(s_global_trades[g].symbol==m_symbol && s_global_trades[g].openTime<=filledAt &&
            (s_global_trades[g].closeTime==0 || s_global_trades[g].closeTime>filledAt)) { openedFlat=false; break; }
      // Every newly confirmed sweep is an independent entry, even with a
      // same-direction position in loss. Strategy prevention is optional;
      // valid stops, risk sizing and executable volume remain mandatory.
      SMarcoTPPlan plan,eligibility;
      if(!CGoldDeVanciExits::Build(plan,buy,entry,sl)) return;
      double risk=MathAbs(entry-sl),tpSpread=m_adjustTPForSpread ? ask-bid : 0;
      double tick=SymbolInfoDouble(m_symbol,SYMBOL_TRADE_TICK_SIZE);
      double lb=FindOpposingLB_TP(buy,entry,dayStart,dayStart+86399,risk,tpSpread,tick,m_sim.digits,m_sim.lbLogicLtf);
      double ind=FindOpposingIND_TP(buy,entry,dayStart,dayStart+86399,risk,tpSpread,tick,m_sim.digits,m_sim.indLtf);
      if(!CMarcoStagedTP::Build(eligibility,buy,entry,sl,lb,ind,m_fallbackRR,(int)m_tpPriority1,tpSpread,tick,m_sim.digits)) return;
      int primary=CMarcoStagedTP::Primary(eligibility);
      double reference=eligibility.price[primary],rr=MathAbs(reference-entry)/risk;
      if(gate==0 && m_slsweptEntryGuardrails && CTradeRejection::LowRR(m_blockLessRR,eligibility.kind[primary]<2,rr,m_fallbackRR)) return;
      double lots=CalculateLotSize(buy,entry,sl,bid,ask,false); // Do not release the opposite trade's margin.
      if(lots<=0) return;
      string key="GOLD_SWEEP_"+IntegerToString((int)EntryFrame())+"_"+IntegerToString((long)signal.time);
      if(CMarcoBrokerExecution::Rejection(m_symbol,(int)EntryFrame(),key,buy,filledAt,lots,SymbolInfoDouble(m_symbol,SYMBOL_VOLUME_STEP))!=0) return;
      double stopProfit=0;
      if(!OrderCalcProfit(buy ? ORDER_TYPE_BUY : ORDER_TYPE_SELL,m_symbol,lots,entry,sl,stopProfit) ||
         !MathIsValidNumber(stopProfit) || stopProfit>=0) return;
      int t=ArraySize(m_trades); ArrayResize(m_trades,t+1); ZeroMemory(m_trades[t]);
      m_trades[t].tpPlan=plan; m_trades[t].ticket=m_ticketCounter++; m_trades[t].symbol=m_symbol;
      m_trades[t].setupType=EnumToString(EntryFrame())+(buy ? " BSL-Swept" : " SSL-Swept");
      m_trades[t].direction=signal.direction; m_trades[t].openTime=filledAt; m_trades[t].goldEntryBar=entryBar;
      m_trades[t].goldSweepEntryTF=(int)EntryFrame();
      m_trades[t].goldSweepTime=signal.time; m_trades[t].goldSweepEntryPivot=signal.pivotPrice;
      m_trades[t].goldSweepOpenedFlat=openedFlat;
      m_trades[t].openPrice=entry; m_trades[t].slPrice=sl; m_trades[t].tpPrice=reference; m_trades[t].lots=lots;
      m_trades[t].riskAmount=-stopProfit; m_trades[t].isOpen=true; m_trades[t].outcome="OPEN";
      SnapshotGoldTargets(t,knownAt);
      Print(StringFormat("[GOLD IMMEDIATE SWEEP ENTRY] %s source=%s %s event=%s known=%s fill=%s price=%.8f protected=%s/%.8f SL=%.8f; opposing positions retained",
                  m_symbol,EnumToString(EntryFrame()),buy ? "BUY" : "SELL",TimeToString(signal.time,TIME_DATE|TIME_SECONDS),
                  TimeToString(knownAt,TIME_DATE|TIME_SECONDS),TimeToString(filledAt,TIME_DATE|TIME_SECONDS),entry,
                  TimeToString(signal.pivotTime,TIME_DATE|TIME_SECONDS),signal.pivotPrice,sl));
      SyncGlobalTrades();
     }

   void SnapshotGoldTargets(int t,datetime now)
     {
      // Freeze qualified, unmitigated opposing entry-TF zones at entry.
      for(int z=0;z<m_sim.indLtf.m_zones.Total();z++)
        {
         CInducementZone* zone=(CInducementZone*)m_sim.indLtf.m_zones.At(z);
         if(zone==NULL || !zone.isInducement || zone.structureRejected || zone.isMitigated ||
            zone.qualifiedTime<=0 || zone.qualifiedTime>now ||
            zone.isBullish==(m_trades[t].direction==1)) continue;
         double boundary=m_trades[t].direction==1 ? zone.zoneHigh : zone.zoneLow;
         if(m_trades[t].direction*(boundary-m_trades[t].openPrice)<=0) continue;
         string key="|"+zone.id+"|";
         if(StringFind(m_trades[t].goldIndTargets,key)>=0) continue;
         m_trades[t].goldIndTargets+=key;
         m_trades[t].goldIndTargetCount++;
        }
     }

   bool HasGoldIndExit(int t)
     {
      for(int p=0;p<ArraySize(m_trades[t].goldIndExits);p++)
         if(m_trades[t].goldIndExits[p].active) return true;
      return false;
     }

   void QueueGoldIndExit(int t,string zoneId,datetime mitigation,datetime knownAt,
                         double price,double boundary,bool fullExit=false)
     {
      if(t<0 || !m_trades[t].isOpen || mitigation<m_trades[t].openTime || knownAt<=m_trades[t].openTime) return;
      for(int p=0;p<ArraySize(m_trades[t].goldIndExits);p++)
         if(m_trades[t].goldIndExits[p].zoneId==zoneId)
           {
            if(fullExit)
              {
               m_trades[t].goldIndExits[p].fullExit=true;
               m_trades[t].goldIndExits[p].active=true;
               m_trades[t].goldIndExits[p].available=knownAt;
              }
            return;
           }
      string key="|"+zoneId+"|";
      if(StringFind(m_trades[t].goldIndSeen,key)>=0) return;
      m_trades[t].goldIndSeen+=key;
      SMarcoTPPlan plan=m_trades[t].tpPlan;
      if(plan.direction*(boundary-plan.entry)<=0 || plan.direction*(price-plan.entry)<=0) return;
      int p=ArraySize(m_trades[t].goldIndExits); ArrayResize(m_trades[t].goldIndExits,p+1);
      ZeroMemory(m_trades[t].goldIndExits[p]);
      m_trades[t].goldIndExits[p].zoneId=zoneId;
      m_trades[t].goldIndExits[p].mitigation=mitigation;
      m_trades[t].goldIndExits[p].available=knownAt;
      m_trades[t].goldIndExits[p].active=true;
      m_trades[t].goldIndExits[p].fullExit=fullExit;
      PrintFormat("[GOLD IND EXIT ARMED] %s #%I64u IND=%s mitigation=%s known=%s full=%s; wait for 3 opposing structures or 2 with 1R drawdown",
                  m_symbol,m_trades[t].ticket,zoneId,TimeToString(mitigation,TIME_DATE|TIME_SECONDS),
                  TimeToString(knownAt,TIME_DATE|TIME_SECONDS),fullExit ? "yes" : "no");
     }

   void ApplyGoldIndPartials(datetime now,double bid,double ask,datetime filledAt=0)
     {
      if(filledAt<=0) filledAt=now;
      double step=SymbolInfoDouble(m_symbol,SYMBOL_VOLUME_STEP);
      double minimum=SymbolInfoDouble(m_symbol,SYMBOL_VOLUME_MIN);
      datetime eventTime=0; int direction=0; double structureClose=0;
      datetime knownAt=m1LBContext==NULL ? now : m1LBContext.GoldSignalClose(now);
      bool structure=m1LBContext!=NULL && m1LBContext.GoldStructureAtClose(knownAt,eventTime,direction,structureClose);
      double protectedPrice=structure ? m1LBContext.GoldStructureProtectedPrice(eventTime,knownAt,direction) : 0;
      for(int t=0;t<ArraySize(m_trades);t++)
        {
         if(!m_trades[t].isOpen || m_trades[t].openTime>=now) continue;
         double price=m_trades[t].direction==1 ? bid : ask;
         for(int z=0;z<m_sim.indLtf.m_zones.Total();z++)
           {
            CInducementZone* zone=(CInducementZone*)m_sim.indLtf.m_zones.At(z);
            if(zone==NULL || !zone.isInducement || !zone.isMitigated || zone.structureRejected ||
               zone.isBullish==(m_trades[t].direction==1) || zone.qualifiedTime<=0 ||
               zone.qualifiedTime>zone.mitigationTime+PeriodSeconds(m_tpTF) ||
               zone.mitigationTime<m_trades[t].openTime ||
               zone.mitigationTime+PeriodSeconds(m_tpTF)>now) continue;
            QueueGoldIndExit(t,zone.id,zone.mitigationTime,now,price,
                             m_trades[t].direction==1 ? zone.zoneHigh : zone.zoneLow);
           }
         if(!structure || filledAt<knownAt) continue;
         for(int p=0;p<ArraySize(m_trades[t].goldIndExits);p++)
           {
            SMarcoTPPlan plan=m_trades[t].tpPlan;
            double close=structureClose+(plan.direction==1 ? 0.0 : ask-bid);
            if(!CGoldDeVanciExits::IndExitConfirmed(plan,m_trades[t].goldIndExits[p],eventTime,direction,knownAt,close,price,protectedPrice)) continue;
            m_trades[t].goldIndExits[p].active=false;
            if(m_trades[t].goldIndExits[p].fullExit)
              { CloseForGoldReversal(t,filledAt,bid,ask); break; }
            string zoneId=m_trades[t].goldIndExits[p].zoneId;
            bool original=StringFind(m_trades[t].goldIndTargets,"|"+zoneId+"|")>=0;
            double lots=original ? CGoldDeVanciExits::PartialLots(m_trades[t].lots,m_trades[t].goldIndTargetCount,plan.remaining,step,minimum) :
                                  MathFloor(m_trades[t].lots*plan.remaining/(2.0*step)+1e-8)*step;
            if(lots<minimum-1e-9 || lots<=0 || m_trades[t].lots*plan.remaining-lots<minimum-1e-9) continue;
            double before=plan.realizedR;
            CGoldDeVanciExits::Fill(plan,lots/m_trades[t].lots,price,filledAt,false);
            if(m_trades[t].goldHalfStopAt>0 && knownAt>m_trades[t].goldHalfStopAt)
              {
               CMarcoStagedTP::TightenStop(plan,plan.entry);
               GuardGoldBreakeven(t,plan,knownAt,filledAt,true);
              }
            m_trades[t].goldIndPaidMitigations+="|"+IntegerToString((long)m_trades[t].goldIndExits[p].mitigation)+"|";
            CGoldDeVanciExits::DisableFallback(m_trades[t].goldFallback);
            double profit=(plan.realizedR-before)*m_trades[t].riskAmount;
            m_currentBalance+=profit; m_trades[t].realizedProfit+=profit; m_trades[t].tpPlan=plan;
            Print(StringFormat("[GOLD IND PARTIAL] %s #%I64u IND=%s opposing=%d first_opp=%s protected=%.8f at=%s lots=%.8f price=%.8f remaining=%.8f",
                        m_symbol,m_trades[t].ticket,zoneId,m_trades[t].goldIndExits[p].count,TimeToString(m_trades[t].goldIndExits[p].firstOpposing,TIME_DATE|TIME_SECONDS),m_trades[t].goldIndExits[p].protectedReference,TimeToString(filledAt,TIME_DATE|TIME_SECONDS),lots,price,m_trades[t].lots*plan.remaining));
           }
        }
     }

   void ApplyGoldStructureFallback(datetime now,double bid,double ask,datetime filledAt=0)
     {
      if(filledAt<=0) filledAt=now;
      if(m1LBContext==NULL) return;
      datetime eventTime=0; int direction=0; double structureClose=0;
      if(!m1LBContext.GoldStructureAtClose(now,eventTime,direction,structureClose)) return;
      double step=SymbolInfoDouble(m_symbol,SYMBOL_VOLUME_STEP);
      double minimum=SymbolInfoDouble(m_symbol,SYMBOL_VOLUME_MIN);
      for(int t=0;t<ArraySize(m_trades);t++)
        {
         if(!m_trades[t].isOpen || m_trades[t].openTime>=now) continue;
         if(HasGoldIndExit(t)) continue; // IND confirmation owns profit exits while pending.
         if(m_trades[t].goldReversalDeferred) continue; // Hold for the next valid IND setup; actual SL remains active.
         SMarcoTPPlan plan=m_trades[t].tpPlan;
         double fill=plan.direction==1 ? bid : ask;
         double close=structureClose+(plan.direction==1 ? 0.0 : ask-bid);
         double before=plan.realizedR;
         int action=CGoldDeVanciExits::StructureFallback(plan,m_trades[t].goldFallback,m_trades[t].openTime,
                       eventTime,direction,filledAt,close,fill,m_trades[t].lots,step,minimum);
         if(action==0) continue;
         GuardGoldBreakeven(t,plan,now,filledAt);
         double profit=(plan.realizedR-before)*m_trades[t].riskAmount;
         m_currentBalance+=profit; m_trades[t].realizedProfit+=profit; m_trades[t].tpPlan=plan;
         if(plan.remaining<=1e-9)
           {
            m_trades[t].isOpen=false; m_trades[t].closeTime=filledAt; m_trades[t].closePrice=fill;
            m_trades[t].outcome=m_trades[t].realizedProfit>1e-8 ? "WIN" : (m_trades[t].realizedProfit < -1e-8 ? "LOSS" : "BE");
            if(m_trades[t].outcome=="WIN") m_wins++;
            else if(m_trades[t].outcome=="LOSS") m_losses++;
           }
         PrintFormat("[GOLD STRUCTURE FALLBACK] %s #%I64u source=%s action=%s peak=%.2fR price=%.8f remaining=%.8f",
                     m_symbol,m_trades[t].ticket,EnumToString(EntryFrame()),action==1 ? "HALF" : ((m_trades[t].goldBreakevenPending || m_trades[t].goldHalfStopAt>0) ? (action==3 ? "HALF + SL DEFERRED" : "SL DEFERRED") : (action==3 ? "HALF + SL TO ENTRY" : "SL TO ENTRY")),
                     m_trades[t].goldFallback.peakR,fill,m_trades[t].lots*plan.remaining);
        }
     }

   void ObserveEntryClusters(datetime now,CLiquidityBlockLogic* logic,int pass)
     {
      for(int k=0;k<m_htf_lb_count;k++)
        {
         if(!IndSessionReady(k,now) || (pass==0)!=m_htf_lbs[k].isMitigated) continue;
         s_clusters.Observe(m_symbol,(int)m_tradeTF,m_htf_lbs[k].id,m_htf_lbs[k].isBullish ? 1 : -1,
                            m_htf_lbs[k].zoneLow,m_htf_lbs[k].zoneHigh,now,m_htf_lbs[k].isMitigated,m_htf_lbs[k].createdTime,0);
         if(m_htf_lbs[k].opposingRejectedAt>0)
            s_clusters.RejectOpposing(m_symbol,(int)m_tradeTF,m_htf_lbs[k].id,m_htf_lbs[k].opposingRejectedAt);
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
      for(int k=0;k<m_htf_lb_count;k++)
        {
         if(!m_htf_lbs[k].indEntry || !m_htf_lbs[k].sourceActive || m_htf_lbs[k].entryTriggerTime<=0 ||
            CTradeRejection::Used(m_htf_lbs[k].touchCount,m_htf_lbs[k].isMitigated)) continue;
         datetime available=m_htf_lbs[k].indAvailable;
         if(!IndSessionReady(k,now)) continue;
         string source=""; datetime used=0;
         if(!book.Eligible(m_symbol,(int)m_tradeTF,m_htf_lbs[k].id,now) ||
            book.Blocked(m_symbol,(int)m_tradeTF,m_htf_lbs[k].id,now,source,used)) continue;
         CMarcoLBTFPreference::Observe(m_symbol,m_tradeTF,m_htf_lbs[k].id,m_htf_lbs[k].isBullish,
                                        m_htf_lbs[k].zoneLow,m_htf_lbs[k].zoneHigh,available,now);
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

   bool CloseForGoldReversal(int t,datetime now,double bid,double ask)
     {
      if(t<0 || !m_trades[t].isOpen || m_trades[t].openTime>now) return false;
      SMarcoTPPlan plan=m_trades[t].tpPlan;
      double price=plan.direction==1 ? bid : ask;
      double before=plan.realizedR;
      CGoldDeVanciExits::Fill(plan,plan.remaining,price,now,true);
      double profit=(plan.realizedR-before)*m_trades[t].riskAmount;
      m_currentBalance+=profit; m_trades[t].realizedProfit+=profit; m_trades[t].tpPlan=plan;
      m_trades[t].isOpen=false; m_trades[t].closeTime=now; m_trades[t].closePrice=price;
      m_trades[t].outcome=m_trades[t].realizedProfit>1e-8 ? "WIN" : (m_trades[t].realizedProfit < -1e-8 ? "LOSS" : "BE");
      if(m_trades[t].outcome=="WIN") m_wins++;
      else if(m_trades[t].outcome=="LOSS") m_losses++;
      PrintFormat("[GOLD VALID IND REVERSAL] %s #%I64u closed at %s price=%.8f",m_symbol,m_trades[t].ticket,TimeToString(now,TIME_DATE|TIME_SECONDS),price);
      return true;
     }

   void PartialForDeferredGoldReversal(int t,string zoneId,datetime mitigation,datetime now,double bid,double ask)
     {
      if(t<0 || !m_trades[t].isOpen) return;
      m_trades[t].goldReversalDeferred=true;
      m_trades[t].goldDeferredMitigation=mitigation;
      m_trades[t].goldDeferredZone=zoneId;
      if(StringFind(m_trades[t].goldIndPaidMitigations,"|"+IntegerToString((long)mitigation)+"|")>=0) return;
      QueueGoldIndExit(t,zoneId,mitigation,now,m_trades[t].direction==1 ? bid : ask,
                       m_trades[t].direction==1 ? bid : ask);
     }

   bool DeferGoldReversal(int k,datetime now,double bid,double ask,datetime filledAt=0)
     {
      if(filledAt<=0) filledAt=now;
      // Called after all candidate validity/sizing checks, before any close/open.
      bool buy=m_htf_lbs[k].isBullish;
      SyncGlobalTrades();
      datetime firstOpened=0;
      for(int g=0;g<ArraySize(s_global_trades);g++)
        {
         SBacktestGlobalTrade old=s_global_trades[g];
         if(old.symbol!=m_symbol || old.openTime>now || (old.closeTime>0 && old.closeTime<=now) ||
            !CTradeRejection::OppositeDirection(buy,old.direction)) continue;
         CMarcoBacktestInstance *owner=ReplacementOwner(old.setupTF);
         if(owner==NULL) return true;
         int t=owner.ReplacementTrade(old.ticket);
         if(t<0 || !owner.m_trades[t].isOpen || owner.m_trades[t].openTime>now) return true;
         if(firstOpened==0 || old.openTime<firstOpened) firstOpened=old.openTime;
        }
      if(firstOpened==0) return false;
      if(m1LBContext==NULL) return true;
      datetime mitigation=0; int structures=0;
      if(!m1LBContext.GoldReversalMitigation(buy,firstOpened,m_htf_lbs[k].entryTriggerTime,
            m_htf_lbs[k].indAvailable,m_htf_lbs[k].zoneLow,m_htf_lbs[k].zoneHigh,now,mitigation,structures)) return true;
      string zoneId=m_htf_lbs[k].id;
      if(StringFind(zoneId,"IND_ENTRY_")==0) zoneId=StringSubstr(zoneId,10);
      bool defer=false;
      for(int g=0;g<ArraySize(s_global_trades);g++)
        {
         SBacktestGlobalTrade old=s_global_trades[g];
         if(old.symbol!=m_symbol || old.openTime>now || (old.closeTime>0 && old.closeTime<=now) ||
            !CTradeRejection::OppositeDirection(buy,old.direction)) continue;
         CMarcoBacktestInstance *owner=ReplacementOwner(old.setupTF);
         int t=owner.ReplacementTrade(old.ticket);
         if(owner.m_trades[t].goldReversalDeferred)
           { if(mitigation<=owner.m_trades[t].goldDeferredMitigation || zoneId==owner.m_trades[t].goldDeferredZone) defer=true; }
         else if(structures>0) defer=true;
        }
      if(!defer) return false;
      for(int g=0;g<ArraySize(s_global_trades);g++)
        {
         SBacktestGlobalTrade old=s_global_trades[g];
         if(old.symbol!=m_symbol || old.openTime>now || (old.closeTime>0 && old.closeTime<=now) ||
            !CTradeRejection::OppositeDirection(buy,old.direction)) continue;
         CMarcoBacktestInstance *owner=ReplacementOwner(old.setupTF);
         int t=owner.ReplacementTrade(old.ticket);
         if(!owner.m_trades[t].goldReversalDeferred && structures>0)
            owner.PartialForDeferredGoldReversal(t,zoneId,mitigation,filledAt,bid,ask);
        }
      PrintFormat("[GOLD REVERSAL DEFERRED] %s setup=%s IND=%s first_open=%s mitigation=%s; hold until a later valid opposite IND mitigation",
                  m_symbol,EnumToString(m_tradeTF),m_htf_lbs[k].id,TimeToString(firstOpened,TIME_DATE|TIME_SECONDS),
                  TimeToString(mitigation,TIME_DATE|TIME_SECONDS));
      return true;
     }

   bool ReverseGoldTrades(bool buy,datetime now,double bid,double ask,string zoneId,datetime mitigation)
     {
      // Called after all opposite-entry checks. Queue the old trade exit;
      // its IND confirmation must not delay the new entry.
      SyncGlobalTrades();
      for(int g=0;g<ArraySize(s_global_trades);g++)
        {
         SBacktestGlobalTrade old=s_global_trades[g];
         if(old.symbol!=m_symbol || old.openTime>now || (old.closeTime>0 && old.closeTime<=now) ||
            !CTradeRejection::OppositeDirection(buy,old.direction)) continue;
         CMarcoBacktestInstance *owner=ReplacementOwner(old.setupTF);
         if(owner==NULL) return false;
         int t=owner.ReplacementTrade(old.ticket);
         if(t<0 || !owner.m_trades[t].isOpen || owner.m_trades[t].openTime>now) return false;
        }
      for(int g=0;g<ArraySize(s_global_trades);g++)
        {
         SBacktestGlobalTrade old=s_global_trades[g];
         if(old.symbol!=m_symbol || old.openTime>now || (old.closeTime>0 && old.closeTime<=now) ||
            !CTradeRejection::OppositeDirection(buy,old.direction)) continue;
         CMarcoBacktestInstance *owner=ReplacementOwner(old.setupTF);
         if(owner==NULL) return false;
         owner.QueueGoldIndExit(owner.ReplacementTrade(old.ticket),zoneId,mitigation,now,
                                old.direction==1 ? bid : ask,old.direction==1 ? bid : ask,true);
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
      Print(StringFormat("[SIM CONFIG] %s setup=%s point=%.8f entry_mode=%d IND_pivot=%s IND_price=%s proximity=%s merge=%s cluster=%s expand=%s ZZ=%.8f/%d/%s TP_spread=%s vicinity=%s",
                  m_symbol,EnumToString(m_tradeTF),symbolUnits.point,(int)m_entryTF,
                  CMarcoIndEntryFilter::CheckPivot() ? "on" : "off",CMarcoIndEntryFilter::CheckPrice() ? "on" : "off",
                  CGoldIndDistances::ProximityDescription(InpProximityPips,symbolUnits.pip),InpMergeClusteredZones ? "on" : "off",CGoldIndDistances::ClusterDescription(InpClusterTolerancePips,symbolUnits.pip),InpMergeExpandBounds ? "on" : "off",
                  m_zzDev,m_zzDepth,m_priceDiff,m_adjustTPForSpread ? "on" : "off",m_enableVicinityExit ? "on" : "off"));
      ResetM1EntryEngine();
      m1LBContext = new CMarcoM1LBContext(EntryFrame());
      m1LBContext.Init(trackSweepsAnywhere, InpTrackPostInducementCHoCH,
                       InpMinTouches, InpProximityPips, InpStrictOriginPivots,
                       InpMergeClusteredZones, InpClusterTolerancePips, InpMergeExpandBounds,
                       InpCheckDemandSupply, InpCheckOrderBlocks, InpCheckSwingPOIs,
                       InpCheckFlipZones, InpCheckBreakers, symbolUnits.point,
                       m_applyEntryPolicyToPreventionExits,EntryFrame(),m_guardIndMinTouches);
      m_sim.startTime =0;
      m_sim.endTime = m_endWindow;
      if(m_startWindow >= m_sim.endTime) return false;
      if(!CMarcoHistoryContext::ResolveStart(m_symbol,m_startWindow,m_sim.startTime,EntryFrame()))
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
      m_sim.goldGuardIndHtf.ResetState();
      m_sim.goldGuardIndHtf.Init(m_guardIndMinTouches, InpProximityPips,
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
      PrintFormat("[SIMULATION] %s %s: closed-candle signals, first recorded post-close tick for execution; bar stop model spread=%.8f; commission/swap not modeled.",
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
         double executionBid = m_sim.prepared ? m_sim.fillBid : m_sim.run_open[i];
         double executionAsk = m_sim.prepared ? m_sim.fillAsk : executionBid + m_sim.spreadVal;
         datetime filledAt=m_sim.prepared ? m_sim.fillTime : m_sim.run_time[i];
         if(!m_sim.prepared)
           {
         while(m_sim.nextHtf < m_sim.htf_copy && m_sim.htf_time[m_sim.nextHtf] + PeriodSeconds(m_tradeTF) <= m_sim.run_time[i])
           {
            int h = m_sim.nextHtf++;
            m_sim.zzHtf.update(m_sim.htf_high[h], m_sim.htf_low[h], m_sim.htf_time[h], m_sim.htf_vol[h], h, true, false);
            CapturePivotConfirmations(m_sim.zzHtf, m_sim.htf_time[h] + PeriodSeconds(m_tradeTF));
            int priorTrend=m_sim.msHtf.trend;
            datetime priorProtected=m_sim.msHtf.protected_level_time;
            datetime priorTarget=m_sim.msHtf.target_level_time;
            datetime priorBreak=m_sim.msHtf.last_breakout_time;
            m_sim.msHtf.Update(h, m_sim.htf_time, m_sim.htf_high, m_sim.htf_low, m_sim.htf_close, m_sim.zzHtf);
            bool newStructure=m_sim.msHtf.last_breakout_time==m_sim.htf_time[h] &&
                              m_sim.msHtf.last_breakout_time!=priorBreak;
            ArrayResize(m_sim.goldAnchorBar,h+1);
            ArrayResize(m_sim.goldAnchorLow,h+1);
            ArrayResize(m_sim.goldAnchorHigh,h+1);
            m_sim.goldAnchorBar[h]=m_sim.htf_time[h];
            m_sim.goldAnchorLow[h]=CGoldDeVanciEntry::MitigationAnchor(false,newStructure,
               priorTrend,priorProtected,priorTarget,m_sim.msHtf.trend,m_sim.msHtf.protected_level_time,m_sim.msHtf.target_level_time);
            m_sim.goldAnchorHigh[h]=CGoldDeVanciEntry::MitigationAnchor(true,newStructure,
               priorTrend,priorProtected,priorTarget,m_sim.msHtf.trend,m_sim.msHtf.protected_level_time,m_sim.msHtf.target_level_time);
            // Freeze the incoming leg boundary together with the structure selection.
            m_sim.goldAnchorLow[h]=GoldStructureScanStart(false,m_sim.goldAnchorLow[h],m_sim.zzHtf);
            m_sim.goldAnchorHigh[h]=GoldStructureScanStart(true,m_sim.goldAnchorHigh[h],m_sim.zzHtf);
            m_sim.dsHtf.DetectPOIs(h, m_sim.htf_time, m_sim.htf_high, m_sim.htf_low, m_sim.zzHtf);
            m_sim.spHtf.DetectPOIs(h, m_sim.htf_time, m_sim.htf_high, m_sim.htf_low, m_sim.zzHtf);
            m_sim.obHtf.DetectPOIs(h, m_sim.htf_time, m_sim.htf_high, m_sim.htf_low, m_sim.zzHtf);
            m_sim.fzHtf.DetectFlipZones(h, m_sim.htf_time, m_sim.htf_high, m_sim.htf_low, m_sim.htf_close, m_sim.zzHtf, m_sim.msHtf, m_sim.dsHtf);
            m_sim.bbHtf.DetectBreakers(m_sim.zzHtf, m_sim.dsHtf, m_sim.spHtf, m_sim.obHtf, m_sim.fzHtf);
            m_sim.indHtf.Process(h, m_sim.htf_time, m_sim.htf_open, m_sim.htf_high, m_sim.htf_low, m_sim.htf_close, m_sim.zzHtf, m_sim.msHtf, m_sim.dsHtf, m_sim.spHtf, m_sim.obHtf, m_sim.fzHtf, m_sim.bbHtf, m_sim.pipSize);
            m_sim.goldGuardIndHtf.Process(h, m_sim.htf_time, m_sim.htf_open, m_sim.htf_high, m_sim.htf_low, m_sim.htf_close, m_sim.zzHtf, m_sim.msHtf, m_sim.dsHtf, m_sim.spHtf, m_sim.obHtf, m_sim.fzHtf, m_sim.bbHtf, m_sim.pipSize);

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
                  ZeroMemory(m_htf_lbs[sz]);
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
               if(m_htf_lbs[cached].indEntry) continue;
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

            RegisterIndMitigations(m_sim.htf_time[h]+PeriodSeconds(m_tradeTF));
            m_setupOpposingLBEntry.Capture(m_sim.lbLogicHtf,m_sim.msHtf,m_sim.htf_time[h]+PeriodSeconds(m_tradeTF),m_sim.htf_low[h],m_sim.htf_high[h]);
            CaptureSetupIndContext(m_sim.indHtf,m_sim.msHtf,m_sim.htf_time[h]+PeriodSeconds(m_tradeTF),m_sim.htf_low[h],m_sim.htf_high[h]);
            CaptureRejectionContext(m_sim.msHtf, m_sim.lbLogicHtf, m_sim.indHtf, m_sim.htf_time[h] + PeriodSeconds(m_tradeTF), m_htfRejection);
            AuditChochTouches(m_sim.htf_time[h], m_sim.htf_low[h], m_sim.htf_high[h], m_sim.htf_time[h] + PeriodSeconds(m_tradeTF), m_sim.zzHtf, m_tradeTF, m_htfRejection);

            // Pre-Confirmation Touch & Mitigation Audit (guard LB records only)
            for(int k = 0; k < m_htf_lb_count; k++)
              {
               if(m_htf_lbs[k].indEntry) continue;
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
         // Use the actual first quote in the new execution candle. Signals
         // remain bounded by the prior candle's close, including a session gap.
         if(!GoldFirstExecutionTick(m_sim.run_time[i],MathMin(m_sim.run_time[i]+PeriodSeconds(ExecutionTF()),m_sim.endTime+1),
                                   filledAt,executionBid,executionAsk))
           {
            m_historyDiagnostic="First post-close tick unavailable at "+TimeToString(m_sim.run_time[i],TIME_DATE|TIME_SECONDS);
            m_simFailed=true; m_simComplete=true; m_replayState=REPLAY_PENDING_HISTORY; return false;
           }
         m_sim.fillTime=filledAt; m_sim.fillBid=executionBid; m_sim.fillAsk=executionAsk;
         datetime signalClose=m1LBContext==NULL ? m_sim.run_time[i] : m1LBContext.GoldSignalClose(m_sim.run_time[i]);
         ApplyGoldPendingBreakeven(signalClose,filledAt,executionBid,executionAsk);
         ApplyGoldIndPartials(m_sim.run_time[i],executionBid,executionAsk,filledAt);
         ApplyGoldSweepExits(signalClose,filledAt,executionBid,executionAsk);
         ApplyGoldStructureFallback(signalClose,executionBid,executionAsk,filledAt);

         // -----------------------------------------------------------------
         // 2. TRACK POST-CONFIRMATION MITIGATIONS
         // -----------------------------------------------------------------
         for(int k = 0; k < m_htf_lb_count; k++)
           {
            if(m_htf_lbs[k].indEntry) continue; // Already mitigated: this is the entry trigger.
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
         datetime sweepClose=m1LBContext==NULL ? 0 : m1LBContext.GoldSignalClose(m_sim.run_time[i]);
         TryGoldSweepEntry(sweepClose,filledAt,m_sim.run_time[i],executionBid,executionAsk);
         // -----------------------------------------------------------------
         // 3. SCAN NEW ENTRY TRIGGERS ON THIS BAR
         // -----------------------------------------------------------------
         for(int k = 0; k < m_htf_lb_count; k++)
           {
            if(!m_htf_lbs[k].indEntry) continue; // LBs remain guard/exit sources, never entry triggers.
            if(m_htf_lbs[k].entryTriggerTime <= 0)
               continue;
            if(CTradeRejection::Used(m_htf_lbs[k].touchCount, m_htf_lbs[k].isMitigated))
               continue;
            if(!IndStructureWindow(k,m_sim.run_time[i])) continue;
            datetime gatePivot=0,gateConfirmed=0; double gatePrice=0,gateBid=0,gateAsk=0,gateHigh=0,gateLow=0;
            bool gateIntrabar=false;
            int directionGate=GoldDirectionalIndCandidate(k,i,executionBid,executionAsk,gatePivot,gatePrice,gateConfirmed,
                                                          gateBid,gateAsk,gateIntrabar,gateHigh,gateLow);
            if(directionGate<0 || directionGate==2) continue;
            bool directionOverride=directionGate>0;
            // Both streams are advanced in phase one before any entry or reversal.
            if(!directionOverride)
              {
               if(GoldDeferredMitigationBlock(k,m_sim.run_time[i])) continue;
               if(SkipEntryTFIndLink(k,m_sim.run_time[i])) continue;
               if(SkipEntryTFIndFewStructures(k,m_sim.run_time[i])) continue;
               if(SkipEntryTFIndStructureLink(k,m_sim.run_time[i])) continue;
               if(SkipEntryTFSweepLink(k,m_sim.run_time[i])) continue;
               if(!LastIndInStack(k,m_sim.run_time[i])) continue;

              }
            // The mitigation availability, not the historical zone origin,
            // determines the broker day for this direct IND entry.
            if(!IndSessionReady(k,m_sim.run_time[i])) continue;
            datetime dayStart=CMarcoLBEntryClusters::Day(m_sim.run_time[i]);
            datetime dayEnd=dayStart+86399;

            datetime eligibleTime = m_htf_lbs[k].entryTriggerTime + PeriodSeconds(m_tradeTF);
            if(CTradeRejection::Unconfirmed(m_htf_lbs[k].entryTriggerTime, PeriodSeconds(m_tradeTF), m_sim.run_time[i]))
               continue;

            double buffer = m_slBufferPips * m_sim.pipSize;
            bool isBull   = m_htf_lbs[k].isBullish;
            double zHigh  = m_htf_lbs[k].zoneHigh;
            double zLow   = m_htf_lbs[k].zoneLow;
            if(!m_htf_lbs[k].indEntry && CTradeRejection::BoundaryBroken(isBull, executionBid, executionAsk, zLow, zHigh, buffer))
              {
               m_htf_lbs[k].isMitigated = true;
               m_htf_lbs[k].mitigationTime = m_sim.run_time[i];
               continue;
              }

            if(!directionOverride)
              {
               ObserveSetupTouch(k,m_sim.run_time[closed_i],m_sim.run_low[closed_i],m_sim.run_high[closed_i],m_sim.run_time[i]);
               ObserveSetupTouch(k,m_sim.run_time[i],executionBid,executionBid,m_sim.run_time[i]);
               if(!SetupTouched(k,m_sim.run_time[i])) continue;
               if(m_applyEntryPolicyToPreventionExits && !CaptureEntryMomentum(k,m_sim.run_time[i])) continue;
               ObserveOpposingEntry(k,m_sim.run_time[i],executionBid,executionBid,m_sim.run_time[i],m_tradeTF);
               ObserveOpposingEntry(k,m_sim.run_time[i],executionBid,executionBid,m_sim.run_time[i],EntryFrame());
               if(CheckIndWaitBoundary(k,m_sim.run_time[i],executionBid,executionAsk)) continue;

               ObserveRejectionTouch(k, m_sim.run_time[closed_i], m_sim.run_low[closed_i], m_sim.run_high[closed_i], m_sim.run_time[i], m_tradeTF);
               ObserveRejectionTouch(k, m_sim.run_time[i], executionBid, executionBid, m_sim.run_time[i], m_tradeTF);
               ObserveRejectionTouch(k, m_sim.run_time[i], executionBid, executionBid, m_sim.run_time[i], EntryFrame());
               if(CheckChochRejection(k, m_sim.run_time[i], m_sim.zzHtf, m_tradeTF, m_htfRejection) ||
                  (m1LBContext != NULL && CheckChochRejection(k, m_sim.run_time[i], zzEntry, EntryFrame(), m1LBContext.rejectionHistory))) continue;
               if(DeferToLowerTF(k,m_sim.run_time[i])) continue;
              }
            datetime attempts[];
            bool anyPivot=!directionOverride && CMarcoPivotEntry::Enabled() && !m_htf_lbs[k].opposingWait.required;
            if(anyPivot)
              {
               ZigZag* candidates=m_entryTF!=ENTRY_TF_LB ? zzEntry : m_sim.zzHtf;
               if(IndPivotAttempts(k,m_sim.run_time[i],candidates,m_entryTF!=ENTRY_TF_LB,attempts)==0) continue;
              }
            else { ArrayResize(attempts,1); attempts[0]=0; }
            for(int attempt=0;attempt<ArraySize(attempts);attempt++)
              {
               if(CTradeRejection::Used(m_htf_lbs[k].touchCount,m_htf_lbs[k].isMitigated)) break;
               m_htf_lbs[k].indAttemptPivot=attempts[attempt];
               if(anyPivot)
                 {
                  ZeroMemory(m_htf_lbs[k].pivotWatch);
                  ZeroMemory(m_htf_lbs[k].pivotEntry);
                  m_htf_lbs[k].m1PivotTime=0; m_htf_lbs[k].m1ConfirmTime=0;
                 }
            double candidateBid=executionBid, candidateAsk=executionAsk;
            double   firstPivotPrice = 0.0;
            datetime firstPivotTime = 0;
            datetime firstPivotConfirmTime = 0;
            int pivotTouches = 0;
            ZigZag* entryZigZag = m_sim.zzHtf;
            bool reversalEntry=!directionOverride && m_applyEntryPolicyToPreventionExits && m_htf_lbs[k].opposingWait.required;
            SRejectionEvent reversalEvent;
            if(directionOverride)
              {
               candidateBid=gateBid; candidateAsk=gateAsk;
               firstPivotTime=gatePivot; firstPivotPrice=gatePrice; firstPivotConfirmTime=gateConfirmed;
               pivotTouches=1; entryZigZag=m_entryTF!=ENTRY_TF_LB ? zzEntry : m_sim.zzHtf;
              }
            else if(reversalEntry)
              {
               if(!ResolveOpposingEntry(k,m_sim.run_time[i],isBull ? executionAsk : executionBid,reversalEvent)) continue;
               datetime mitigationPivot=0,mitigationConfirmed=0; double mitigationPrice=0;
               ZigZag* mitigationZZ=m_entryTF != ENTRY_TF_LB ? zzEntry : m_sim.zzHtf;
               if(!GetLatestEntryPivot(k,m_sim.run_time[i],mitigationZZ,m_entryTF != ENTRY_TF_LB,
                                      mitigationPivot,mitigationPrice,mitigationConfirmed)) continue;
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
               if(anyPivot) m_htf_lbs[k].pivotEntry.nextOpen=false;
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
            else if(m_htf_lbs[k].indEntry || EntryZoneWaiting(k))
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

               if(m_htf_lbs[k].indEntry || m_requireZZConfirmation || CMarcoPivotEntry::Enabled() || EntryZoneWaiting(k))
                 {
                  if(CTradeRejection::NeedsPivot(pivotTouches))
                     continue;

                  if(m_sim.run_time[i] < firstPivotConfirmTime)
                     continue;

                  if(!CMarcoPivotEntry::Prepare(m_htf_lbs[k].pivotEntry,m_symbol,m_tradeTF,isBull,
                                              firstPivotTime,firstPivotConfirmTime,m_sim.run_time[i])) continue;
                  if(anyPivot) m_htf_lbs[k].pivotEntry.nextOpen=false;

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

            if(anyPivot) m_htf_lbs[k].pivotEntry.nextOpen=false;
            bool edgeIntrabar=directionOverride ? gateIntrabar : false;
            double edgeHigh=directionOverride ? gateHigh : m_sim.run_high[i], edgeLow=directionOverride ? gateLow : m_sim.run_low[i];
            if(!directionOverride && !m_htf_lbs[k].opposingWait.required && CMarcoPivotEntry::Enabled())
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

            if(!directionOverride && (reversalEntry || m_entryTF == ENTRY_TF_LB) &&
               (SkipIndPivot(k,firstPivotTime,firstPivotPrice,firstPivotConfirmTime) ||
                !IndEntryReady(k,firstPivotTime,firstPivotPrice,firstPivotConfirmTime,m_sim.run_time[i]) ||
                SkipIndEntryPrice(k,m_sim.run_time[i],isBull ? candidateAsk : candidateBid,firstPivotTime,firstPivotConfirmTime))) continue;

            // Recheck the exact final fill, including the normal neutral path.
            if(GoldActiveIndGate(isBull,isBull ? candidateAsk : candidateBid,m_sim.run_time[i],true)<0)
              {
               CTradeRejection::Retire(m_htf_lbs[k].touchCount,m_htf_lbs[k].isMitigated,m_htf_lbs[k].mitigationTime,m_sim.run_time[i]);
               continue;
              }
            if(!directionOverride && !s_clusters.Eligible(m_symbol,(int)m_tradeTF,m_htf_lbs[k].id,m_sim.run_time[i])) continue;
            string clusterSource=""; datetime clusterUsed=0;
            if(!directionOverride && s_clusters.Blocked(m_symbol,(int)m_tradeTF,m_htf_lbs[k].id,m_sim.run_time[i],clusterSource,clusterUsed))
              {
               PrintFormat("[LB CLUSTER BLOCK] %s %s LB=%s: block source=%s recorded_at=%s; a traded cluster remains blocked until all members mitigate or the next broker day.",
                           m_symbol,EnumToString(m_tradeTF),m_htf_lbs[k].id,clusterSource,TimeToString(clusterUsed,TIME_DATE|TIME_SECONDS));
               continue;
              }

            // Opposing Leg Filter (Anti-Bait Trap Guard)
            if(!m_htf_lbs[k].indEntry && !reversalEntry && IsLegComingFromOppositeLB(isBull, firstPivotTime, entryZigZag, buffer, m_sim.run_time[i]))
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
                     if(m_htf_lbs[k].indEntry) { replacementNeeded=true; continue; }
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
                     if(filledAt >= s_global_trades[gt].openTime &&
                        (s_global_trades[gt].closeTime == 0 || filledAt < s_global_trades[gt].closeTime))
                       {
                        if(CTradeRejection::OppositeDirection(isBull,s_global_trades[gt].direction))
                          {
                     if(m_htf_lbs[k].indEntry) { replacementNeeded=true; continue; }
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

            if(!directionOverride && blockNewTrade)
              {
               if(m_entryTF != ENTRY_TF_LB || oppositePositionBlock)
                  continue; // Keep observing M1 touches and allow other same-direction setups.
               break;
              }

            // Entry-only sweep stability: two adjacent matching structures
            // after the sweep, both closed on this setup TF before execution.
            // Waiting here neither consumes the LB nor changes its touch anchor.
            if(!m_htf_lbs[k].indEntry && !m_sim.lbLogicHtf.SetupSweepEntryReady(isBull,m_htf_lbs[k].triggerType,
                  m_htf_lbs[k].sweepLineTime,m_sim.msHtf,m_sim.run_time[i]-PeriodSeconds(m_tradeTF))) continue;
            // IND origin CHoCH/BOS is excluded; input selects one or two additional structures.
            if(!m_htf_lbs[k].indEntry && !m_sim.lbLogicHtf.SetupIndEntryReady(isBull,m_htf_lbs[k].triggerType,
                  m_htf_lbs[k].causalChochTime,m_sim.msHtf,m_sim.run_time[i]-PeriodSeconds(m_tradeTF),m_applySameRuleOnBothTypeOfLBs)) continue;

            if(m_htf_lbs[k].firstTouchTime == 0)
               m_htf_lbs[k].firstTouchTime = m_sim.run_time[i];

            double entryPx = 0.0;
            if(m_htf_lbs[k].indEntry || reversalEntry || m_entryTF != ENTRY_TF_LB || m_requireZZConfirmation || CMarcoPivotEntry::Enabled())
               entryPx = isBull ? candidateAsk : candidateBid;
            else
               entryPx = isBull ? zHigh : zLow;

            // =============================================================
            // PURE EXIT STOP LOSS PLACEMENT
            // =============================================================
            double stopBuffer=0.0;
            double slReference = isBull ? zLow : zHigh;
            double slPx = 0.0;
            if(m_slLocation==SL_LOCATION_ENTRY_CANDLE_HL)
              {
               // This choice explicitly uses InpSLBufferPercent, including when the
               // legacy buffer-mode input is PipSize. Other anchors retain that mode.
               if(!CGoldEntryCandleSL::Stop(m_symbol,isBull,entryPx,m_sim.run_open[i],m_sim.run_high[i],
                     m_sim.run_low[i],m_sim.run_close[i],candidateBid,edgeIntrabar,
                     slReference,stopBuffer,slPx)) continue;
              }
            else
              {
               if(!CMarcoSLBuffer::Distance(m_slBufferPips,m_sim.pipSize,entryPx,stopBuffer)) continue;
               if(reversalEntry || (m_entryTF != ENTRY_TF_LB && m_slLocation == SL_LOCATION_CONFIRM_PIVOT))
                  slReference = firstPivotPrice;
               else if(m_slLocation == SL_LOCATION_CONFIRM_PIVOT && firstPivotPrice > 0.0)
                 {
                  double testSL = isBull ? firstPivotPrice - stopBuffer : firstPivotPrice + stopBuffer;
                  if(isBull ? testSL < entryPx : testSL > entryPx) slReference = firstPivotPrice;
                 }
               if(!CMarcoSLBuffer::BufferedStop(m_symbol, slReference, m_slBufferPips, isBull, entryPx, slPx)) continue;
              }
            if(CTradeRejection::InvalidSL(isBull, entryPx, slPx))
               continue;
            SMarcoTPPlan plan;
            double targetRisk=MathAbs(entryPx-slPx);
            double tpSpread=m_adjustTPForSpread ? m_sim.spreadVal : 0.0;
            double tpTick=SymbolInfoDouble(m_symbol,SYMBOL_TRADE_TICK_SIZE);
            if(!CGoldDeVanciExits::Build(plan,isBull,entryPx,slPx)) continue;
            if(reversalEntry)
              {
               plan.reversalEntryEvent=reversalEvent.time;
               plan.reversalEntryTF=(int)CMarcoOpposingEntryWait::ConfirmationTF(m_htf_lbs[k].opposingWait);
               PrintFormat("[REVERSAL ENTRY READY] %s %s LB=%s first_structure=%s protected_time=%s protected_price=%.8f entry=%.8f SL=%.8f",
                           m_symbol,EnumToString(m_tradeTF),m_htf_lbs[k].id,
                           TimeToString(reversalEvent.time,TIME_DATE|TIME_SECONDS),
                           TimeToString(reversalEvent.originTime,TIME_DATE|TIME_SECONDS),firstPivotPrice,entryPx,slPx);
              }
            // Retain existing RR eligibility and overlap reference, independently
            // of the event-only exit plan. These prices never trigger an exit.
            SMarcoTPPlan eligibility;
            double lbReference=FindOpposingLB_TP(isBull,entryPx,dayStart,dayEnd,targetRisk,tpSpread,tpTick,m_sim.digits,m_sim.lbLogicLtf);
            double indReference=FindOpposingIND_TP(isBull,entryPx,dayStart,dayEnd,targetRisk,tpSpread,tpTick,m_sim.digits,m_sim.indLtf);
            if(!CMarcoStagedTP::Build(eligibility,isBull,entryPx,slPx,lbReference,indReference,m_fallbackRR,
                                    (int)m_tpPriority1,tpSpread,tpTick,m_sim.digits)) continue;
            int primary=CMarcoStagedTP::Primary(eligibility);
            double rr=MathAbs(eligibility.price[primary]-entryPx)/targetRisk;
            if(!directionOverride && CTradeRejection::LowRR(m_blockLessRR,eligibility.kind[primary]<2,rr,m_fallbackRR))
              { CTradeRejection::Consume(m_htf_lbs[k].touchCount,1); continue; }
            double tpPx=eligibility.price[primary];
            CTradeRejection::Consume(m_htf_lbs[k].touchCount, 1);

            double lotSize = CalculateLotSize(isBull, entryPx, slPx, candidateBid, candidateAsk,false);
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
               if(!directionOverride)
                 { if(DeferGoldReversal(k,m_sim.run_time[i],candidateBid,candidateAsk,filledAt)) continue; }
               if(!ReverseGoldTrades(isBull,filledAt,candidateBid,candidateAsk,StringSubstr(m_htf_lbs[k].id,10),m_htf_lbs[k].entryTriggerTime)) continue;
               // Size includes retained opposite positions; exit confirmation is independent.
              }
            if(m_slLocation==SL_LOCATION_ENTRY_CANDLE_HL)
               PrintFormat("[ENTRY CANDLE SL] %s candle=%s anchor=%s reference=%.8f percentage_buffer=%.8f SL=%.8f",
                     m_symbol,TimeToString(m_sim.run_time[i],TIME_DATE|TIME_SECONDS),isBull ? "LOW_AT_ENTRY" : "HIGH_AT_ENTRY",
                     slReference,stopBuffer,slPx);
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
            m_trades[t_idx].tpPlan      = plan;
            m_trades[t_idx].ticket      = m_ticketCounter++;
            m_trades[t_idx].symbol      = m_symbol;
            m_trades[t_idx].setupType   = m_htf_lbs[k].nomenclature;
#ifdef MARCO_RECOVERY_WORKER
            m_trades[t_idx].recoveryLB = m_htf_lbs[k].id;
#endif
            m_trades[t_idx].direction   = isBull ? 1 : -1;
            m_trades[t_idx].openTime    = edgeIntrabar ? m_sim.run_time[i] : filledAt;
            m_trades[t_idx].goldEntryBar = m_sim.run_time[i];
            m_trades[t_idx].openPrice   = entryPx;
            m_trades[t_idx].slPrice     = slPx;
            m_trades[t_idx].tpPrice     = tpPx;
            m_trades[t_idx].lots        = lotSize;
            SnapshotGoldTargets(t_idx,m_sim.run_time[i]);
            m_trades[t_idx].riskAmount         = MathAbs(stopProfit);
            m_trades[t_idx].isOpen             = true;
            m_trades[t_idx].outcome            = "OPEN";
            m_trades[t_idx].hasEnteredVicinity = false;
            s_clusters.Consume(m_symbol,(int)m_tradeTF,m_htf_lbs[k].id,m_sim.run_time[i]);
              } // Each eligible pivot gets the same entry guards and execution checks.
            m_htf_lbs[k].indAttemptPivot=0;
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
