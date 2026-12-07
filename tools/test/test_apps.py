"""Pocket store apps on their own (see apphelp.py)."""
from test_waiste import world, github  # noqa: F401  (fixtures)
from apphelp import run_app, tap


def test_app_harness_runs_calc(world):
    pocket = run_app(world, "calc")
    assert "Calc" in pocket.screen(), pocket.screen()
    tap(world, pocket, "Home")
    world.run(0.5)
    assert "APP DONE" in pocket.logs, (pocket.logs, pocket.screen())
