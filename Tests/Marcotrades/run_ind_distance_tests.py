"""Run the Gold distance regression cases against the opt-in Marco engine."""
from pathlib import Path

root = Path(__file__).resolve().parents[2]
original = root/'Tests/Marcotrades/run_gold_ind_distance_tests.py'
script = original.read_text()
script = script.replace("adapter.read_text().split", "adapter.read_text().replace('gold_deVanci_ind_distances.mqh', 'ind_distances.mqh').replace('gold_deVanci_inducements.mqh', 'ind_distance_engine.mqh').split")
script = script.replace('gold_deVanci_ind_distances.mqh', 'ind_distances.mqh')
script = script.replace("(inc/'gold_deVanci_inducements.mqh')", "(inc/'ind_distance_engine.mqh')")
# The adapter substitution must still match the original filenames it reads.
script = script.replace("replace('ind_distances.mqh', 'ind_distances.mqh')", "replace('gold_deVanci_ind_distances.mqh', 'ind_distances.mqh')")
script = script.replace('CGoldIndDistances', 'CMarcoIndDistances').replace('ENUM_GOLD_IND_DISTANCE_MODE', 'ENUM_MARCO_IND_DISTANCE_MODE').replace('GOLD_IND_DISTANCE_', 'IND_DISTANCE_')
script = script.replace('Gold IND distance checks', 'Marco IND distance checks')
exec(compile(script, str(original), 'exec'), {'__file__': str(original)})

programs = [
    'Indicators/Custom/Marcotrades/liquiduity_block.mq5',
    'Indicators/Custom/Marcotrades/marco_backtest_trades.mq5',
    'Experts/Custom EAs/Backtesting/marco_backtest_ea.mq5',
    'Experts/Custom EAs/Marcotrades/marco_live_auto_ea.mq5',
]
for name in programs:
    source = (root/name).read_text(encoding='utf-8-sig')
    assert source.index('ind_distance_engine.mqh') < source.index('input group')
    assert source.index('CMarcoIndDistances::Configure(') < source.index('CMarketStructure::ConfigureConfirmation(')
    for stem in ('Proximity', 'ClusterTolerance'):
        assert f'Inp{stem}Mode = IND_DISTANCE_PIPS;' in source
        assert f'Inp{stem}Percent = 0.01;' in source
        if name.endswith('marco_live_auto_ea.mq5'):
            assert f'config.Inp{stem}Mode=(int)Inp{stem}Mode;' in source
            assert f'config.Inp{stem}Percent=Inp{stem}Percent;' in source
worker = (root/'Experts/Custom EAs/Marcotrades/marco_recovery_worker.mq5').read_text()
assert worker.index('ind_distance_engine.mqh') < worker.index('marco_backtest.mqh')
assert worker.index('CMarcoIndDistances::Configure(') < worker.index('new CMarcoBacktestInstance()')
for stem in ('Proximity', 'ClusterTolerance'):
    assert f'worker_cfg.Inp{stem}Mode' in worker
    assert f'worker_cfg.Inp{stem}Percent' in worker
print('Four program inputs and recovery worker wiring verified')
