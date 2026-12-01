"""Execute gold's production entry-candle SL and outward tick-rounding helpers."""
from pathlib import Path
import os,re,shutil,subprocess,tempfile
root=Path(os.environ.get('GOLD_DEVANCI_TEST_ROOT',str(Path(__file__).resolve().parents[2])))
inc=root/'Include/Custom/Marcotrades'
source=(inc/'gold_deVanci_entry_candle_sl.mqh').read_text()
source=re.sub(r'^#include.*$', '',source,flags=re.M)
units=(inc/'symbol_units.mqh').read_text(encoding='utf-8-sig')
a=units.index('   static bool RoundStop(');b=units.index('   static bool BufferedStop(',a)
rounding=units[a:b]
mock=r"""
#include <cmath>
#include <algorithm>
#include <cfloat>
#include <string>
#include <iostream>
#include <cstdlib>
using string=std::string;
bool MathIsValidNumber(double x){return std::isfinite(x);}
double MathMin(double a,double b){return std::min(a,b);}
double MathMax(double a,double b){return std::max(a,b);}
double MathAbs(double a){return std::abs(a);}
double MathRound(double a){return std::round(a);}
double MathFloor(double a){return std::floor(a);}
double MathCeil(double a){return std::ceil(a);}
double NormalizeDouble(double x,int d){double n=std::pow(10.,d);return std::round(x*n)/n;}
void Print(string){}
double testTick=.01;int testDigits=2;
struct SMarcoSymbolUnits{double tick=testTick;int digits=testDigits;};
struct CMarcoSymbolUnits{
"""
wrapper=r"""
static bool StopPrice(string,double raw,bool buy,double &stop){SMarcoSymbolUnits u;return RoundStop(raw,buy,u,stop);}
};
int checks=0;
#define CHECK(x) do{++checks;if(!(x)){std::cerr<<"FAIL "<<__LINE__<<": "<<#x<<"\n";std::exit(1);}}while(0)
void eq(double a,double b){CHECK(std::abs(a-b)<1e-8);}
"""
tests=r"""
int main(){
 double low,high,ref,buf,stop;
 CHECK(!CGoldEntryCandleSL::SweepStop("G",false,3630.374,3641.545,stop));
 CHECK(CGoldEntryCandleSL::Configure(.3));
 testTick=.001;testDigits=3;
 CHECK(CGoldEntryCandleSL::SweepStop("G",false,3630.374,3641.545,stop));eq(stop,3652.437);
 testTick=.01;testDigits=2;
 CHECK(CGoldEntryCandleSL::SweepStop("G",false,3630.374,3641.545,stop));eq(stop,3652.44);
 CHECK(CGoldEntryCandleSL::SweepStop("G",true,3643.031,3625.097,stop));eq(stop,3614.16);
 CHECK(!CGoldEntryCandleSL::SweepStop("G",false,100,0,stop));
 CHECK(!CGoldEntryCandleSL::SweepStop("G",true,100,NAN,stop));
 CHECK(!CGoldEntryCandleSL::SweepStop("G",false,200,100,stop));
 CHECK(CGoldEntryCandleSL::Configure(0));
 CHECK(CGoldEntryCandleSL::SweepStop("G",false,100,110,stop));eq(stop,110);
 CHECK(!CGoldEntryCandleSL::Configure(-1));
 CHECK(!CGoldEntryCandleSL::Stop("G",true,100.2,100,120,80,110,100,false,ref,buf,stop));
 CHECK(CGoldEntryCandleSL::Configure(1));
 // Opening fills must ignore ALL later candle extremes, in both candle directions.
 for(bool buy:{false,true})for(double close:{90.,110.})for(double hi:{120.,180.})for(double lo:{80.,20.}){
  CHECK(CGoldEntryCandleSL::RangeAtFill(buy,100,hi,lo,close,100,false,low,high));eq(low,100);eq(high,100);
  CHECK(CGoldEntryCandleSL::Stop("G",buy,buy?100.2:100,100,hi,lo,close,100,false,ref,buf,stop));
  eq(ref,100);eq(buf,buy?1.002:1);eq(stop,buy?98.99:101);
 }
 // Intrabar BUY: bullish path visits low first; bearish path reaches fill before low.
 CHECK(CGoldEntryCandleSL::Stop("G",true,105.2,100,120,95,110,105,true,ref,buf,stop));
 eq(ref,95);eq(buf,1.052);eq(stop,93.94);
 for(double futureLow:{80.,20.}){
  CHECK(CGoldEntryCandleSL::Stop("G",true,105,100,120,futureLow,90,105,true,ref,buf,stop));eq(ref,100);eq(stop,98.95);
 }
 // Intrabar SELL: bearish path visits high first; bullish path reaches fill before high.
 CHECK(CGoldEntryCandleSL::Stop("G",false,95,100,108,80,90,95,true,ref,buf,stop));eq(ref,108);eq(buf,.95);eq(stop,108.95);
 for(double futureHigh:{120.,180.}){
  CHECK(CGoldEntryCandleSL::Stop("G",false,95,100,futureHigh,80,110,95,true,ref,buf,stop));eq(ref,100);eq(stop,100.95);
 }
 // Doji uses the same O-L-H-C ordering as the existing simulator.
 CHECK(CGoldEntryCandleSL::RangeAtFill(true,100,110,90,100,105,true,low,high));eq(low,90);eq(high,105);
 CHECK(CGoldEntryCandleSL::RangeAtFill(false,100,110,90,100,95,true,low,high));eq(low,95);eq(high,100);
 CHECK(!CGoldEntryCandleSL::RangeAtFill(true,100,110,90,100,105,false,low,high));
 CHECK(!CGoldEntryCandleSL::RangeAtFill(true,100,110,90,100,115,true,low,high));
 CHECK(!CGoldEntryCandleSL::RangeAtFill(true,100,110,90,100,95,true,low,high));
 CHECK(!CGoldEntryCandleSL::RangeAtFill(false,100,110,90,100,105,true,low,high));
 CHECK(!CGoldEntryCandleSL::Configure(-.01));CHECK(!CGoldEntryCandleSL::Configure(100));CHECK(!CGoldEntryCandleSL::Configure(NAN));
 CHECK(CGoldEntryCandleSL::Configure(0));
 CHECK(!CGoldEntryCandleSL::Stop("G",false,100,100,110,90,105,100,false,ref,buf,stop)); // SL cannot equal entry.
 CHECK(CGoldEntryCandleSL::Configure(.2));
 CHECK(CGoldEntryCandleSL::Stop("G",true,3500,3500,3510,3400,3505,3500,false,ref,buf,stop));eq(buf,7);eq(stop,3493);
 CHECK(CGoldEntryCandleSL::Stop("G",false,3500,3500,3510,3400,3505,3500,false,ref,buf,stop));eq(buf,7);eq(stop,3507);
 std::cout<<checks<<" causal entry-candle SL checks passed\n";
}
"""
with tempfile.TemporaryDirectory(prefix='gold_candle_sl_') as d:
 cpp=Path(d)/'test.cpp';exe=Path(d)/'test.exe';cpp.write_text(mock+rounding+wrapper+source+tests)
 subprocess.run([shutil.which('g++') or 'C:/MinGW/bin/g++.exe','-std=c++17',str(cpp),'-o',str(exe)],check=True)
 subprocess.run([str(exe)],check=True)
