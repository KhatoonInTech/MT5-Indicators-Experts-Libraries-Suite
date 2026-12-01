#ifndef MARCO_RAW_EXIT_CONTEXT_MQH
#define MARCO_RAW_EXIT_CONTEXT_MQH
#include <Custom\Marcotrades\liquidity_blocks.mqh>
#include <Custom\Marcotrades\trade_rejection.mqh>

// Early exit observation is independent of the stricter entry-prevention registry.
class CMarcoRawExitHistory
  {
public:
   static void Capture(CMarketStructure* ms, CLiquidityBlockLogic* lbs, datetime available,
                       CTradeRejectionHistory &history,CInducementLogic *ind=NULL)
     {
      if(ind!=NULL)
         for(int z=0;z<ind.m_zones.Total();z++)
           {
            CInducementZone *zone=(CInducementZone*)ind.m_zones.At(z);
            if(zone!=NULL && zone.isInducement && zone.qualifiedTime>0 && zone.qualifiedTime<=available)
               history.ObserveIndZone(zone.id,zone.isBullish,zone.zoneLow,zone.zoneHigh,available,zone.isMitigated);
            if(zone==NULL || !zone.isInducement || !zone.isMitigated ||
               zone.qualifiedTime<=0 || zone.qualifiedTime>zone.mitigationTime ||
               zone.mitigationTime>=available) continue;
            history.ObserveIndMitigation(zone.isBullish,zone.mitigationTime,available);
           }
      int n=ms.all_event_names.Total();
      for(int e=MathMax(0,n-3);e<n;e++)
         history.Observe(ms.all_event_names.At(e),(datetime)ms.all_event_times.At(e),available,
                         (datetime)ms.all_event_origin_times.At(e),ms.all_event_origin_prices.At(e),ms.all_event_prices.At(e));
      history.BeginZones();
      for(int group=0;group<2;group++)
        {
         int count=group==0 ? lbs.m_exit_sources.Total() : lbs.m_candidates.Total();
         for(int i=0;i<count;i++)
           {
            CLiquidityBlock* lb=group==0 ? (CLiquidityBlock*)lbs.m_exit_sources.At(i) :
                                         (CLiquidityBlock*)lbs.m_candidates.At(i);
            if(lb!=NULL) history.Zone(lb.id,lb.isBullish,lb.zoneLow,lb.zoneHigh,lb.createdTime,
                                     lb.mitigationTime,lb.causalChochTime,available,group==0);
           }
        }
      history.EndZones(available);
     }
  };
#endif
