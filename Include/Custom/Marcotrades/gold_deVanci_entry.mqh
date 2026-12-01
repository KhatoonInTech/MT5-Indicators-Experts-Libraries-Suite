// Entry policy for gold_deVanci_trades only. No LB formation is required.
#ifndef GOLD_DEVANCI_ENTRY_MQH
#define GOLD_DEVANCI_ENTRY_MQH
class CGoldDeVanciEntry
  {
public:
   // -1 blocks the candidate side, +1 favours it, 0 has no directional effect.
   // Test the whole raw zone, including its boundary, with no vicinity padding.
   static int ActiveIndDirection(bool buy,double entry,bool zoneBull,double low,double high)
     {
      if(!MathIsValidNumber(entry) || !MathIsValidNumber(low) || !MathIsValidNumber(high) ||
         entry<=0 || low<=0 || high<low) return 0;
      if(zoneBull ? entry<high : entry>low) return 0;
      return zoneBull==buy ? -1 : 1;
     }
   // Original trade references, evaluated against zones active at conversion.
   // BUY: matching BL below/enclosing either reference. SELL: BR above/enclosing.
   static bool ConversionIndAtReference(bool buy,double entry,double pivot,bool zoneBull,double low,double high)
     {
      if(zoneBull!=buy || !MathIsValidNumber(low) || !MathIsValidNumber(high) || low<=0 || high<low) return false;
      bool validEntry=MathIsValidNumber(entry) && entry>0;
      bool validPivot=MathIsValidNumber(pivot) && pivot>0;
      return (validEntry && (buy ? low<=entry : high>=entry)) ||
             (validPivot && (buy ? low<=pivot : high>=pivot));
     }

   static bool SweepWithinInd(bool buy,double price,double low,double high,double distance)
     {
      if(!MathIsValidNumber(price) || !MathIsValidNumber(low) || !MathIsValidNumber(high) ||
         !MathIsValidNumber(distance) || price<=0 || low<=0 || high<low || distance<0) return false;
      // BSL: inside/above BL-IND. SSL: inside/below BR-IND. Never expand the other side.
      return buy ? (price>=low && price-high<=distance+1e-9) :
                   (price<=high && low-price<=distance+1e-9);
     }
   static datetime StructureSide(bool buy,int trend,datetime protectedTime,datetime targetTime)
     {
      if(trend!=1 && trend!=-1) return 0;
      // Buy scans from the high; sell scans from the low, irrespective of
      // whether that side is currently the target or the protected pivot.
      return buy ? (trend==1 ? targetTime : protectedTime) :
                   (trend==1 ? protectedTime : targetTime);
     }

   static datetime MitigationAnchor(bool buy,bool newStructure,
                                    int beforeTrend,datetime beforeProtected,datetime beforeTarget,
                                    int currentTrend,datetime currentProtected,datetime currentTarget)
     {
      // A break on this candle must not replace the structure being checked.
      return newStructure ? StructureSide(buy,beforeTrend,beforeProtected,beforeTarget) :
                            StructureSide(buy,currentTrend,currentProtected,currentTarget);
     }
   static bool ProtectedMitigationLinked(bool bull,datetime setupMitigation,
                                         datetime structurePivot,
                                         bool opposingBull,bool recognised,bool rejected,bool mitigated,
                                         datetime qualified,datetime mitigation)
     {
      // The supplied boundary includes the leg forming the selected high/low
      // and is frozen at the mitigation candle.
      // Internal swings and later structural breaks cannot rewrite it.
      return structurePivot>0 && structurePivot<=setupMitigation &&
             opposingBull!=bull && recognised && !rejected && mitigated &&
             qualified>0 && qualified<=mitigation && mitigation>=structurePivot && mitigation<setupMitigation;
     }
   static bool MitigationReady(bool recognised,bool rejected,bool mitigated,
                               datetime qualified,datetime mitigation,int seconds,datetime now)
     {
      // Qualification must already be known before the mitigating candle starts.
      return recognised && !rejected && mitigated && qualified>0 && mitigation>0 &&
             seconds>0 && qualified<=mitigation && mitigation+seconds<=now;
     }
   static bool PivotReady(bool bull,bool high,datetime armed,datetime pivot,double price,
                          datetime confirmed,datetime now,double zoneLow,double zoneHigh)
     {
      // Never reuse an older swing merely because its confirmation arrives later.
      return armed>0 && pivot>=armed && confirmed>pivot && confirmed<=now &&
             high!=bull && MathIsValidNumber(price) && price>0 &&
             (bull ? price<zoneLow : price>zoneHigh);
     }
  };
#endif
