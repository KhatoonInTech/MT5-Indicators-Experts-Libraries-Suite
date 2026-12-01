// Convert the TP vicinity setting to a price distance; exit rules stay in staged TP.
#ifndef MARCO_TP_VICINITY_MQH
#define MARCO_TP_VICINITY_MQH
#include <Custom\Marcotrades\symbol_units.mqh>

enum ENUM_MARCO_TP_VICINITY_MODE
  {
   TP_VICINITY_PIP_SIZE=0,          // PipSize
   TP_VICINITY_PRICE_PERCENTAGE=1  // PricePercentage
  };

class CMarcoTPVicinity
  {
private:
   static ENUM_MARCO_TP_VICINITY_MODE mode;
   static double percent;
   static bool validConfig;
public:
   static bool Configure(ENUM_MARCO_TP_VICINITY_MODE selected,double value,double pips)
     {
      mode=selected; percent=value;
      validConfig=(mode==TP_VICINITY_PIP_SIZE && MathIsValidNumber(pips) && pips>=0.0) ||
                  (mode==TP_VICINITY_PRICE_PERCENTAGE && MathIsValidNumber(percent) && percent>=0.0 && percent<100.0);
      if(!validConfig)
        {
         Print("[TP VICINITY CONFIG ERROR] Select PipSize with nonnegative finite pips, or PricePercentage with a finite percentage in [0,100).");
         return false;
        }
      if(mode==TP_VICINITY_PRICE_PERCENTAGE)
         PrintFormat("[TP VICINITY] PricePercentage: %.8f%% of each trade's entry price; TP prices and rejection/partial-exit rules are unchanged.",percent);
      else
         PrintFormat("[TP VICINITY] PipSize: %.8f pips times symbol pip size.",pips);
      return true;
     }

   static bool Distance(double pips,double pip,double entryPrice,double &distance)
     {
      distance=0.0;
      if(!validConfig) return false;
      if(mode==TP_VICINITY_PIP_SIZE) return CMarcoSymbolUnits::Buffer(pips,pip,distance);
      if(!MathIsValidNumber(entryPrice) || entryPrice<=0.0) return false;
      double value=entryPrice*(percent/100.0);
      if(!MathIsValidNumber(value) || (percent>0.0 && value<=0.0)) return false;
      distance=value;
      return true;
     }
  };
// Unconfigured legacy consumers retain their existing pip distance.
ENUM_MARCO_TP_VICINITY_MODE CMarcoTPVicinity::mode=TP_VICINITY_PIP_SIZE;
double CMarcoTPVicinity::percent=0.0;
bool CMarcoTPVicinity::validConfig=true;
#endif
