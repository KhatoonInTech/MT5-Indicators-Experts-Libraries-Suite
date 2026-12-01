#ifndef MARCO_LB_STACK_MQH
#define MARCO_LB_STACK_MQH
#include <Custom\Marcotrades\sl_buffer.mqh>
class CMarcoLBStack
  {
public:
   static bool enabled;
   static void Configure(bool value) { enabled=value; }
   static bool Next(bool bull,double low,double high,double nextLow,double nextHigh,
                    double pips,double pip,double &gap,double spread=0.0)
     {
      gap=0;
      if(!MathIsValidNumber(spread)) return false;
      if(low<=0 || high<low || nextLow<=0 || nextHigh<nextLow) return false;
      // Strict progress at the outer boundary prevents duplicate/cyclic stacks.
      if(bull ? (nextLow>=low || nextHigh>high) : (nextHigh<=high || nextLow<low)) return false;
      double boundary=bull ? low : high,distance=0;
      if(!CMarcoSLBuffer::Distance(pips,pip,boundary,distance)) return false;
      gap=MathMax(0.0,bull ? low-nextHigh : nextLow-high);
      // Stack vicinity is twice the selected SL buffer plus one spread.
      // This multiplier applies only to stack selection, not SL placement.
      return gap<=2.0*distance+MathMax(0.0,spread)+MathMax(1.0,boundary)*1e-12;
     }
  };
bool CMarcoLBStack::enabled=true;
#endif
