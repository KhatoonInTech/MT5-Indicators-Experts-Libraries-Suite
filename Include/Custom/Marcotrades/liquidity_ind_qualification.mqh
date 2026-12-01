#ifndef LIQUIDITY_IND_QUALIFICATION_MQH
#define LIQUIDITY_IND_QUALIFICATION_MQH

#include <Custom\Marcotrades\ind_distance_engine.mqh>

// Compatibility facade. All qualification and historical display rules are
// inherited from the same IND engine used by the Marco trading programs.
class CLiquidityInducementLogic : public CInducementLogic
  {
public:
   void QualifyForDisplay(int index,CMarketStructure* structure,datetime barTime,datetime knownAt)
     {
      if(index<0 || index>=m_zones.Total()) return;
      QualifyZone((CInducementZone*)m_zones.At(index),structure,barTime,knownAt);
     }
  };

#endif