engine=(inc/'gold_deVanci_backtest.mqh').read_text()
indicator=(root/'Indicators/Custom/Marcotrades/gold_deVanci_trades.mq5').read_text()
assert 'SL_LOCATION_ENTRY_CANDLE_HL' in engine
assert engine.index('if(m_slLocation==SL_LOCATION_ENTRY_CANDLE_HL)',engine.index('double stopBuffer=0.0;')) < engine.index('if(reversalEntry || (m_entryTF != ENTRY_TF_LB && m_slLocation == SL_LOCATION_CONFIRM_PIVOT))')
assert 'CGoldEntryCandleSL::Configure(InpSLBufferPercent)' in indicator
assert 'if((InpEnableSLSweptEntries || InpSLlocation==SL_LOCATION_ENTRY_CANDLE_HL)' in indicator
sweep=engine.split('   void OpenGoldSweepEntry(',1)[1].split('   void ',1)[0]
assert 'CGoldEntryCandleSL::SweepStop(m_symbol,buy,entry,signal.pivotPrice,sl)' in sweep
assert 'CMarcoSLBuffer::BufferedStop' not in sweep
assert 'SL_LOCATION_ENTRY_CANDLE_HL' not in (inc/'marco_backtest.mqh').read_text(encoding='utf-8-sig')
assert 'SL_LOCATION_ENTRY_CANDLE_HL' not in (inc/'marco_live_auto.mqh').read_text(encoding='utf-8-sig')
print('Gold-only option, explicit percentage configuration and precedence verified')
