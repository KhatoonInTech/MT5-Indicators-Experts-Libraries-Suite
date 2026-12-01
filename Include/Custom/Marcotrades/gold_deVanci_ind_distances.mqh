// Gold-only IND touch/cluster units. Price percentages use the zone midpoint,
// not a future entry or the current chart price. Configure before creating contexts.
#ifndef GOLD_DEVANCI_IND_DISTANCES_MQH
#define GOLD_DEVANCI_IND_DISTANCES_MQH
enum ENUM_GOLD_IND_DISTANCE_MODE
  {
   GOLD_IND_DISTANCE_PIPS=0,          // Pips
   GOLD_IND_DISTANCE_PRICE_PERCENT=1 // Price Percentage
  };

class CGoldIndDistances
  {
private:
   static ENUM_GOLD_IND_DISTANCE_MODE proximityMode,clusterMode;
   static double proximityPercent,clusterPercent;
   static bool Valid(ENUM_GOLD_IND_DISTANCE_MODE mode,double percent,double pips)
     {
      if(mode==GOLD_IND_DISTANCE_PIPS) return MathIsValidNumber(pips) && pips>=0;
      if(mode==GOLD_IND_DISTANCE_PRICE_PERCENT)
         return MathIsValidNumber(percent) && percent>=0 && percent<100;
      return false;
     }
   static double Distance(ENUM_GOLD_IND_DISTANCE_MODE mode,double percent,
                          double pips,double pipSize,double low,double high)
     {
      if(mode==GOLD_IND_DISTANCE_PIPS) return pips*pipSize;
      return (low*0.5+high*0.5)*(percent/100.0);
     }
public:
   static bool Configure(ENUM_GOLD_IND_DISTANCE_MODE touchMode,double touchPercent,double touchPips,
                         ENUM_GOLD_IND_DISTANCE_MODE mergeMode,double mergePercent,double mergePips)
     {
      if(!Valid(touchMode,touchPercent,touchPips) || !Valid(mergeMode,mergePercent,mergePips))
        {
         Print("[GOLD IND DISTANCE] Selected pip distances must be finite and >=0; selected percentages must be finite and in [0,100).");
         return false;
        }
      proximityMode=touchMode; proximityPercent=touchPercent;
      clusterMode=mergeMode; clusterPercent=mergePercent;
      return true;
     }
   static double Proximity(double pips,double pipSize,double low,double high)
     { return Distance(proximityMode,proximityPercent,pips,pipSize,low,high); }
   static double Cluster(double pips,double pipSize,double low,double high)
     { return Distance(clusterMode,clusterPercent,pips,pipSize,low,high); }
   static string ProximityDescription(double pips,double pipSize)
     {
      return proximityMode==GOLD_IND_DISTANCE_PIPS ? StringFormat("%.8f price (pips)",pips*pipSize) :
             StringFormat("%.8g%% of zone midpoint",proximityPercent);
     }
   static string ClusterDescription(double pips,double pipSize)
     {
      return clusterMode==GOLD_IND_DISTANCE_PIPS ? StringFormat("%.8f price (pips)",pips*pipSize) :
             StringFormat("%.8g%% of candidate midpoint",clusterPercent);
     }
  };
ENUM_GOLD_IND_DISTANCE_MODE CGoldIndDistances::proximityMode=GOLD_IND_DISTANCE_PIPS;
ENUM_GOLD_IND_DISTANCE_MODE CGoldIndDistances::clusterMode=GOLD_IND_DISTANCE_PIPS;
double CGoldIndDistances::proximityPercent=0;
double CGoldIndDistances::clusterPercent=0;
#endif
