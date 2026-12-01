// SL placement policy. Entry/structure tolerances retain their existing pip units.
#ifndef MARCO_SL_BUFFER_MQH
#define MARCO_SL_BUFFER_MQH
#include <Custom\Marcotrades\symbol_units.mqh>

enum ENUM_MARCO_SL_BUFFER_MODE
  {
   SL_BUFFER_PIP_SIZE=0,          // PipSize
   SL_BUFFER_PRICE_PERCENTAGE=1  // PricePercentage
  };

class CMarcoSLBuffer
  {
private:
   static ENUM_MARCO_SL_BUFFER_MODE mode;
   static double percent;
   static bool validConfig;

public:
   static bool Configure(ENUM_MARCO_SL_BUFFER_MODE selected,double value)
     {
      mode=selected;
      percent=value;
      validConfig=(mode==SL_BUFFER_PIP_SIZE || mode==SL_BUFFER_PRICE_PERCENTAGE) &&
                  (mode!=SL_BUFFER_PRICE_PERCENTAGE ||
                   (MathIsValidNumber(percent) && percent>=0.0 && percent<100.0));
      if(!validConfig)
        {
         Print("[SL BUFFER CONFIG ERROR] Select PipSize or PricePercentage; percentage must be finite and in [0,100).");
         return false;
        }
      if(mode==SL_BUFFER_PRICE_PERCENTAGE)
         PrintFormat("[SL BUFFER] PricePercentage: %.8f%% of entry price beyond the selected SL anchor; subsequent buffered SL adjustments use the original entry price. Entry/structure pip tolerances are unchanged.",percent);
      else
         Print("[SL BUFFER] PipSize: InpSLBufferPips times symbol pip size beyond the selected SL anchor.");
      return true;
     }

   static bool Distance(double pips,double pip,double entryPrice,double &distance)
     {
      distance=0.0;
      if(!validConfig) return false;
      if(mode==SL_BUFFER_PIP_SIZE) return CMarcoSymbolUnits::Buffer(pips,pip,distance);
      if(!MathIsValidNumber(entryPrice) || entryPrice<=0.0) return false;
      double value=entryPrice*(percent/100.0);
      if(!MathIsValidNumber(value) || (percent>0.0 && value<=0.0)) return false;
      distance=value;
      return true;
     }

   static bool BufferedStop(string symbol,double reference,double pips,bool buy,double entryPrice,double &price)
     {
      price=0.0;
      if(!validConfig) return false;
      // Preserve the original pip-mode arithmetic and outward tick rounding exactly.
      if(mode==SL_BUFFER_PIP_SIZE)
         return CMarcoSymbolUnits::BufferedStop(symbol,reference,pips,buy,price);
      SMarcoSymbolUnits units;
      double distance=0.0;
      if(!CMarcoSymbolUnits::Load(symbol,units) || !Distance(pips,units.pip,entryPrice,distance) ||
         !MathIsValidNumber(reference) || reference<=0.0) return false;
      double raw=buy ? reference-distance : reference+distance;
      if(distance>0.0 && raw==reference) return false;
      if(!CMarcoSymbolUnits::RoundStop(raw,buy,units,price)) return false;
      if(distance>0.0 && (buy ? price>=reference : price<=reference)) return false;
      return true;
     }
  };
// Legacy consumers keep pip behavior unless their program explicitly configures a mode.
ENUM_MARCO_SL_BUFFER_MODE CMarcoSLBuffer::mode=SL_BUFFER_PIP_SIZE;
double CMarcoSLBuffer::percent=0.0;
bool CMarcoSLBuffer::validConfig=true;
#endif
