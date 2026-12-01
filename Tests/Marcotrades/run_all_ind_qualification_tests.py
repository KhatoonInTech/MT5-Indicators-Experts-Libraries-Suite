"""Run the same causal qualification/replay cases through every deployed IND engine."""
from pathlib import Path
import re
import sys

root=Path(__file__).resolve().parents[2]
inc=root/'Include/Custom/Marcotrades'
marco=(inc/'ind_distance_engine.mqh').read_text(encoding='utf-8-sig')
gold=(inc/'gold_deVanci_inducements.mqh').read_text(encoding='utf-8-sig')
# Both complete engines must stay identical apart from their distance-provider names.
marco=marco[marco.index('//+------------------------------------------------------------------+'):]
gold=gold[gold.index('//+------------------------------------------------------------------+'):].replace('CGoldIndDistances','CMarcoIndDistances')
assert marco==gold, 'Marco/Gold IND engines have diverged'

visual_test=root/'Tests/Marcotrades/run_liquidity_ind_qualification_tests.py'
script=visual_test.read_text(encoding='utf-8')
for name in ('visualizer','marco','gold'):
    variant=script
    if name!='visualizer':
        variant=variant.replace('CLiquidityInducementLogic','CInducementLogic')
        # Keep the renderer assertions tied to its actual facade.
        variant=variant.replace("assert 'CInducementLogic* indLogic'", "assert 'CLiquidityInducementLogic* indLogic'")
        variant=variant.replace("assert 'new CInducementLogic()'", "assert 'new CLiquidityInducementLogic()'")
        variant=re.sub(r'(\w+)\.QualifyForDisplay\(0,',r'\1.QualifyZone((CInducementZone*)\1.m_zones.At(0),',variant)
        variant=variant.replace(", 'Marcotrades/liquidity_ind_qualification.mqh'",'')
    if name=='gold':
        variant=variant.replace('Marcotrades/ind_distances.mqh','Marcotrades/gold_deVanci_ind_distances.mqh')
        variant=variant.replace('Marcotrades/ind_distance_engine.mqh','Marcotrades/gold_deVanci_inducements.mqh')
    variant=variant.replace("out/'liquidity_ind_qualification", "out/'"+name+"_ind_qualification")
    print('Testing '+name,flush=True)
    exec(compile(variant,str(visual_test),'exec'),{'__file__':str(visual_test)})

# Verify each named program selects its new engine before shared strategy headers.
programs={
 'Indicators/Custom/Marcotrades/liquiduity_block.mq5':'ind_distance_engine.mqh',
 'Indicators/Custom/Marcotrades/marco_backtest_trades.mq5':'ind_distance_engine.mqh',
 'Experts/Custom EAs/Backtesting/marco_backtest_ea.mq5':'ind_distance_engine.mqh',
 'Experts/Custom EAs/Marcotrades/marco_live_auto_ea.mq5':'ind_distance_engine.mqh',
 'Experts/Custom EAs/Marcotrades/marco_recovery_worker.mq5':'ind_distance_engine.mqh',
}
for path,engine in programs.items():
    source=(root/path).read_text(encoding='utf-8-sig')
    assert source.index(engine)<source.index('input '),path
    for header in ('marco_backtest.mqh','marco_live_auto.mqh','liquidity_blocks.mqh'):
        if header in source:assert source.index(engine)<source.index(header),path
source=(root/'Indicators/Custom/Marcotrades/gold_deVanci_trades.mq5').read_text(encoding='utf-8-sig')
assert 'gold_deVanci_backtest.mqh' in source
source=(inc/'gold_deVanci_backtest.mqh').read_text(encoding='utf-8-sig')
assert source.index('gold_deVanci_inducements.mqh')<source.index('liquidity_blocks.mqh')
assert 'gold_ind_fixed_touch_v26|' in (root/'Indicators/Custom/Marcotrades/gold_deVanci_trades.mq5').read_text(encoding='utf-8-sig')
assert 'ind_fixed_touch_v2|' in (root/'Indicators/Custom/Marcotrades/marco_backtest_trades.mq5').read_text(encoding='utf-8-sig')
print('Engine parity, six program bindings and simulator cache revisions verified')
