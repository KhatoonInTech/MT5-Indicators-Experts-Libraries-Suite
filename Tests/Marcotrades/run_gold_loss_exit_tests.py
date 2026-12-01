"""Gold loss-area behavior is covered by the event-exit suite, including actual stops.
Legacy structure exits are removed; only a fully valid IND reversal can close early.
"""
from pathlib import Path
import runpy
runpy.run_path(str(Path(__file__).with_name('run_gold_ind_exit_tests.py')),run_name='__main__')
